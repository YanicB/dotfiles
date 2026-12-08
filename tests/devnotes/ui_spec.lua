local ui = require("devnotes.ui")

local function tree_lines()
    for _, win in ipairs(vim.api.nvim_list_wins()) do
        local buf = vim.api.nvim_win_get_buf(win)
        if vim.bo[buf].filetype == "devnotes" then
            return vim.api.nvim_buf_get_lines(buf, 0, -1, false), win
        end
    end
end

-- Slug shown in the note window (the non-tree float)
local function current_slug()
    local _, tree_win = tree_lines()
    for _, win in ipairs(vim.api.nvim_list_wins()) do
        if win ~= tree_win and vim.api.nvim_win_get_config(win).relative ~= "" then
            return vim.fn.fnamemodify(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win)), ":t:r")
        end
    end
end

local BS = vim.api.nvim_replace_termcodes("<BS>", true, false, true)

describe("ui", function()
    local project

    before_each(function()
        vim.env.DEVNOTES_HOME = vim.fn.tempname()
        project = vim.fn.tempname() .. "/shop"
        vim.fn.mkdir(project, "p")
        ui.open({ dir = project })
    end)

    after_each(function()
        ui.close()
    end)

    it("opens the index note next to the tree", function()
        assert.is_true(ui.is_open())
        assert.equals("index", current_slug())
        assert.equals("  index", tree_lines()[1])
    end)

    it("follows a link, creating the note, and goes back", function()
        vim.api.nvim_buf_set_lines(0, -1, -1, false, { "see [[Auth Flow]]" })
        vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(0), 7 })
        vim.cmd("normal \r")
        assert.equals("auth-flow", current_slug())
        assert.equals("# Auth Flow", vim.api.nvim_buf_get_lines(0, 0, 1, false)[1])

        vim.cmd("normal " .. BS)
        assert.equals("index", current_slug())
        assert.same({ "▾ index", "    auth-flow" }, { tree_lines()[1], tree_lines()[2] })
    end)

    it("adds a linked note from the tree and renames it", function()
        local _, tree_win = tree_lines()
        vim.api.nvim_set_current_win(tree_win)
        local answers = { "Data Pipeline", "pipeline" }
        local orig = vim.ui.input
        vim.ui.input = function(_, cb) cb(table.remove(answers, 1)) end

        vim.cmd("normal a")
        assert.equals("data-pipeline", current_slug())

        vim.api.nvim_set_current_win(tree_win)
        vim.api.nvim_win_set_cursor(tree_win, { 2, 0 })
        vim.cmd("normal r")
        vim.ui.input = orig

        assert.equals("pipeline", current_slug())
        vim.api.nvim_set_current_win(vim.fn.bufwinid(vim.fn.bufnr("pipeline.md")))
        vim.cmd("normal " .. BS)
        local text = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
        assert.is_truthy(text:find("[[pipeline]]", 1, true))
    end)

    it("closes both windows and drops note buffers", function()
        ui.close()
        assert.is_false(ui.is_open())
        assert.is_nil(tree_lines())
        for _, b in ipairs(vim.api.nvim_list_bufs()) do
            assert.is_nil(vim.api.nvim_buf_get_name(b):find("%.md$"))
        end
    end)
end)
