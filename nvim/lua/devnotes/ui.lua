-- Floating tree sidebar + note window
local Store = require("devnotes.store")
local links = require("devnotes.links")
local tree = require("devnotes.tree")

local M = {}

local ns = vim.api.nvim_create_namespace("devnotes")
local group = vim.api.nvim_create_augroup("devnotes", { clear = true })
local TREE_WIDTH = 30
local ROOT = "index"

-- Session state while the notes UI is open
local S = nil

local function set_highlights()
    vim.api.nvim_set_hl(0, "DevnotesLink", { link = "Underlined", default = true })
    vim.api.nvim_set_hl(0, "DevnotesMissing", { link = "Comment", default = true })
    vim.api.nvim_set_hl(0, "DevnotesCurrent", { link = "CursorLine", default = true })
    vim.api.nvim_set_hl(0, "DevnotesHeader", { link = "Title", default = true })
end

function M.is_open()
    return S ~= nil and vim.api.nvim_win_is_valid(S.tree_win) and vim.api.nvim_win_is_valid(S.note_win)
end

local function layout(standalone)
    local cols, lines = vim.o.columns, vim.o.lines - vim.o.cmdheight
    local w = standalone and cols or math.floor(cols * 0.85)
    local h = (standalone and lines or math.floor(lines * 0.85)) - 2
    local row = math.floor((lines - h - 2) / 2)
    local col = math.floor((cols - w) / 2)
    local tw = math.min(TREE_WIDTH, math.floor(w / 3))
    -- Each window's border takes 2 cells, so tree + note span exactly w
    return {
        tree = { relative = "editor", row = row, col = col, width = tw, height = h },
        note = { relative = "editor", row = row, col = col + tw + 2, width = w - tw - 4, height = h },
    }
end

local function note_bufs(store)
    return vim.tbl_filter(function(b)
        return vim.api.nvim_buf_is_loaded(b) and store:slug_of(vim.api.nvim_buf_get_name(b)) ~= nil
    end, vim.api.nvim_list_bufs())
end

local function save_all(store)
    for _, b in ipairs(note_bufs(store)) do
        if vim.bo[b].modified then
            vim.api.nvim_buf_call(b, function() vim.cmd("silent write") end)
        end
    end
end

local function highlight_links(buf)
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
        for _, span in ipairs(links.spans(line)) do
            local hl = S.store:exists(links.slug(span.raw)) and "DevnotesLink" or "DevnotesMissing"
            vim.api.nvim_buf_set_extmark(buf, ns, i - 1, span.s - 1, { end_col = span.e, hl_group = hl })
        end
    end
end

local function render_tree()
    if not M.is_open() then
        return
    end
    local g = links.graph(S.store:read_all())
    local rows = tree.build(g, ROOT, function(key, depth)
        local v = S.expanded[key]
        if v == nil then
            return depth == 0
        end
        return v
    end)

    local lines, items, hls = {}, {}, {}
    local function add(text, item, hl)
        table.insert(lines, text)
        items[#lines] = item
        hls[#lines] = hl
    end
    for _, r in ipairs(rows) do
        local icon = r.has_children and (r.expanded and "▾ " or "▸ ") or "  "
        add(string.rep("  ", r.depth) .. icon .. r.slug .. (r.cycle and " ↺" or ""), r, r.missing and "DevnotesMissing")
    end
    local function section(title, slugs)
        if #slugs == 0 then
            return
        end
        add("")
        add("── " .. title .. " ──", nil, "DevnotesHeader")
        for _, slug in ipairs(slugs) do
            add("  " .. slug, { slug = slug })
        end
    end
    section("backlinks", g.backlinks[S.current] or {})
    section("unlinked", tree.unlinked(g, ROOT))

    vim.bo[S.tree_buf].modifiable = true
    vim.api.nvim_buf_set_lines(S.tree_buf, 0, -1, false, lines)
    vim.bo[S.tree_buf].modifiable = false
    vim.api.nvim_buf_clear_namespace(S.tree_buf, ns, 0, -1)
    for i, item in pairs(items) do
        if item.slug == S.current then
            vim.api.nvim_buf_set_extmark(S.tree_buf, ns, i - 1, 0, { line_hl_group = "DevnotesCurrent" })
        end
    end
    for i, hl in pairs(hls) do
        if hl then
            vim.api.nvim_buf_set_extmark(S.tree_buf, ns, i - 1, 0, { end_col = #lines[i], hl_group = hl })
        end
    end
    S.rows = items
end

-- Show slug in the note window, creating the note if needed
function M.open_note(slug, title)
    if not S.store:exists(slug) then
        S.store:create(slug, title or slug)
    end
    save_all(S.store)
    vim.api.nvim_win_call(S.note_win, function()
        vim.cmd("edit " .. vim.fn.fnameescape(S.store:path(slug)))
    end)
    S.current = slug
    vim.api.nvim_win_set_config(S.note_win, { title = " " .. slug .. " ", border = "rounded" })
    render_tree()
end

-- Open a note and remember where we came from
function M.go(slug, title)
    if S.current and S.current ~= slug then
        table.insert(S.history, S.current)
    end
    M.open_note(slug, title)
end

local function back()
    local prev = table.remove(S.history)
    while prev and not S.store:exists(prev) do
        prev = table.remove(S.history)
    end
    if prev then
        M.open_note(prev)
    end
end

local function follow_link()
    local raw = links.at(vim.api.nvim_get_current_line(), vim.api.nvim_win_get_cursor(0)[2])
    if raw and links.slug(raw) ~= "" then
        M.go(links.slug(raw), vim.trim(raw))
    end
end

local function focus(win)
    vim.api.nvim_set_current_win(win)
end

local function row_under_cursor()
    return S.rows[vim.api.nvim_win_get_cursor(S.tree_win)[1]]
end

local function add_note()
    vim.ui.input({ prompt = "New note: " }, function(name)
        local slug = name and links.slug(name) or ""
        if slug == "" then
            return
        end
        -- Link it from the current note so it lands in the tree
        local buf = vim.api.nvim_win_get_buf(S.note_win)
        vim.api.nvim_buf_set_lines(buf, -1, -1, false, { "- [[" .. slug .. "]]" })
        vim.api.nvim_buf_call(buf, function() vim.cmd("silent write") end)
        M.go(slug, vim.trim(name))
        focus(S.note_win)
    end)
end

local function rename_note()
    local row = row_under_cursor()
    if not row or row.missing then
        return
    end
    if row.slug == ROOT then
        vim.notify("devnotes: index can't be renamed", vim.log.levels.WARN)
        return
    end
    vim.ui.input({ prompt = "Rename to: ", default = row.slug }, function(name)
        local new = name and links.slug(name) or ""
        if new == "" then
            return
        end
        save_all(S.store)
        if not S.store:rename(row.slug, new) then
            vim.notify("devnotes: '" .. new .. "' already exists", vim.log.levels.WARN)
            return
        end
        for i, slug in ipairs(S.history) do
            if slug == row.slug then
                S.history[i] = new
            end
        end
        -- Links were rewritten on disk: reload loaded notes, drop the old file's buffer
        for _, b in ipairs(note_bufs(S.store)) do
            if vim.fn.filereadable(vim.api.nvim_buf_get_name(b)) == 1 then
                vim.api.nvim_buf_call(b, function() vim.cmd("silent edit!") end)
            end
        end
        local old_buf = vim.fn.bufnr(S.store:path(row.slug))
        M.open_note(S.current == row.slug and new or S.current)
        if old_buf ~= -1 then
            vim.api.nvim_buf_delete(old_buf, { force = true })
        end
    end)
end

local function delete_note()
    local row = row_under_cursor()
    if not row or row.missing then
        return
    end
    if row.slug == ROOT then
        vim.notify("devnotes: index can't be deleted", vim.log.levels.WARN)
        return
    end
    if vim.fn.confirm("Delete note '" .. row.slug .. "'?", "&Yes\n&No", 2) ~= 1 then
        return
    end
    local buf = vim.fn.bufnr(S.store:path(row.slug))
    if S.current == row.slug then
        M.open_note(ROOT)
    end
    S.store:delete(row.slug)
    if buf ~= -1 then
        vim.api.nvim_buf_delete(buf, { force = true })
    end
    render_tree()
end

-- Telescope over the notes folder; picks open in the note window
local function pick(kind)
    local ok, builtin = pcall(require, "telescope.builtin")
    if not ok then
        vim.notify("devnotes: telescope not available", vim.log.levels.WARN)
        return
    end
    local actions = require("telescope.actions")
    local action_state = require("telescope.actions.state")
    builtin[kind]({
        cwd = S.store.dir,
        prompt_title = "Notes",
        attach_mappings = function(prompt_bufnr)
            actions.select_default:replace(function()
                local entry = action_state.get_selected_entry()
                actions.close(prompt_bufnr)
                if not entry then
                    return
                end
                local path = entry.filename or entry.path or entry.value
                M.go(vim.fn.fnamemodify(path, ":t:r"))
                focus(S.note_win)
                if entry.lnum then
                    pcall(vim.api.nvim_win_set_cursor, S.note_win, { entry.lnum, (entry.col or 1) - 1 })
                end
            end)
            return true
        end,
    })
end

local function tree_keymaps(buf)
    local function map(lhs, fn, desc)
        vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, desc = desc })
    end
    map("<CR>", function()
        local row = row_under_cursor()
        if row then
            M.go(row.slug)
            focus(S.note_win)
        end
    end, "Open note")
    map("o", function()
        local row = row_under_cursor()
        if row and row.has_children then
            S.expanded[row.key] = not row.expanded
            render_tree()
        elseif row then
            M.go(row.slug)
        end
    end, "Toggle branch")
    map("a", add_note, "New note")
    map("r", rename_note, "Rename note")
    map("d", delete_note, "Delete note")
    map("/", function() pick("live_grep") end, "Search notes")
    map("f", function() pick("find_files") end, "Find note")
    map("R", render_tree, "Refresh")
    map("<Tab>", function() focus(S.note_win) end, "Focus note")
    map("q", M.close, "Close notes")
end

-- Omni completion of note names after [[
function M.complete(findstart, base)
    if findstart == 1 then
        local before = vim.api.nvim_get_current_line():sub(1, vim.fn.col(".") - 1)
        local s = before:find("%[%[[^%]]*$")
        return s and s + 1 or -3
    end
    local slugs = S and S.store:list() or {}
    if base ~= "" then
        slugs = vim.fn.matchfuzzy(slugs, base)
    end
    return vim.tbl_map(function(slug) return { word = slug .. "]]", abbr = slug } end, slugs)
end

local function setup_note_buf(buf)
    vim.bo[buf].buflisted = false
    if vim.b[buf].devnotes then
        return
    end
    vim.b[buf].devnotes = true
    vim.bo[buf].omnifunc = "v:lua.require'devnotes.ui'.complete"
    local function map(lhs, fn, desc)
        vim.keymap.set("n", lhs, function()
            if M.is_open() then
                fn()
            end
        end, { buffer = buf, desc = desc })
    end
    map("<CR>", follow_link, "Follow link")
    map("<BS>", back, "Previous note")
    map("<Tab>", function() focus(S.tree_win) end, "Focus tree")
    map("q", M.close, "Close notes")
    vim.keymap.set("i", "[[", "[[<C-x><C-o>", { buffer = buf, desc = "Complete note link" })
end

local function reposition()
    if not M.is_open() then
        return
    end
    local geo = layout(S.standalone)
    vim.api.nvim_win_set_config(S.tree_win, geo.tree)
    vim.api.nvim_win_set_config(S.note_win, geo.note)
end

local function autocmds()
    local pattern = S.store.dir .. "/*.md"
    vim.api.nvim_create_autocmd("BufEnter", {
        group = group,
        pattern = pattern,
        callback = function(args)
            setup_note_buf(args.buf)
            highlight_links(args.buf)
        end,
    })
    vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
        group = group,
        pattern = pattern,
        callback = function(args) highlight_links(args.buf) end,
    })
    vim.api.nvim_create_autocmd("BufLeave", {
        group = group,
        pattern = pattern,
        callback = function(args)
            if vim.bo[args.buf].modified then
                vim.cmd("silent write")
            end
        end,
    })
    vim.api.nvim_create_autocmd("BufWritePost", { group = group, pattern = pattern, callback = render_tree })
    vim.api.nvim_create_autocmd("WinClosed", {
        group = group,
        callback = function(args)
            local win = tonumber(args.match)
            if S and (win == S.tree_win or win == S.note_win) then
                vim.schedule(M.close)
            end
        end,
    })
    vim.api.nvim_create_autocmd("VimResized", { group = group, callback = reposition })
    vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = set_highlights })
end

-- opts: { dir = project dir, standalone = quit nvim on close }
function M.open(opts)
    if M.is_open() then
        focus(S.note_win)
        return
    end
    set_highlights()
    S = { store = Store.new(opts.dir), standalone = opts.standalone, history = {}, expanded = {}, rows = {} }

    S.tree_buf = vim.api.nvim_create_buf(false, true)
    vim.bo[S.tree_buf].bufhidden = "wipe"
    vim.bo[S.tree_buf].filetype = "devnotes"
    local geo = layout(opts.standalone)
    S.tree_win = vim.api.nvim_open_win(S.tree_buf, false, vim.tbl_extend("force", geo.tree, {
        border = "rounded",
        style = "minimal",
        title = " " .. S.store.name .. " ",
    }))
    vim.wo[S.tree_win].cursorline = true
    vim.wo[S.tree_win].wrap = false

    -- Placeholder buffer until the first note is edited into the window
    local placeholder = vim.api.nvim_create_buf(false, true)
    vim.bo[placeholder].bufhidden = "wipe"
    S.note_win = vim.api.nvim_open_win(placeholder, true, vim.tbl_extend("force", geo.note, { border = "rounded" }))
    vim.wo[S.note_win].wrap = true
    vim.wo[S.note_win].linebreak = true

    tree_keymaps(S.tree_buf)
    autocmds()
    M.open_note(ROOT)
end

function M.close()
    if not S then
        return
    end
    local s = S
    save_all(s.store)
    S = nil
    vim.api.nvim_clear_autocmds({ group = group })
    for _, win in ipairs({ s.tree_win, s.note_win }) do
        if vim.api.nvim_win_is_valid(win) then
            vim.api.nvim_win_close(win, true)
        end
    end
    for _, b in ipairs(note_bufs(s.store)) do
        vim.api.nvim_buf_delete(b, { force = true })
    end
    if s.standalone then
        vim.cmd("qa")
    end
end

return M
