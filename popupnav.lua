-- Step through the words of a definition inside a dictionary window.
local Geom = require("ui/geometry")
local Segment = require("segment")
local util = require("util")

local PopupNav = {}

local function widgets(popup)
    local scroller = popup.definition_widget and popup.definition_widget[1]
    if not scroller then return end
    return scroller, scroller.htmlbox_widget or scroller.text_widget
end

local function htmlChars(box)
    local page = box.document:openPage(box.page_number)
    local lines = page:getPageText()
    page:close()
    local chars = {}
    for _, line in ipairs(lines or {}) do
        for _, word in ipairs(line) do
            local letters = util.splitToChars(word.word or "")
            local width = (word.x1 - word.x0) / math.max(#letters, 1)
            for i, c in ipairs(letters) do
                table.insert(chars, { c = c, box = Geom:new{
                    x = math.floor(word.x0 + (i - 1) * width), y = line.y0,
                    w = math.ceil(width), h = line.y1 - line.y0 } })
            end
        end
    end
    return chars
end

local function textChars(box)
    if not box.use_xtext then return {} end
    local letters = util.splitToChars(box.text)
    local chars = {}
    local first = box.virtual_line_num
    local last = math.min(first + box.lines_per_page - 1, #box.vertical_string_list)
    for number = first, last do
        local line = box.vertical_string_list[number]
        box:_shapeLine(line)
        local line_start = #chars
        for _, glyph in ipairs(line.xglyphs or {}) do
            if glyph.is_cluster_start and letters[glyph.text_index] then
                table.insert(chars, { c = letters[glyph.text_index], box = Geom:new{
                    x = glyph.x0, y = (number - first) * box.line_height_px,
                    w = glyph.x1 - glyph.x0, h = box.line_height_px } })
            end
        end
        -- A real newline ends a word; a wrapped line does not.
        local following = box.vertical_string_list[number + 1]
        if #chars > line_start and following and letters[following.offset - 1] == "\n" then
            chars[#chars].break_after = true
        end
    end
    return chars
end

local function pageId(scroller, box)
    if scroller.htmlbox_widget then return box.page_number end
    return box.virtual_line_num
end

-- Words on the visible part of the definition, kept until it scrolls.
local function state(plugin, popup)
    local scroller, box = widgets(popup)
    if not box then return end
    local id = pageId(scroller, box)
    local nav = popup.monodict_nav
    if not nav or nav.box ~= box or nav.id ~= id then
        local chars = scroller.htmlbox_widget and htmlChars(box) or textChars(box)
        nav = { box = box, id = id, scroller = scroller, words = Segment.words(plugin, chars) }
        popup.monodict_nav = nav
    end
    return nav
end

local function highlight(nav)
    local box, word = nav.box, nav.words[nav.i]
    box.highlight_text_selection = true
    box.highlight_rects = word and word.boxes or nil
    box:redrawHighlight()
end

function PopupNav.move(plugin, popup, direction)
    local nav = state(plugin, popup)
    if not nav then return end
    local i = nav.i and nav.i + direction or (direction > 0 and 1 or #nav.words)
    if nav.words[i] then
        nav.i = i
        return highlight(nav)
    end
    -- Past the edge: scroll the definition.
    local box, before = nav.box, pageId(nav.scroller, nav.box)
    nav.box.highlight_rects = nil
    nav.scroller:scrollText(direction)
    if pageId(nav.scroller, box) == before then -- already at the very end or start
        nav.i = direction > 0 and #nav.words or 1
        return highlight(nav)
    end
    local following = state(plugin, popup)
    if following and #following.words > 0 then
        following.i = direction > 0 and 1 or #following.words
        highlight(following)
    end
end

function PopupNav.lookup(plugin, popup, set)
    local nav = state(plugin, popup)
    if not nav then return end
    if not nav.i then PopupNav.move(plugin, popup, 1) end
    nav = popup.monodict_nav
    local word = nav and nav.i and nav.words[nav.i]
    if not word then return end
    plugin.pending_switch = { set = set }
    plugin.ui.dictionary:onLookupWord(word.text, true)
end

return PopupNav
