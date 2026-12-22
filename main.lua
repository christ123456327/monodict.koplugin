--[[
Monolingual dictionary for Japanese reading.

Lookups from the book use the "mono" set, lookups made inside a dictionary
window (including 辞書 on a highlighted word) use the "bi" set.
]]
local PopupNav = require("popupnav")
local WordBar = require("wordbar")
local DictQuickLookup = require("ui/widget/dictquicklookup")
local Event = require("ui/event")
local Trapper = require("ui/trapper")
local DataStorage = require("datastorage")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local time = require("ui/time")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local _ = require("gettext")

local OTHER = { mono = "bi", bi = "mono" }
local CACHE_SIZE = 30

-- A stray tap beside a Japanese lookup window must not close it.
if not DictQuickLookup.monodict_tap_patched then
    DictQuickLookup.monodict_tap_patched = true
    local original = DictQuickLookup.onTap
    DictQuickLookup.onTap = function(popup, arg, ges)
        if popup.monodict_keep and ges.pos:notIntersectWith(popup.dict_frame.dimen) then
            return true
        end
        return original(popup, arg, ges)
    end
end

-- "Make this window large" re-runs the lookup: note which window asked.
if not DictQuickLookup.monodict_patched then
    DictQuickLookup.monodict_patched = true
    local original = DictQuickLookup.setTemporaryLargeWindowMode
    DictQuickLookup.setTemporaryLargeWindowMode = function(popup, ...)
        DictQuickLookup.monodict_reopening = popup
        local result = original(popup, ...)
        DictQuickLookup.monodict_reopening = nil
        return result
    end
end

local MonoDict = WidgetContainer:extend{
    name = "monodict",
    is_doc_only = false,
}

-- Timing log: koreader/monodict-timing.txt (switch off in the menu).
function MonoDict:log(...)
    if self.settings and self.settings.timing_log == false then return end
    local count, args = select("#", ...), { ... }
    local ok = pcall(function()
        local path = DataStorage:getDataDir() .. "/monodict-timing.txt"
        local size = lfs.attributes(path, "size") or 0
        local file = io.open(path, size > 30000 and "w" or "a")
        if not file then return end
        local parts = { string.format("%7d ms ", math.floor(time.to_ms(time.now() - (self.t0 or time.now())))) }
        for i = 1, count do table.insert(parts, tostring(args[i])) end
        file:write(table.concat(parts, " "), "\n")
        file:close()
    end)
    return ok
end

-- Layout cache files KOReader keeps for the open book.
function MonoDict:cacheInfo()
    local found = {}
    pcall(function()
        local dir = DataStorage:getDataDir() .. "/cache/cr3cache"
        local base = (self.ui.document.file or ""):match("([^/]+)$") or ""
        for entry in lfs.dir(dir) do
            if base ~= "" and entry:find(base, 1, true) then
                table.insert(found, entry:sub(-40) .. " " .. (lfs.attributes(dir .. "/" .. entry, "size") or "?") .. " bytes")
            end
        end
    end)
    return #found > 0 and table.concat(found, "; ") or "none"
end

function MonoDict:init()
    self.t0 = time.now()
    self.settings = G_reader_settings:readSetting("monodict", { enabled = true, mono = {}, bi = {} })
    self:log("=== book opened", os.date("%Y-%m-%d %H:%M:%S"), (self.ui.document and self.ui.document.file) or "")
    self.cache, self.cache_keys = {}, {}
    local dictionary = self.ui.dictionary
    if not dictionary then return end
    self.ui.menu:registerToMainMenu(self)
    self:hookDictionary(dictionary)
    self:log("plugin init done")
    if self.ui.rolling or self.ui.paging then
        self.wordbar = WordBar.new(self)
    end

    if dictionary.addToDictButtons then
        for _, spec in ipairs(self:navButtons()) do
            dictionary:addToDictButtons({
                id = spec.id,
                text = spec.text,
                conditional = true,
                row_group = "monodict_nav",
                auto_row_style_width_min_row_size = spec.ratio and 3,
                auto_row_style_width_ratio = spec.ratio,
                show_func = function(popup) return self:wantsNav(popup) end,
                callback = function(popup) spec.tap(popup) end,
                hold_callback = spec.hold and function(popup) spec.hold(popup) end,
            })
        end
        self.has_button_api = true
    end
end

function MonoDict:onPreRenderDocument(config)
    self:log("before layout: cache files =", self:cacheInfo())
    if self.wordbar then self.wordbar:onPreRender(config) end
    self:log("before layout: bar prepared, japanese =", self.book_japanese)
end

function MonoDict:onReaderReady()
    self:log("book laid out and ready, pages =", self.ui.document:getPageCount(),
        "bottom margin =", self.ui.document.getPageMargins and self.ui.document:getPageMargins().bottom or "?")
    if self.wordbar then self.wordbar:onReady() end
    self:log("word bar ready, active =", self.wordbar and self.wordbar.active, "japanese =", self.book_japanese,
        "cache files =", self:cacheInfo())
end

function MonoDict:onCloseDocument()
    if self.wordbar then self.wordbar:close() end
end

-- KOReader releases without addToDictButtons send this event instead.
function MonoDict:onDictButtonsReady(popup, buttons)
    if self.has_button_api then return end
    if self:wantsNav(popup) then
        local row = {}
        for _, spec in ipairs(self:navButtons()) do
            table.insert(row, {
                id = spec.id,
                text = spec.text,
                width = spec.ratio and math.floor(popup.width * spec.ratio),
                callback = function() spec.tap(popup) end,
                hold_callback = spec.hold and function() spec.hold(popup) end,
            })
        end
        table.insert(buttons, row)
    end
end

-- Long ◀ ▶ around 辞書, for the words of the definition.
function MonoDict:navButtons()
    return {
        { id = "monodict_nav1", text = "◀", ratio = 0.37,
          tap = function(popup) PopupNav.move(self, popup, -1) end },
        { id = "monodict_nav2", text = "辞書", ratio = 0.22,
          tap = function(popup) PopupNav.lookup(self, popup, "bi") end,
          hold = function(popup) PopupNav.lookup(self, popup, "mono") end },
        { id = "monodict_nav3", text = "▶",
          tap = function(popup) PopupNav.move(self, popup, 1) end },
    }
end

function MonoDict:wantsNav(popup)
    return self.settings.enabled and not popup.is_wiki and self:isJapanese(popup.word)
        and not (popup.results[1] and popup.results[1].no_result)
end

function MonoDict:isJapanese(word)
    if self.book_japanese == false then return false end
    if not word or not util.hasCJKChar(word) then return false end
    -- Leave books marked as Chinese or Korean alone.
    local language = self.ui.doc_props and self.ui.doc_props.language
    language = language and language:lower():sub(1, 2)
    return language ~= "zh" and language ~= "ko"
end

function MonoDict:hookDictionary(dictionary)
    local lookupWord = dictionary.onLookupWord
    local startSdcv = dictionary.startSdcv
    local showDict = dictionary.showDict
    local loadPreset = dictionary.loadPreset

    dictionary.onLookupWord = function(dict_self, word, is_sane, boxes, highlight, link, close_callback)
        local switch, preset = self.pending_switch, self.pending_preset
        self.pending_switch, self.pending_preset = nil, nil
        self.active_set, self.no_fallback = nil, nil

        local clean = dict_self:cleanSelection(word, is_sane)
        -- "Search with preset" is an explicit choice of dictionaries.
        if not self.settings.enabled or preset or not self:isJapanese(clean) then
            return lookupWord(dict_self, word, is_sane, boxes, highlight, link, close_callback)
        end

        local reopening = DictQuickLookup.monodict_reopening
        local top = DictQuickLookup.window_list[#DictQuickLookup.window_list]
        local set = (switch and switch.set)
            or (reopening and reopening.monodict_set)
            or (top and not top.is_wiki and "bi")
            or "mono"
        local names = self:getNames(set)
        if #names == 0 then
            return lookupWord(dict_self, word, is_sane, boxes, highlight, link, close_callback)
        end

        dict_self.highlight = highlight
        Trapper:wrap(function()
            self.active_set = set
            -- Pressing 辞書 asks for that set only.
            self.no_fallback = switch ~= nil
            -- "true" gives a "No results" window rather than a prompt;
            -- KOReader never fuzzy matches Japanese words anyway.
            dict_self:stardictLookup(clean, names, true, boxes, link, close_callback)
            self.active_set, self.no_fallback = nil, nil
        end)
        return true
    end

    dictionary.startSdcv = function(dict_self, word, names, fuzzy)
        if not names or not self:isJapanese(word) then
            return startSdcv(dict_self, word, names, fuzzy)
        end
        local results = self:search(startSdcv, dict_self, word, names, fuzzy)
        if self.active_set and not self.no_fallback and self.settings.fallback == true
                and results[1].no_result and not results.lookup_cancelled then
            local set = OTHER[self.active_set]
            local others = {}
            for _, name in ipairs(self:getNames(set)) do
                if not (dict_self.doc_disabled_dicts and dict_self.doc_disabled_dicts[name]) then
                    table.insert(others, name)
                end
            end
            if #others > 0 then
                local found = self:search(startSdcv, dict_self, word, others, fuzzy)
                if found.lookup_cancelled or not found[1].no_result then
                    self.active_set = set
                    return found
                end
            end
        end
        return results
    end

    dictionary.showDict = function(dict_self, ...)
        local previous = dict_self.dict_window
        showDict(dict_self, ...)
        local window = dict_self.dict_window
        if not window or window == previous then return end
        self:setOf(window)
        window.monodict_keep = self.settings.enabled and not window.is_wiki
            and self:isJapanese(window.word)
    end

    dictionary.loadPreset = function(dict_self, preset, skip_notification)
        -- Only a temporary "search with preset" loads a saved preset silently.
        if skip_notification then
            for _, saved in pairs(dict_self.preset_obj.presets) do
                if saved == preset then self.pending_preset = true end
            end
        end
        return loadPreset(dict_self, preset, skip_notification)
    end
end

-- Recent results are kept so repeats and switching back are instant.
function MonoDict:search(startSdcv, dict_self, word, names, fuzzy)
    local key = table.concat({ word, tostring(fuzzy), unpack(names) }, "\0")
    local results = self.cache[key]
    if not results then
        results = startSdcv(dict_self, word, names, fuzzy)
        if results.lookup_cancelled or results[1].dict == "" then
            return results
        end
        self.cache[key] = results
        table.insert(self.cache_keys, key)
        if #self.cache_keys > CACHE_SIZE then
            self.cache[table.remove(self.cache_keys, 1)] = nil
        end
    end
    -- KOReader edits results while formatting them, so hand out copies.
    local copy = {}
    for i, result in ipairs(results) do
        copy[i] = {}
        for k, v in pairs(result) do copy[i][k] = v end
    end
    return copy
end

-- Which set a window's results came from.
function MonoDict:setOf(popup)
    if not popup.monodict_set then
        local result = popup.results and popup.results[1]
        local name = result and result.dict
        if self.active_set then
            popup.monodict_set = self.active_set
        elseif name and self.settings.bi[name] and not self.settings.mono[name] then
            popup.monodict_set = "bi"
        else
            popup.monodict_set = "mono"
        end
    end
    return popup.monodict_set
end

-- Installed dictionaries, including ones disabled in KOReader.
function MonoDict:installed()
    if self.installed_names then return self.installed_names end
    local names, seen = {}, {}
    self.ifo_paths = {}
    local function scan(dir)
        local ok, iter, dir_obj = pcall(lfs.dir, dir)
        if not ok then return end
        for entry in iter, dir_obj do
            if entry ~= "." and entry ~= ".." and entry ~= "res" then
                local path = dir .. "/" .. entry
                if lfs.attributes(path, "mode") == "directory" then
                    scan(path)
                elseif entry:match("%.ifo$") then
                    local file = io.open(path, "r")
                    if file then
                        local name = file:read("*all"):match("\nbookname=(.-)\r?\n")
                        file:close()
                        if name and not seen[name] then
                            seen[name] = true
                            self.ifo_paths[name] = path
                            table.insert(names, name)
                        end
                    end
                end
            end
        end
    end
    scan(self.ui.dictionary.data_dir)
    scan(self.ui.dictionary.data_dir .. "_ext")
    table.sort(names)
    self.installed_names = names
    return names
end

-- Selected and still installed, in KOReader's dictionary order.
function MonoDict:getNames(set)
    local names, order = {}, {}
    for i, name in ipairs(self.ui.dictionary.enabled_dict_names or {}) do
        order[name] = i
    end
    for _, name in ipairs(self:installed()) do
        if self.settings[set][name] then
            table.insert(names, name)
        end
    end
    table.sort(names, function(a, b)
        local x, y = order[a] or math.huge, order[b] or math.huge
        if x == y then return a < b end
        return x < y
    end)
    return names
end

function MonoDict:genPicker(set)
    self.installed_names = nil -- rescan
    local items = {}
    for _, name in ipairs(self:installed()) do
        table.insert(items, {
            text = name,
            checked_func = function() return self.settings[set][name] == true end,
            callback = function()
                self.settings[set][name] = not self.settings[set][name] or nil
            end,
        })
    end
    if #items == 0 then
        items[1] = { text = _("No StarDict dictionaries found"), enabled = false }
    end
    return items
end

function MonoDict:addToMainMenu(menu_items)
    menu_items.monodict = {
        text = _("Monolingual dictionary"),
        sorting_hint = "search",
        sub_item_table = {
            {
                text = _("Enabled"),
                checked_func = function() return self.settings.enabled end,
                callback = function()
                    self.settings.enabled = not self.settings.enabled
                    if self.wordbar then self.wordbar:refresh() end
                end,
            },
            {
                text = _("Word bar in Japanese books"),
                checked_func = function() return self.settings.wordbar ~= false end,
                callback = function()
                    self.settings.wordbar = self.settings.wordbar == false
                    if self.wordbar then self.wordbar:refresh() end
                end,
            },
            {
                text = _("Word bar skips particles (は, を, に…)"),
                checked_func = function() return self.settings.skip_particles == true end,
                callback = function()
                    self.settings.skip_particles = not self.settings.skip_particles
                    if self.wordbar then self.wordbar.cache = {} end
                end,
            },
            {
                text = _("From the book (国語 dictionaries)"),
                sub_item_table_func = function() return self:genPicker("mono") end,
            },
            {
                text = _("Inside the dictionary (JP-EN dictionaries)"),
                sub_item_table_func = function() return self:genPicker("bi") end,
            },
            {
                text = _("If nothing is found, try the other set"),
                checked_func = function() return self.settings.fallback == true end,
                callback = function() self.settings.fallback = not self.settings.fallback end,
            },
            {
                text = _("Write timing log (koreader/monodict-timing.txt)"),
                checked_func = function() return self.settings.timing_log ~= false end,
                callback = function() self.settings.timing_log = self.settings.timing_log == false end,
            },
        },
    }
end

return MonoDict
