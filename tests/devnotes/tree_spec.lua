local links = require("devnotes.links")
local tree = require("devnotes.tree")

local function slugs(rows)
    return vim.tbl_map(function(r)
        return string.rep(" ", r.depth) .. r.slug .. (r.cycle and "*" or "")
    end, rows)
end

describe("tree.build", function()
    local g = links.graph({
        index = "[[a]] [[b]]",
        a = "[[c]] [[index]]",
        b = "[[c]]",
        c = "",
    })
    local all_open = function() return true end

    it("expands children in link order and marks cycles", function()
        assert.same({ "index", " a", "  c", "  index*", " b", "  c" }, slugs(tree.build(g, "index", all_open)))
    end)

    it("hides children of collapsed branches", function()
        local rows = tree.build(g, "index", function(key) return key == "index" end)
        assert.same({ "index", " a", " b" }, slugs(rows))
        assert.is_true(rows[2].has_children)
        assert.is_false(rows[2].expanded)
    end)

    it("gives each occurrence its own path key", function()
        local rows = tree.build(g, "index", all_open)
        assert.equals("index/a/c", rows[3].key)
        assert.equals("index/b/c", rows[6].key)
    end)
end)

describe("tree.unlinked", function()
    it("lists existing notes unreachable from the root", function()
        local g = links.graph({ index = "[[a]]", a = "", orphan = "[[z]]", lone = "" })
        assert.same({ "lone", "orphan" }, tree.unlinked(g, "index"))
    end)
end)
