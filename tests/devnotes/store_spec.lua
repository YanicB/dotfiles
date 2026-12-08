local Store = require("devnotes.store")

describe("store", function()
    local home, project, store

    before_each(function()
        home = vim.fn.tempname()
        project = vim.fn.tempname() .. "/my-app"
        vim.fn.mkdir(project, "p")
        vim.env.DEVNOTES_HOME = home
        store = Store.new(project)
    end)

    it("keeps notes outside the project, keyed by name and path hash", function()
        assert.is_truthy(store.dir:find("^" .. vim.pesc(vim.uv.fs_realpath(home)) .. "/my%-app%-%x%x%x%x%x%x$"))
        assert.equals(0, vim.fn.isdirectory(project .. "/.notes"))
    end)

    it("creates an index note on first use", function()
        assert.is_true(store:exists("index"))
        assert.is_truthy(store:read_all().index:find("# my%-app"))
    end)

    it("creates notes with a title", function()
        store:create("token-refresh", "Token Refresh")
        assert.equals("# Token Refresh\n", store:read_all()["token-refresh"])
    end)

    it("renames a note and rewrites links to it", function()
        store:create("auth", "Auth")
        local f = io.open(store:path("index"), "w")
        f:write("see [[Auth]]\n")
        f:close()
        assert.is_true(store:rename("auth", "login"))
        local notes = store:read_all()
        assert.is_nil(notes.auth)
        assert.equals("see [[login]]\n", notes.index)
    end)

    it("refuses to rename onto an existing note", function()
        store:create("a", "A")
        store:create("b", "B")
        assert.is_false(store:rename("a", "b"))
        assert.is_true(store:exists("a"))
    end)

    it("deletes notes", function()
        store:create("tmp", "Tmp")
        store:delete("tmp")
        assert.is_false(store:exists("tmp"))
    end)
end)
