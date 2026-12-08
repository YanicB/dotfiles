-- Per-project notes folder, kept outside the repo so notes never get committed
local links = require("devnotes.links")

local Store = {}
Store.__index = Store

local function base_dir()
    if vim.env.DEVNOTES_HOME then
        return vim.env.DEVNOTES_HOME
    end
    return (vim.env.XDG_DATA_HOME or vim.fn.expand("~/.local/share")) .. "/devnotes"
end

-- Git root of dir, or dir itself outside a repo
local function project_root(dir)
    local out = vim.fn.systemlist({ "git", "-C", dir, "rev-parse", "--show-toplevel" })
    if vim.v.shell_error == 0 and out[1] and out[1] ~= "" then
        return out[1]
    end
    return dir
end

local function write(path, text)
    local f = assert(io.open(path, "w"))
    f:write(text)
    f:close()
end

local function read(path)
    local f = io.open(path, "r")
    if not f then
        return nil
    end
    local text = f:read("*a")
    f:close()
    return text
end

function Store.new(dir)
    local root = vim.fn.fnamemodify(project_root(dir), ":p"):gsub("/$", "")
    local self = setmetatable({}, Store)
    self.root = root
    self.name = vim.fn.fnamemodify(root, ":t")
    self.dir = base_dir() .. "/" .. self.name .. "-" .. vim.fn.sha256(root):sub(1, 6)
    vim.fn.mkdir(self.dir, "p")
    -- Real path, since nvim resolves symlinks in buffer names
    self.dir = vim.uv.fs_realpath(self.dir)
    write(self.dir .. "/.root", root .. "\n")
    if not self:exists("index") then
        write(self:path("index"), "# " .. self.name .. "\n\nStart here. Wrap a name in double brackets to link a note.\n")
    end
    return self
end

function Store:path(slug)
    return self.dir .. "/" .. slug .. ".md"
end

function Store:exists(slug)
    return vim.fn.filereadable(self:path(slug)) == 1
end

function Store:slug_of(path)
    local dir = vim.fn.fnamemodify(path, ":p:h")
    if dir ~= self.dir or not path:match("%.md$") then
        return nil
    end
    return vim.fn.fnamemodify(path, ":t:r")
end

-- Sorted slugs of every note on disk
function Store:list()
    local out = vim.tbl_map(function(path)
        return vim.fn.fnamemodify(path, ":t:r")
    end, vim.fn.glob(self.dir .. "/*.md", false, true))
    table.sort(out)
    return out
end

-- { slug = text } for every note on disk
function Store:read_all()
    local notes = {}
    for _, path in ipairs(vim.fn.glob(self.dir .. "/*.md", false, true)) do
        notes[vim.fn.fnamemodify(path, ":t:r")] = read(path) or ""
    end
    return notes
end

function Store:create(slug, title)
    if not self:exists(slug) then
        write(self:path(slug), "# " .. title .. "\n")
    end
end

function Store:delete(slug)
    os.remove(self:path(slug))
end

-- Renames the file and rewrites links in every note; false if the target exists
function Store:rename(old, new)
    if old == new or self:exists(new) then
        return false
    end
    assert(os.rename(self:path(old), self:path(new)))
    for slug, text in pairs(self:read_all()) do
        local updated = links.rewrite(text, old, new)
        if updated ~= text then
            write(self:path(slug), updated)
        end
    end
    return true
end

return Store
