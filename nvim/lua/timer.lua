-- Countdown timer shown in the statusline
local M = {}

local timer = nil
local end_time = nil
local label = nil
local paused_remaining = nil -- seconds left, set while paused
local pinned_file = vim.fn.stdpath("state") .. "/timer_pinned"

-- Parse durations like "25", "25m", "90s", "1h30m" into seconds (bare number = minutes)
local function parse_duration(input)
    input = input:gsub("%s+", "")
    if input:match("^%d+$") then
        return tonumber(input) * 60
    end
    local total = 0
    for num, unit in input:gmatch("(%d+)([hms])") do
        total = total + tonumber(num) * ({ h = 3600, m = 60, s = 1 })[unit]
    end
    return total > 0 and total or nil
end

local function format_time(secs)
    local h = math.floor(secs / 3600)
    local m = math.floor(secs % 3600 / 60)
    local s = secs % 60
    if h > 0 then
        return string.format("%d:%02d:%02d", h, m, s)
    end
    return string.format("%02d:%02d", m, s)
end

local function remaining()
    if paused_remaining then
        return paused_remaining
    end
    return math.max(0, end_time - os.time())
end

-- Statusline component: shows a running timer, or "--:--" when pinned and idle
function M.status()
    if not end_time then
        return vim.uv.fs_stat(pinned_file) and "󰔛 --:--" or ""
    end
    local icon = paused_remaining and "󰏤 " or "󰔛 "
    local text = icon .. format_time(remaining())
    return label and (text .. " " .. label) or text
end

local function stop_tick()
    if timer then
        timer:stop()
        timer:close()
        timer = nil
    end
end

function M.stop(silent)
    stop_tick()
    end_time = nil
    paused_remaining = nil
    label = nil
    vim.cmd.redrawstatus()
    if not silent then
        vim.notify("Timer stopped", vim.log.levels.INFO)
    end
end

local function finish()
    local msg = label and ("Timer done: " .. label) or "Timer done"
    M.stop(true)
    vim.notify(msg, vim.log.levels.WARN)
end

local function start_tick()
    timer = vim.uv.new_timer()
    timer:start(1000, 1000, vim.schedule_wrap(function()
        if remaining() == 0 then
            finish()
        else
            vim.cmd.redrawstatus()
        end
    end))
end

function M.start()
    local ok, input = pcall(vim.fn.input, { prompt = "Timer (e.g. 25, 90s, 1h30m): ", cancelreturn = "" })
    if not ok or input == "" then
        return
    end

    -- Optional label after the duration: "25m write tests"
    local duration, text = input:match("^%s*(%S+)%s*(.-)%s*$")
    local secs = parse_duration(duration)
    if not secs then
        vim.notify("Invalid duration: " .. duration, vim.log.levels.ERROR)
        return
    end

    M.stop(true)
    end_time = os.time() + secs
    label = text ~= "" and text or nil

    start_tick()
    vim.cmd.redrawstatus()
    vim.notify("Timer started: " .. format_time(secs), vim.log.levels.INFO)
end

-- Pause a running timer, or resume a paused one
function M.toggle_pause()
    if not end_time then
        vim.notify("No timer running", vim.log.levels.WARN)
        return
    end
    if paused_remaining then
        end_time = os.time() + paused_remaining
        paused_remaining = nil
        start_tick()
        vim.notify("Timer resumed", vim.log.levels.INFO)
    else
        paused_remaining = remaining()
        stop_tick()
        vim.notify("Timer paused", vim.log.levels.INFO)
    end
    vim.cmd.redrawstatus()
end

-- Pin the timer to the statusline, persisted across sessions
function M.toggle()
    if vim.uv.fs_stat(pinned_file) then
        os.remove(pinned_file)
        vim.notify("Timer hidden from statusline", vim.log.levels.INFO)
    else
        local file = io.open(pinned_file, "w")
        if file then
            file:close()
        end
        vim.notify("Timer pinned to statusline", vim.log.levels.INFO)
    end
    vim.cmd.redrawstatus()
end

return M
