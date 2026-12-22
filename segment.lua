-- Splits Japanese text into words by longest dictionary match.
-- Dictionary index files are searched directly in memory, which is far
-- faster than starting the dictionary program for every word.
local ffi = require("ffi")
local ffiUtil = require("ffi/util")
local logger = require("logger")

pcall(ffi.cdef, "int strcasecmp(const char *, const char *);")
pcall(ffi.cdef, "int strcmp(const char *, const char *);")

local MAX_WORD = 12
local Segment = { MAX_WORD = MAX_WORD }
local indexes = {} -- path -> index, or false; shared by all books

local function loadIndex(path, trailer)
    if indexes[path] ~= nil then return indexes[path] end
    indexes[path] = false
    local file = io.open(path, "rb")
    if not file then return false end
    local data = file:read("*all")
    file:close()
    local offsets = ffi.new("uint32_t[?]", math.floor(#data / (trailer + 2)) + 1)
    local count, position = 0, 1
    while position <= #data do
        local zero = data:find("\0", position, true)
        if not zero then break end
        offsets[count] = position - 1
        count = count + 1
        position = zero + 1 + trailer
    end
    indexes[path] = { data = data, pointer = ffi.cast("const char *", data), offsets = offsets, count = count }
    return indexes[path]
end

local function contains(index, word)
    local low, high = 0, index.count - 1
    while low <= high do
        local middle = math.floor((low + high) / 2)
        local entry = index.pointer + index.offsets[middle]
        local order = ffi.C.strcasecmp(word, entry)
        if order == 0 then order = ffi.C.strcmp(word, entry) end
        if order == 0 then return true end
        if order < 0 then high = middle - 1 else low = middle + 1 end
    end
    return false
end

local function indexesFor(plugin)
    local names = plugin:getNames("mono")
    for _, name in ipairs(plugin:getNames("bi")) do table.insert(names, name) end
    if #names == 0 then names = plugin.ui.dictionary.enabled_dict_names or {} end
    local list = {}
    for _, name in ipairs(names) do
        local ifo = plugin.ifo_paths and plugin.ifo_paths[name]
        if ifo then
            local base = ifo:gsub("%.ifo$", "")
            local file = io.open(ifo, "r")
            local info = file and file:read("*all") or ""
            if file then file:close() end
            local wide = info:find("idxoffsetbits=64", 1, true)
            local index = loadIndex(base .. ".idx", wide and 12 or 8)
            if index then table.insert(list, index) end
            local synonyms = loadIndex(base .. ".syn", 4)
            if synonyms then table.insert(list, synonyms) end
        end
    end
    return list, names
end

local function kind(c)
    if c:match("^%w$") then return "latin" end
    if #c < 3 then return end
    local n = ffiUtil.utf8charcode(c)
    if n >= 0x3041 and n <= 0x309F then return "hiragana" end
    if (n >= 0x30A1 and n <= 0x30FA) or (n >= 0x30FC and n <= 0x30FF)
        or (n >= 0xFF66 and n <= 0xFF9F) then return "katakana" end
    if (n >= 0x3005 and n <= 0x3007) or (n >= 0x3400 and n <= 0x9FFF)
        or (n >= 0xF900 and n <= 0xFAFF) or (n >= 0x20000 and n <= 0x3134F) then return "kanji" end
    if (n >= 0xFF10 and n <= 0xFF19) or (n >= 0xFF21 and n <= 0xFF5A) then return "latin" end
end
Segment.kind = kind

-- How many of these word characters make up the first word.
function Segment.length(plugin, chars)
    local first = kind(chars[1].c)
    local function sameRun()
        local length = 1
        while chars[length + 1] and kind(chars[length + 1].c) == first do length = length + 1 end
        return length
    end
    if first == "latin" then return sameRun() end

    plugin:installed()
    local list, names = indexesFor(plugin)
    local japanese = plugin.ui.japanese
    local texts, text = {}, ""
    for i = 1, math.min(#chars, MAX_WORD) do
        text = text .. chars[i].c
        texts[i] = text
    end
    local function forms(i)
        local result = { texts[i] }
        if japanese and japanese.deinflector then
            for _, found in ipairs(japanese.deinflector:deinflect(texts[i])) do
                table.insert(result, found.term)
            end
        end
        return result
    end

    if #list > 0 then
        for i = #texts, 1, -1 do
            for _, form in ipairs(forms(i)) do
                for _, index in ipairs(list) do
                    if contains(index, form) then
                        if i > 1 then return i end
                    end
                end
            end
        end
    else -- compressed indexes only: ask the dictionary program
        local words, lengths = {}, {}
        for i = 1, #texts do
            for _, form in ipairs(forms(i)) do
                table.insert(words, form)
                table.insert(lengths, i)
            end
        end
        local ok, cancelled, results = pcall(plugin.ui.dictionary.rawSdcv, plugin.ui.dictionary,
            words, names, false, false)
        if not ok then logger.warn("monodict:", cancelled) end
        local best = 1
        if ok and not cancelled and results then
            for i, found in ipairs(results) do
                if #found > 0 and lengths[i] > best then best = lengths[i] end
            end
        end
        if best > 1 then return best end
    end
    -- Not in any dictionary: keep a name or loan word in one piece.
    if first == "katakana" then return sameRun() end
    return 1
end

local PARTICLES = {}
for p in ("は が を に で と も の へ や か ね よ な わ ぞ さ から まで より って には では とは にも でも のは"):gmatch("%S+") do
    PARTICLES[p] = true
end

function Segment.skipped(plugin, text)
    return plugin.settings.skip_particles == true and PARTICLES[text] == true
end

-- All words in a list of characters { c = ..., box = ... }.
function Segment.words(plugin, chars)
    local words, i = {}, 1
    while i <= #chars do
        if not kind(chars[i].c) then
            i = i + 1
        else
            local run = { chars[i] }
            while #run < 40 and not chars[i + #run - 1].break_after
                    and chars[i + #run] and kind(chars[i + #run].c) do
                table.insert(run, chars[i + #run])
            end
            local length = Segment.length(plugin, run)
            local parts, boxes = {}, {}
            for j = 1, length do
                parts[j] = run[j].c
                local box, last = run[j].box, boxes[#boxes]
                if box then
                    if last and last.y == box.y and last.h == box.h then -- same line
                        last.w = box.x + box.w - last.x
                    else
                        table.insert(boxes, { x = box.x, y = box.y, w = box.w, h = box.h })
                    end
                end
            end
            local text = table.concat(parts)
            if not Segment.skipped(plugin, text) then
                table.insert(words, { text = text, boxes = boxes })
            end
            i = i + length
        end
    end
    return words
end

return Segment
