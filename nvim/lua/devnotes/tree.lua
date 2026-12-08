-- Turns a link graph into the rows shown in the sidebar
local M = {}

-- is_expanded(key, depth) decides whether a branch is open.
-- Each row: { slug, depth, key, has_children, expanded, cycle, missing }
function M.build(graph, root, is_expanded)
    local rows = {}
    local function walk(slug, depth, key, ancestors)
        local children = graph.children[slug] or {}
        local cycle = ancestors[slug] == true
        local row = {
            slug = slug,
            depth = depth,
            key = key,
            cycle = cycle,
            missing = not graph.exists[slug],
            has_children = not cycle and #children > 0,
        }
        row.expanded = row.has_children and is_expanded(key, depth)
        table.insert(rows, row)
        if not row.expanded then
            return
        end
        ancestors[slug] = true
        for _, child in ipairs(children) do
            walk(child, depth + 1, key .. "/" .. child, ancestors)
        end
        ancestors[slug] = nil
    end
    walk(root, 0, root, {})
    return rows
end

-- Existing notes that cannot be reached from root, sorted
function M.unlinked(graph, root)
    local seen = {}
    local function visit(slug)
        if seen[slug] then
            return
        end
        seen[slug] = true
        for _, child in ipairs(graph.children[slug] or {}) do
            visit(child)
        end
    end
    visit(root)
    local out = {}
    for slug in pairs(graph.exists) do
        if not seen[slug] then
            table.insert(out, slug)
        end
    end
    table.sort(out)
    return out
end

return M
