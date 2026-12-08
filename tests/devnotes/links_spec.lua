local links = require("devnotes.links")

describe("links.slug", function()
    it("normalizes names into slugs", function()
        assert.equals("auth-flow", links.slug("Auth Flow"))
        assert.equals("token-refresh", links.slug("  token   refresh "))
        assert.equals("db_v2", links.slug("DB_v2!"))
    end)
end)

describe("links.parse", function()
    it("returns unique slugs in order of appearance", function()
        local text = "See [[Session Store]] and [[token-refresh]].\nAgain [[session-store]]"
        assert.same({ "session-store", "token-refresh" }, links.parse(text))
    end)

    it("ignores empty links", function()
        assert.same({}, links.parse("nothing [[ ]] here"))
    end)
end)

describe("links.graph", function()
    local g = links.graph({
        index = "[[a]] [[b]]",
        a = "[[b]] [[a]] [[ghost]]",
        b = "[[index]]",
    })

    it("lists children without self-links", function()
        assert.same({ "a", "b" }, g.children.index)
        assert.same({ "b", "ghost" }, g.children.a)
    end)

    it("collects sorted backlinks", function()
        assert.same({ "a", "index" }, g.backlinks.b)
        assert.same({ "b" }, g.backlinks.index)
    end)

    it("knows which notes exist", function()
        assert.is_true(g.exists.a)
        assert.is_nil(g.exists.ghost)
    end)
end)

describe("links.rewrite", function()
    it("renames every link that points at the old slug", function()
        local text = "[[Auth Flow]] and [[auth-flow]] but not [[auth]]"
        assert.equals("[[login]] and [[login]] but not [[auth]]", links.rewrite(text, "auth-flow", "login"))
    end)
end)

describe("links.at", function()
    it("finds the link under a column", function()
        local line = "go to [[Token Refresh]] now"
        assert.equals("Token Refresh", links.at(line, 7))
        assert.equals("Token Refresh", links.at(line, 22))
        assert.is_nil(links.at(line, 2))
    end)
end)
