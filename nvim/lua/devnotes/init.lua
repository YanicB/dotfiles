-- Per-project architecture notes, linked into a tree with [[wiki links]]
local ui = require("devnotes.ui")

local M = {}

-- Notes for the project of the current file (or cwd)
function M.toggle()
    if ui.is_open() then
        ui.close()
        return
    end
    local file_dir = vim.fn.expand("%:p:h")
    ui.open({ dir = vim.fn.isdirectory(file_dir) == 1 and file_dir or vim.fn.getcwd() })
end

-- Full-screen notes that quit nvim on close (bin/devnotes, Rex popup)
function M.standalone()
    local function open()
        ui.open({ dir = vim.fn.getcwd(), standalone = true })
    end
    if vim.v.vim_did_enter == 1 then
        open()
    else
        vim.api.nvim_create_autocmd("VimEnter", { once = true, callback = open })
    end
end

return M
