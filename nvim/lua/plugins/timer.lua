-- Countdown timer; logic lives in lua/timer.lua so its state survives config reloads
return {
    dir = ".",
    name = "timer",
    lazy = false,
    keys = {
        { "<leader>ts", function() require("timer").start() end, desc = "Start timer" },
        { "<leader>tp", function() require("timer").toggle_pause() end, desc = "Pause/resume timer" },
        { "<leader>tx", function() require("timer").stop() end, desc = "Stop timer" },
        { "<leader>tt", function() require("timer").toggle() end, desc = "Toggle timer in statusline" },
    },
    config = function() end,
}
