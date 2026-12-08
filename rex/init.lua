-- Rex config: https://www.superlogical.com/rex/docs/customize/config

local DEVNOTES_LABEL = "devnotes"

-- Working directory of whatever runs in the block (nvim, claude, a shell)
local function block_cwd(block_id)
    local p = rex.block.call("com.superlogical.terminal", "process", { block_id = block_id })
    if p and p.foreground and p.foreground.cwd then
        return p.foreground.cwd
    end
    return os.getenv("HOME")
end

-- ID of the block labeled `label` in the session, if any
local function find_block(label)
    local view = rex.session.view{}
    for _, window in ipairs(view and view.windows or {}) do
        for _, layer in ipairs(window.layers or {}) do
            for _, block in ipairs(layer.blocks or {}) do
                if block.label == label then
                    return block.block_id
                end
            end
        end
    end
end

-- Project notes in a floating layer over the focused block; quitting nvim closes it
rex.action{
    name = "devnotes",
    title = "Project Notes",
    keywords = "notes architecture",
    run = function(ctx)
        -- Already open: bring it forward instead of stacking another
        local existing = find_block(DEVNOTES_LABEL)
        if existing then
            rex.session.focus_block{ block_id = existing }
            return
        end
        local _, err = rex.session.new_layer{
            bounds = { 0.075, 0.075, 0.85, 0.85 },
            focus = true,
            layout = rex.layout.block{
                flavor = "com.superlogical.terminal.shell",
                label = DEVNOTES_LABEL,
                options = {
                    command = { os.getenv("HOME") .. "/.local/bin/devnotes" },
                    cwd = ctx.block_id and block_cwd(ctx.block_id) or os.getenv("HOME"),
                },
            },
        }
        if err ~= nil then
            error(err, 0)
        end
    end,
}

rex.bind("shift+cmd+m", "devnotes")
