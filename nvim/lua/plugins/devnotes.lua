-- Project architecture notes as a linked tree; logic lives in lua/devnotes/
return {
    dir = ".",
    name = "devnotes",
    lazy = false,
    keys = {
        { "<leader>m", function() require("devnotes").toggle() end, desc = "Project notes" },
    },
    config = function() end,
}
