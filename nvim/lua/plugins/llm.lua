-- Local LLM integration using Ollama
local M = {}

-- Configuration
local config = {
    model = "qwen2.5-coder:3b", -- Small, fast model for quick explanations
    host = "http://localhost:11434",
}

-- Get selected text or current line
local function get_text()
    local mode = vim.fn.mode()
    if mode == "v" or mode == "V" then
        vim.cmd('noau normal! "vy')
        return vim.fn.getreg("v")
    else
        return vim.fn.getline(".")
    end
end

-- Create floating window for response
local function show_response(response)
    local lines = vim.split(response, "\n")
    local width = 60
    local max_height = 15

    -- Calculate wrapped line count for height
    local wrapped_lines = 0
    for _, line in ipairs(lines) do
        wrapped_lines = wrapped_lines + math.max(1, math.ceil(#line / width))
    end
    local height = math.min(max_height, math.max(3, wrapped_lines))

    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)

    local win = vim.api.nvim_open_win(buf, true, {
        relative = "cursor",
        row = 1,
        col = 0,
        width = width,
        height = height,
        style = "minimal",
        border = "rounded",
        title = " LLM ",
        title_pos = "center",
    })

    vim.api.nvim_set_option_value("modifiable", false, { buf = buf })
    vim.api.nvim_set_option_value("bufhidden", "wipe", { buf = buf })
    vim.api.nvim_set_option_value("filetype", "markdown", { buf = buf })
    vim.api.nvim_set_option_value("wrap", true, { win = win })
    vim.api.nvim_set_option_value("linebreak", true, { win = win })

    -- Scroll with j/k, close with q/Esc
    vim.keymap.set("n", "j", "<C-e>", { buffer = buf })
    vim.keymap.set("n", "k", "<C-y>", { buffer = buf })
    vim.keymap.set("n", "q", function() vim.api.nvim_win_close(win, true) end, { buffer = buf })
    vim.keymap.set("n", "<Esc>", function() vim.api.nvim_win_close(win, true) end, { buffer = buf })
end

-- Ask LLM for explanation
function M.explain()
    local text = get_text()
    if text == "" then
        vim.notify("No text to explain", vim.log.levels.WARN)
        return
    end

    local ft = vim.bo.filetype
    local prompt = string.format(
        "Explain this %s code in one short sentence. Be concise:\n\n%s",
        ft ~= "" and ft or "code",
        text
    )

    vim.notify("Asking LLM...", vim.log.levels.INFO)

    local cmd = string.format(
        [[curl -s %s/api/generate -d '{"model": "%s", "prompt": %s, "stream": false}']],
        config.host,
        config.model,
        vim.json.encode(prompt)
    )

    vim.fn.jobstart(cmd, {
        stdout_buffered = true,
        on_stdout = function(_, data)
            if data and data[1] and data[1] ~= "" then
                local ok, result = pcall(vim.json.decode, data[1])
                if ok and result.response then
                    vim.schedule(function()
                        show_response(result.response)
                    end)
                elseif ok and result.error then
                    vim.schedule(function()
                        vim.notify("LLM error: " .. result.error, vim.log.levels.ERROR)
                    end)
                end
            end
        end,
        on_stderr = function(_, data)
            if data and data[1] and data[1] ~= "" then
                vim.schedule(function()
                    vim.notify("LLM error: " .. table.concat(data, "\n"), vim.log.levels.ERROR)
                end)
            end
        end,
    })
end

-- Ask custom question about selected code
function M.ask()
    local text = get_text()
    if text == "" then
        vim.notify("No text selected", vim.log.levels.WARN)
        return
    end

    vim.ui.input({ prompt = "Ask about code: " }, function(question)
        if not question or question == "" then
            return
        end

        local ft = vim.bo.filetype
        local prompt = string.format(
            "Answer briefly about this %s code:\n\nCode:\n%s\n\nQuestion: %s",
            ft ~= "" and ft or "code",
            text,
            question
        )

        vim.notify("Asking LLM...", vim.log.levels.INFO)

        local cmd = string.format(
            [[curl -s %s/api/generate -d '{"model": "%s", "prompt": %s, "stream": false}']],
            config.host,
            config.model,
            vim.json.encode(prompt)
        )

        vim.fn.jobstart(cmd, {
            stdout_buffered = true,
            on_stdout = function(_, data)
                if data and data[1] and data[1] ~= "" then
                    local ok, result = pcall(vim.json.decode, data[1])
                    if ok and result.response then
                        vim.schedule(function()
                            show_response(result.response)
                        end)
                    elseif ok and result.error then
                        vim.schedule(function()
                            vim.notify("LLM error: " .. result.error, vim.log.levels.ERROR)
                        end)
                    end
                end
            end,
        })
    end)
end

-- Chat: persistent conversation with history, shown in a side float
local chat = { messages = {}, buf = nil, win = nil, busy = false, gen = 0 }

local function chat_buf()
    if chat.buf and vim.api.nvim_buf_is_valid(chat.buf) then
        return chat.buf
    end
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_set_option_value("filetype", "markdown", { buf = buf })
    vim.api.nvim_set_option_value("modifiable", false, { buf = buf })

    local close = function()
        if chat.win and vim.api.nvim_win_is_valid(chat.win) then
            vim.api.nvim_win_close(chat.win, true)
        end
    end
    vim.keymap.set("n", "q", close, { buffer = buf })
    vim.keymap.set("n", "<Esc>", close, { buffer = buf })
    vim.keymap.set("n", "<CR>", function() M.chat_followup() end, { buffer = buf })

    chat.buf = buf
    return buf
end

-- Replace lines from `from` (0-based) to the end of the chat buffer
local function chat_set_tail(from, lines)
    local buf = chat_buf()
    vim.api.nvim_set_option_value("modifiable", true, { buf = buf })
    vim.api.nvim_buf_set_lines(buf, from, -1, false, lines)
    vim.api.nvim_set_option_value("modifiable", false, { buf = buf })
    if chat.win and vim.api.nvim_win_is_valid(chat.win) then
        vim.api.nvim_win_set_cursor(chat.win, { vim.api.nvim_buf_line_count(buf), 0 })
    end
end

local function chat_append(lines)
    local buf = chat_buf()
    local count = vim.api.nvim_buf_line_count(buf)
    local empty = count == 1 and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == ""
    chat_set_tail(empty and 0 or count, lines)
end

function M.chat_open()
    if chat.win and vim.api.nvim_win_is_valid(chat.win) then
        vim.api.nvim_set_current_win(chat.win)
        return
    end
    local width = math.max(50, math.floor(vim.o.columns * 0.4))
    local height = vim.o.lines - 4
    chat.win = vim.api.nvim_open_win(chat_buf(), true, {
        relative = "editor",
        row = 1,
        col = vim.o.columns - width - 2,
        width = width,
        height = height,
        style = "minimal",
        border = "rounded",
        title = " LLM Chat ",
        title_pos = "center",
    })
    vim.api.nvim_set_option_value("wrap", true, { win = chat.win })
    vim.api.nvim_set_option_value("linebreak", true, { win = chat.win })
    vim.api.nvim_win_set_cursor(chat.win, { vim.api.nvim_buf_line_count(chat.buf), 0 })
end

function M.chat_toggle()
    if chat.win and vim.api.nvim_win_is_valid(chat.win) then
        vim.api.nvim_win_close(chat.win, true)
    else
        M.chat_open()
    end
end

function M.chat_reset()
    chat.messages = {}
    chat.busy = false
    chat.gen = chat.gen + 1
    chat_set_tail(0, {})
end

local function chat_send(code, ft, question)
    if chat.busy then
        vim.notify("LLM is still answering", vim.log.levels.WARN)
        return
    end

    local content = question
    local shown = {}
    if code then
        content = string.format("```%s\n%s\n```\n\n%s", ft, code, question)
        vim.list_extend(shown, { "```" .. ft })
        vim.list_extend(shown, vim.split(code, "\n"))
        vim.list_extend(shown, { "```", "" })
    end
    table.insert(chat.messages, { role = "user", content = content })

    if #chat.messages > 1 then
        chat_append({ "" })
    end
    chat_append(vim.list_extend({ "## You", "" }, vim.list_extend(shown, vim.split(question, "\n"))))
    chat_append({ "", "## LLM", "" })
    local answer_line = vim.api.nvim_buf_line_count(chat.buf)
    chat_append({ "_thinking..._" })
    M.chat_open()

    local messages = {
        { role = "system", content = "You are a concise coding assistant. Answer briefly." },
    }
    vim.list_extend(messages, chat.messages)
    local body = vim.json.encode({ model = config.model, messages = messages, stream = false })

    chat.busy = true
    local gen = chat.gen
    local done = false
    -- reply is the assistant message on success, or an error string
    local function finish(reply)
        vim.schedule(function()
            if done or gen ~= chat.gen then
                return
            end
            done = true
            chat.busy = false
            if type(reply) == "table" then
                table.insert(chat.messages, reply)
                chat_set_tail(answer_line, vim.split(reply.content, "\n"))
            else
                table.remove(chat.messages) -- drop the failed question so it can be retried
                chat_set_tail(answer_line, { "_error: " .. reply .. "_" })
            end
        end)
    end

    vim.fn.jobstart({ "curl", "-s", config.host .. "/api/chat", "-d", body }, {
        stdout_buffered = true,
        on_stdout = function(_, data)
            local ok, result = pcall(vim.json.decode, table.concat(data, ""))
            if ok and result.message then
                finish(result.message)
            elseif ok and result.error then
                finish(result.error)
            end
        end,
        on_exit = function(_, code)
            finish(code ~= 0 and ("curl exited with " .. code) or "unexpected response from Ollama")
        end,
    })
end

local function chat_prompt(code, ft)
    vim.ui.input({ prompt = "Chat: " }, function(question)
        if question and question ~= "" then
            chat_send(code, ft, question)
        end
    end)
end

-- Start a new chat about the selected code (or current line)
function M.chat_new()
    local text = get_text()
    if text == "" then
        vim.notify("No text selected", vim.log.levels.WARN)
        return
    end
    local ft = vim.bo.filetype
    M.chat_reset()
    chat_prompt(text, ft ~= "" and ft or "code")
end

-- Follow up in the current chat; includes the selection only in visual mode
function M.chat_followup()
    local mode = vim.fn.mode()
    local code, ft
    if mode == "v" or mode == "V" then
        code = get_text()
        ft = vim.bo.filetype ~= "" and vim.bo.filetype or "code"
    end
    chat_prompt(code, ft)
end

-- Set model
function M.set_model(model)
    config.model = model
    vim.notify("LLM model set to: " .. model, vim.log.levels.INFO)
end

return {
    dir = ".",
    name = "llm",
    lazy = false,
    keys = {
        { "<leader>le", function() M.explain() end, mode = { "n", "v" }, desc = "LLM explain code" },
        { "<leader>la", function() M.ask() end, mode = { "n", "v" }, desc = "LLM ask about code" },
        { "<leader>lc", function() M.chat_new() end, mode = { "n", "v" }, desc = "LLM new chat" },
        { "<leader>lf", function() M.chat_followup() end, mode = { "n", "v" }, desc = "LLM chat follow-up" },
        { "<leader>lo", function() M.chat_toggle() end, desc = "LLM toggle chat window" },
    },
    config = function()
        vim.api.nvim_create_user_command("LLMChatReset", function() M.chat_reset() end, {})
        vim.api.nvim_create_user_command("LLMModel", function(opts)
            M.set_model(opts.args)
        end, { nargs = 1 })
    end,
}
