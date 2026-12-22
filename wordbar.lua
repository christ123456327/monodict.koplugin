--[[
Bottom bar for Japanese books: step through the text word by word and look
the highlighted word up. Takes the place of the status bar.

Words are the longest dictionary match from each position, with conjugations
undone by KOReader's Japanese support plugin.
]]
local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Event = require("ui/event")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local Segment = require("segment")
local Screen = require("device").screen
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local ffiUtil = require("ffi/util")
local util = require("util")

local function isWordChar(c)
    return Segment.kind(c) ~= nil
end

local function isRuby(xp)
    return xp:find("/r[tp]%f[%A]") ~= nil
end

local WordBar = {}
WordBar.__index = WordBar

function WordBar.new(plugin)
    return setmetatable({ plugin = plugin, ui = plugin.ui, cache = {} }, WordBar)
end

-- Reading the text ---------------------------------------------------------

-- The character after xp (furigana skipped), or nil at the end of the book.
function WordBar:charAt(xp)
    local document = self.ui.document
    for _ = 1, 200 do
        local after = document:getNextVisibleChar(xp)
        if not after or after == xp then return end
        local text = document:getTextFromXPointers(xp, after) or ""
        local c = text:match(util.UTF8_CHAR_PATTERN)
        if c and c ~= "\n" and not isRuby(xp) then
            return { c = c, s = xp, e = after, break_after = text:find("\n") ~= nil }
        end
        xp = after
    end
end

-- The word starting at or after xp.
function WordBar:wordFrom(xp)
    if self.cache[xp] then return self.cache[xp] end
    local char = self:charAt(xp)
    while char and not isWordChar(char.c) do
        char = self:charAt(char.e)
    end
    if not char then return end
    local chars = { char }
    local latin = char.c:match("^%w$")
    while #chars < (latin and 40 or Segment.MAX_WORD) and not chars[#chars].break_after do
        local following = self:charAt(chars[#chars].e)
        if not following or not isWordChar(following.c)
                or (latin and not following.c:match("^%w$")) then break end
        table.insert(chars, following)
    end
    local length = Segment.length(self.plugin, chars)
    local text = {}
    for i = 1, length do text[i] = chars[i].c end
    local word = { s = chars[1].s, e = chars[length].e, text = table.concat(text) }
    self.cache[xp] = word
    return word
end

function WordBar:skipped(word)
    return Segment.skipped(self.plugin, word.text)
end

function WordBar:nextWord(xp)
    local word = self:wordFrom(xp)
    while word and self:skipped(word) do
        word = self:wordFrom(word.e)
    end
    return word
end

-- The word before xp: restart from the previous punctuation and read forward.
function WordBar:previousWord(limit)
    local document = self.ui.document
    local end_xp = limit
    for _ = 1, 20 do
        local start, found_char = end_xp, false
        for _ = 1, 40 do
            local before = document:getPrevVisibleChar(start)
            if not before or before == start then break end
            local text = document:getTextFromXPointers(before, start) or ""
            local c = text:match(util.UTF8_CHAR_PATTERN)
            if c and not isRuby(before) then
                if found_char and (not isWordChar(c) or text:find("\n")) then break end
                found_char = found_char or isWordChar(c)
            end
            start = before
        end
        if start == end_xp then return end
        local last
        local word = self:wordFrom(start)
        while word and document:compareXPointers(word.s, limit) == 1 do
            if not self:skipped(word) then last = word end
            word = self:wordFrom(word.e)
        end
        if last then return last end
        end_xp = start
    end
end

-- PDF text (horizontal or vertical) -----------------------------------------

function WordBar:pageChars(page)
    local ok, lines = pcall(self.ui.document.getTextBoxes, self.ui.document, page)
    local chars = {}
    for _, line in ipairs(ok and lines or {}) do
        for _, word in ipairs(line) do
            local letters = util.splitToChars(word.word or "")
            local width = (word.x1 - word.x0) / math.max(#letters, 1)
            for i, c in ipairs(letters) do
                table.insert(chars, { c = c, box = Geom:new{
                    x = word.x0 + (i - 1) * width, y = word.y0,
                    w = width, h = word.y1 - word.y0 } })
            end
        end
    end
    return chars
end

function WordBar:pageWords(page)
    if not self.cache[page] then
        self.cache[page] = Segment.words(self.plugin, self:pageChars(page))
    end
    return self.cache[page]
end

function WordBar:movePDF(direction)
    local page, count = self.ui.view.state.page, self.ui.document:getPageCount()
    local current = self:onScreen(self.current) and self.current
    local i = current and current.i + direction
    local words = self:pageWords(page)
    if not i then i = direction > 0 and 1 or #words end
    local target = page
    for _ = 1, 10 do
        if words[i] then break end
        target = target + direction
        if target < 1 or target > count then return end
        words = self:pageWords(target)
        i = direction > 0 and 1 or #words
    end
    if not words[i] then return end
    if target ~= page then self.ui:handleEvent(Event:new("GotoPage", target)) end
    self.current = { page = target, i = i, text = words[i].text, boxes = words[i].boxes }
    UIManager:setDirty(self.ui.view.dialog, "ui")
end

-- Screen rectangles of a word.
function WordBar:boxes(word)
    if not self.ui.paging then
        return self.ui.document:getScreenBoxesFromPositions(word.s, word.e, true)
    end
    local result = {}
    for _, box in ipairs(word.boxes) do
        local rect = self.ui.view:pageToScreenTransform(word.page, Geom:new(box))
        if rect then table.insert(result, rect) end
    end
    return result
end

-- Moving and looking up ----------------------------------------------------

function WordBar:onScreen(word)
    if not word then return false end
    if self.ui.paging then return word.page == self.ui.view.state.page end
    return self.ui.document:isXPointerInCurrentPage(word.s)
end

function WordBar:move(direction)
    if self.ui.paging then return self:movePDF(direction) end
    local document = self.ui.document
    local current = self:onScreen(self.current) and self.current
    local word
    if direction > 0 then
        word = self:nextWord(current and current.e or document:getXPointer())
    else
        local limit = current and current.s
        if not limit then
            local page = document:getCurrentPage()
            if page < document:getPageCount() then
                limit = document:getPageXPointer(page + 1)
            else
                limit = document:getXPointer()
            end
        end
        word = self:previousWord(limit)
    end
    if not word then return end
    self.current = word
    if not self:onScreen(word) then
        self.ui.rolling:onGotoXPointer(word.s)
    end
    UIManager:setDirty(self.ui.view.dialog, "ui")
    if direction > 0 then -- have the following word ready
        self.prefetch = function() self:nextWord(word.e) end
        UIManager:scheduleIn(0.3, self.prefetch)
    end
end

function WordBar:lookup(set)
    if not self:onScreen(self.current) then self:move(1) end
    local word = self.current
    if not word then return end
    local boxes = self:boxes(word)
    if set == "bi" then self.plugin.pending_switch = { set = "bi" } end
    self.ui.dictionary:onLookupWord(word.text, true, boxes)
end

-- True for 縦書き books in the tategumi builds of KOReader.
function WordBar:isVertical()
    local document = self.ui.document
    return self.ui.rolling ~= nil and document.isVerticalText ~= nil
        and document:isVerticalText() and true or false
end

-- Drawing ------------------------------------------------------------------

function WordBar:layout()
    local width, height = Screen:getWidth(), Screen:getHeight()
    if self.width == width and self.screen_height == height then return end
    local started = require("ui/time").now()
    self:freeWidgets()
    self.width, self.screen_height = width, height
    self.height = Screen:scaleBySize(54)
    self.y = height - self.height
    local gap = Screen:scaleBySize(6)
    local middle = math.floor(width * 0.22)
    local side = math.floor((width - middle - 4 * gap) / 2)
    local button_height = self.height - 2 * gap
    local function button(x, w, label, size, filled)
        local border = Screen:scaleBySize(2)
        return {
            x = x, y = self.y + gap,
            widget = FrameContainer:new{
                bordersize = border, padding = 0, margin = 0,
                radius = Screen:scaleBySize(10),
                background = filled and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE,
                CenterContainer:new{
                    dimen = Geom:new{ w = w - 2 * border, h = button_height - 2 * border },
                    TextWidget:new{
                        text = label,
                        face = Font:getFace("cfont", size),
                        bold = true,
                        fgcolor = filled and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK,
                    },
                },
            },
        }
    end
    self.buttons = {
        button(gap, side, "◀", 22),
        button(2 * gap + side, middle, "辞書", 20, true),
        button(3 * gap + side + middle, width - 4 * gap - side - middle, "▶", 22),
    }
    self.plugin:log("bar widgets built in",
        math.floor(require("ui/time").to_ms(require("ui/time").now() - started)), "ms")
end

function WordBar:freeWidgets()
    for _, button in ipairs(self.buttons or {}) do button.widget:free() end
    self.buttons = nil
end

function WordBar:paintBar(bb)
    self:layout()
    if not self.painted then
        self.painted = true
        self.plugin:log("bar painted for the first time")
    end
    bb:paintRect(0, self.y, self.width, self.height, Blitbuffer.COLOR_WHITE)
    for _, button in ipairs(self.buttons) do
        button.widget:paintTo(bb, button.x, button.y)
    end
end

-- Called by ReaderView after the page is drawn.
function WordBar:paintTo(bb)
    if not self.active then return end
    if self:onScreen(self.current) then
        local boxes = self:boxes(self.current)
        local line = Screen:scaleBySize(3)
        for _, box in ipairs(boxes) do
            bb:darkenRect(box.x, box.y, box.w, box.h, 0.2)
            if self:isVertical() then -- sideline right of the column
                bb:paintRect(box.x + box.w - line, box.y, line, box.h, Blitbuffer.COLOR_BLACK)
            else
                bb:paintRect(box.x, box.y + box.h - line, box.w, line, Blitbuffer.COLOR_BLACK)
            end
        end
    end
    self:paintBar(bb)
end

-- Turning on and off -------------------------------------------------------

-- true or false, or nil when there is no text to judge (scanned pages).
function WordBar:isJapaneseBook()
    local language = self.ui.doc_props and self.ui.doc_props.language
    language = language and language:lower():sub(1, 2)
    if language == "ja" or language == "jp" then return true end
    if language == "zh" or language == "ko" then return false end
    -- No useful label: a Japanese book has plenty of kana.
    local kana, letters = 0, 0
    local function count(c)
        local kind = Segment.kind(c)
        if kind or c:match("^%a$") then letters = letters + 1 end
        if kind == "hiragana" or kind == "katakana" then kana = kana + 1 end
    end
    local document = self.ui.document
    local pages = document:getPageCount()
    for _, page in ipairs({ math.min(pages, 3) }) do
        if self.ui.paging then
            for i, char in ipairs(self:pageChars(page)) do
                if i > 600 then break end
                count(char.c)
            end
        else
            local char = self:charAt(document:getPageXPointer(page))
            for _ = 1, 250 do
                if not char then break end
                count(char.c)
                char = self:charAt(char.e)
            end
        end
    end
    if letters == 0 then return end
    return kana / letters >= 0.2
end

function WordBar:applyMargins()
    self.relayouts = (self.relayouts or 0) + 1
    if self.ui.paging then
        self.ui.view:recalculate()
        UIManager:setDirty(self.ui.view.dialog, "full")
        return
    end
    local typeset = self.ui.typeset
    if typeset and typeset.unscaled_margins then
        typeset:onSetPageMargins(typeset.unscaled_margins)
    end
    UIManager:setDirty(self.ui.view.dialog, "full")
end

function WordBar:setActive(active, skip_margins)
    if active == (self.active == true) then return end
    local footer = self.ui.view.footer
    if active then
        self.active = true
        self:layout()
        self.saved = {
            getHeight = rawget(footer, "getHeight"),
            paintTo = rawget(footer, "paintTo"),
            reclaim = footer.reclaim_height,
            visible = self.ui.view.footer_visible,
        }
        -- PDF pages only leave room for a visible status bar.
        if self.ui.paging then self.ui.view.footer_visible = true end
        footer.getHeight = function() return self.height end
        footer.paintTo = function(_, bb) self:paintBar(bb) end
        footer.reclaim_height = false
    else
        self.active = false
        footer.getHeight = self.saved.getHeight
        footer.paintTo = self.saved.paintTo
        footer.reclaim_height = self.saved.reclaim
        if self.ui.paging then self.ui.view.footer_visible = self.saved.visible end
        self.current = nil
    end
    if not skip_margins then self:applyMargins() end
end

function WordBar:refresh()
    if not self.ready then return end
    self:setActive(self.plugin.settings.enabled and self.plugin.settings.wordbar ~= false
        and self.plugin.book_japanese == true)
end

-- Before the first layout: when the book looks Japanese, make room for the
-- bar now, so the book is laid out once instead of twice. KOReader sets the
-- page margins earlier than this, so they are set again here (cheap: the
-- book is not laid out yet).
function WordBar:onPreRender(config)
    if not self.ui.rolling or not self.plugin.settings.enabled
            or self.plugin.settings.wordbar == false then return end
    -- Decided on an earlier visit: no checking, and the layout stays the same
    -- every time, so KOReader's layout cache keeps working.
    local saved = config and config:readSetting("monodict_japanese")
    if saved ~= nil then
        self.plugin.book_japanese = saved
        if saved then self:reserveBar() end
        return
    end
    local ok, props = pcall(self.ui.document.getProps, self.ui.document)
    props = ok and props or {}
    local language = props.language and props.language:lower():sub(1, 2)
    local japanese
    if language == "ja" or language == "jp" then
        japanese = true
    elseif language == nil or language == "" then
        -- No language label: kana in the title, author or blurb gives it away.
        local kana, letters = 0, 0
        local text = table.concat({ props.title or "", props.authors or "", props.description or "" }, " ")
        for _, c in ipairs(util.splitToChars(text:sub(1, 1500))) do
            local kind = Segment.kind(c)
            if kind or c:match("^%a$") then letters = letters + 1 end
            if kind == "hiragana" or kind == "katakana" then kana = kana + 1 end
        end
        japanese = kana >= 3 and kana / letters >= 0.15
    end
    if not japanese then return end
    self.plugin.book_japanese = true
    if config then config:saveSetting("monodict_japanese", true) end
    self:reserveBar()
end

function WordBar:reserveBar()
    self:setActive(true, true)
    local typeset = self.ui.typeset
    local margins = typeset and typeset.unscaled_margins
    if margins then
        self.ui.document:setPageMargins(Screen:scaleBySize(margins[1]), Screen:scaleBySize(margins[2]),
            Screen:scaleBySize(margins[3]), Screen:scaleBySize(margins[4]) + self.height)
    end
end

function WordBar:onReady()
    self.ready = true
    local started = require("ui/time").now()
    if self.plugin.book_japanese == nil and self.plugin.settings.enabled
            and self.plugin.settings.wordbar ~= false then
        self.plugin.book_japanese = self:isJapaneseBook()
        -- Remember it: the next visit is laid out once, like any other book.
        if self.plugin.book_japanese ~= nil and self.ui.doc_settings then
            self.ui.doc_settings:saveSetting("monodict_japanese", self.plugin.book_japanese)
        end
    end
    self.plugin:log("language check took",
        math.floor(require("ui/time").to_ms(require("ui/time").now() - started)), "ms")
    self.ui.view:registerViewModule("monodict_wordbar", self)
    local zones = {}
    local function zone(id, ges, x, w, handler)
        local h = Screen:scaleBySize(54) / Screen:getHeight()
        table.insert(zones, {
            id = id, ges = ges,
            screen_zone = { ratio_x = x, ratio_y = 1 - h, ratio_w = w, ratio_h = h },
            overrides = {
                "readerfooter_tap", "readerfooter_hold", "tap_forward", "tap_backward",
                "readerconfigmenu_tap", "readerconfigmenu_ext_tap", "readerhighlight_tap",
                "readerhighlight_hold", "tap_link",
            },
            handler = function()
                if not self.active then return false end
                handler()
                return true
            end,
        })
    end
    zone("monodict_back", "tap", 0, 0.39, function() self:move(self:isVertical() and 1 or -1) end)
    zone("monodict_dict", "tap", 0.39, 0.22, function() self:lookup("mono") end)
    zone("monodict_dict_hold", "hold", 0.39, 0.22, function() self:lookup("bi") end)
    zone("monodict_forward", "tap", 0.61, 0.39, function() self:move(self:isVertical() and -1 or 1) end)
    self.ui:registerTouchZones(zones)
    self:refresh()
end

function WordBar:close()
    if self.prefetch then UIManager:unschedule(self.prefetch) end
    self:freeWidgets()
end

return WordBar
