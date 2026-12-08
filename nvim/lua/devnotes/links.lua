-- Pure helpers for [[wiki links]]: parsing, graph building, rewriting
local M = {}

local LINK = "%[%[([^%]]-)%]%]"

-- "Auth Flow" -> "auth-flow"
function M.slug(name)
    local s = vim.trim(name):lower():gsub("%s+", "-"):gsub("[^%w%-_]", "")
    return s
end

-- Unique slugs linked from text, in order of appearance
function M.parse(text)
    local out, seen = {}, {}
    for raw in text:gmatch(LINK) do
        local s = M.slug(raw)
        if s ~= "" and not seen[s] then
            seen[s] = true
            table.insert(out, s)
        end
    end
    return out
end

-- notes: { slug = text } -> { children, backlinks, exists }
function M.graph(notes)
    local g = { children = {}, backlinks = {}, exists = {} }
    for slug, text in pairs(notes) do
        g.exists[slug] = true
        g.children[slug] = vim.tbl_filter(function(s) return s ~= slug end, M.parse(text))
        for _, child in ipairs(g.children[slug]) do
            g.backlinks[child] = g.backlinks[child] or {}
            table.insert(g.backlinks[child], slug)
        end
    end
    for _, list in pairs(g.backlinks) do
        table.sort(list)
    end
    return g
end

-- Point every link to `old` at `new` instead
function M.rewrite(text, old, new)
    return (text:gsub("%[%[([^%]]-)%]%]", function(raw)
        if M.slug(raw) == old then
            return "[[" .. new .. "]]"
        end
    end))
end

-- Every link in a line as { s, e, raw } with 1-based inclusive columns
function M.spans(line)
    local out, init = {}, 1
    while true do
        local s, e, raw = line:find(LINK, init)
        if not s then
            return out
        end
        table.insert(out, { s = s, e = e, raw = raw })
        init = e + 1
    end
end

-- Raw link text under 0-based column `col`, if any
function M.at(line, col)
    for _, span in ipairs(M.spans(line)) do
        if col + 1 >= span.s and col + 1 <= span.e then
            return span.raw
        end
    end
end

return M
