-- blink.cmp source for GitHub Copilot that also works in the middle of a line.
--
-- Two behaviours of copilot-language-server make every stock Copilot plugin
-- return nothing inside a query, an HTML tag or a call's arguments:
--
--   1. It refuses any position whose line continues with something other than
--      closing punctuation ("Invalid middle of the line"), without asking the
--      model.
--   2. It feeds the other open documents to the model as context. When the real
--      buffer is one of them the model sees the unfinished line as already
--      written and answers with an empty completion.
--
-- So real buffers are never attached. Each request opens a "shadow" copy of the
-- buffer in which the text after the cursor is moved to the next line, asks for
-- completions at the (now) end of the line, and closes the copy again.
--
-- It uses the panel request (`textDocument/copilotPanelCompletion`) rather than
-- the inline one: both cost one credit, but the panel samples 10 solutions and
-- allows multi-line ones anywhere. Two single-line suggestions and one
-- multi-line suggestion are picked from them.
--
-- If that comes back empty, it asks once more without the text after the cursor
-- and cuts the answer where that text starts again.
--
-- Requests are manual only. One trigger is one request (two when the first is
-- empty or hangs), whatever is typed next.

---@class CopilotSource
---@field ctx_id? integer blink context the state below belongs to
---@field response? table finished response of that context
---@field waiting? fun(response: table)[] callbacks waiting for that response
---@field cancel? fun() cancels the request in flight
local M = {}

local MAX_SINGLE_LINE = 2
local MAX_ITEMS = 3
local TIMEOUT_MS = 5000 -- requests normally take 0.3-1s, but occasionally hang
local ATTEMPTS = 2

-- Neovim filetypes whose LSP language id has a different name
local LANGUAGE_IDS = {
    bash = "shellscript",
    htmldjango = "html",
    mysql = "sql",
    plsql = "sql",
    sh = "shellscript",
    zsh = "shellscript",
}

local function notify(msg, level)
    vim.notify(msg, level or vim.log.levels.INFO, { title = "Copilot" })
end

-- ============================================================================
-- Language server client
-- ============================================================================

local client_id ---@type integer?
local on_ready = {} ---@type fun(client?: vim.lsp.Client)[]
local doc_version = 0

local function flush_ready(client)
    local callbacks = on_ready
    on_ready = {}
    for _, callback in ipairs(callbacks) do
        callback(client)
    end
end

--- Run `callback` with the initialized client, starting the server if needed.
---@param callback fun(client?: vim.lsp.Client)
local function with_client(callback)
    local client = client_id and vim.lsp.get_client_by_id(client_id)
    if client and client.initialized and not client:is_stopped() then
        return callback(client)
    end

    table.insert(on_ready, callback)
    if #on_ready > 1 then
        return -- already starting
    end

    local cmd = vim.fn.exepath("copilot-language-server")
    if cmd == "" then
        notify("copilot-language-server not found, install it with :Mason", vim.log.levels.ERROR)
        return flush_ready(nil)
    end

    local root = vim.fs.root(0, ".git") or vim.fn.getcwd()
    local editor = { name = "Neovim", version = tostring(vim.version()) }
    local ignore = function() end

    client_id = vim.lsp.start({
        name = "copilot_inline",
        cmd = { cmd, "--stdio" },
        root_dir = root,
        init_options = { editorInfo = editor, editorPluginInfo = editor },
        settings = { telemetry = { telemetryLevel = "off" } },
        handlers = {
            didChangeStatus = ignore,
            statusNotification = ignore,
            ["didChangeStatus/v2"] = ignore,
            ["window/logMessage"] = ignore,
        },
        on_init = function(client_ready)
            vim.schedule(function()
                flush_ready(client_ready)
            end)
        end,
        on_exit = function()
            vim.schedule(function()
                client_id = nil
                flush_ready(nil)
            end)
        end,
    }, { attach = false })

    if not client_id then
        flush_ready(nil)
    end
end

--- Sign in through GitHub's device flow. Only needed once per machine.
function M.sign_in()
    with_client(function(client)
        if not client then
            return
        end
        client:request("signIn", vim.empty_dict(), function(err, result)
            if err then
                return notify(err.message, vim.log.levels.ERROR)
            end
            if not result.userCode then
                return notify("Already signed in as " .. (result.user or "?"))
            end
            vim.fn.setreg("+", result.userCode)
            notify(("Enter code %s (copied) at %s"):format(result.userCode, result.verificationUri))
            client:exec_cmd(result.command, {}, function(cmd_err, res)
                if cmd_err then
                    return notify(cmd_err.message, vim.log.levels.ERROR)
                end
                notify(res and res.status == "OK" and "Signed in as " .. res.user or "Sign in failed")
            end)
        end)
    end)
end

-- ============================================================================
-- Text helpers
-- ============================================================================

--- Whether `text` closes a bracket or quote that it did not open itself.
local function has_unmatched_closer(text)
    local openers = { [")"] = "(", ["]"] = "[", ["}"] = "{", [">"] = "<" }
    for closer, opener in pairs(openers) do
        local _, closed = text:gsub(vim.pesc(closer), "")
        local _, opened = text:gsub(vim.pesc(opener), "")
        if closed > opened then
            return true
        end
    end
    for _, quote in ipairs({ '"', "'", "`" }) do
        local _, count = text:gsub(quote, "")
        if count % 2 == 1 then
            return true
        end
    end
    return false
end

--- Drop the end of `text` when it repeats what already follows the cursor.
--- Short overlaps are ambiguous (`foo(x)` before `)` is fine), so those are only
--- dropped when they would leave a bracket or quote closed twice.
---@param text string
---@param after string text between the cursor and the end of the line
function M.trim_overlap(text, after)
    after = vim.trim(after)
    for len = math.min(#text, #after), 1, -1 do
        if text:sub(-len) == after:sub(1, len) then
            if len >= 4 or has_unmatched_closer(text) then
                return text:sub(1, -len - 1)
            end
            return text
        end
    end
    return text
end

--- Cut a completion of the whole line where the text after the cursor starts.
---@param text string
---@param after string text between the cursor and the end of the line
---@return string? text nil when `after` does not show up, so the text can't be used
function M.cut_at(text, after)
    local line = text:match("^[^\n]*")
    after = vim.trim(after)
    local index = line:find(after, 1, true)
    local word = after:match("^[%w_]+")
    if not index and word then
        index = line:find("%f[%w_]" .. word .. "%f[^%w_]")
    end
    if not index then
        return nil
    end
    text = line:sub(1, index - 1)
    -- The space before `after` is already in the buffer
    return (text:gsub("%s+$", ""))
end

--- Turn one server item into the text to insert at the cursor.
---@return { text: string, start: integer, rest?: string }? nil when it can't be inserted
local function to_insertion(item, req, whole_line)
    local col = #req.before
    local text = item.insertText
    local start = vim.str_byteindex(req.before, "utf-16", item.range.start.character, false)
    local typed = req.before:sub(start + 1)

    -- Insert only what is new, unless the server also changed the indentation
    if vim.startswith(text, typed) then
        text, start = text:sub(#typed + 1), col
    end

    if whole_line then
        text = M.cut_at(text, req.after) or ""
    else
        text = M.trim_overlap(text, req.after)
    end
    if vim.trim(text) == "" then
        return nil
    end

    local after = vim.trim(req.after)
    if after == "" or not text:find("\n") then
        return { text = text, start = start }
    end

    -- A multi-line answer in the middle of a line. When it writes the rest of the
    -- line and goes on below it, insert the part before that text at the cursor
    -- and the lines after it below the current line.
    local index = start == col and text:find(after .. "\n", 1, true)
    if index and not text:sub(1, index - 1):find("\n") then
        local head = text:sub(1, index - 1)
        if req.after:match("^%s") then
            head = head:gsub("%s+$", "")
        end
        return { text = head, start = start, rest = text:sub(index + #after) }
    end

    -- Otherwise the rest of the line ends up after the last inserted line, which
    -- only works for self-contained code such as a closure passed as argument
    if has_unmatched_closer(text) then
        return nil
    end
    return { text = text, start = start }
end

--- Convert the server's items to blink items: up to two single-line suggestions,
--- then a multi-line one. All columns are byte offsets.
---@param items table[]
---@param req { row: integer, before: string, after: string, keyword: string, filetype: string }
---@param whole_line? boolean the items were requested without the text after the cursor
function M.to_blink_items(items, req, whole_line)
    local seen, single, multi = {}, {}, {}
    for _, item in ipairs(items) do
        local insertion = to_insertion(item, req, whole_line)
        local key = insertion and insertion.text .. "\0" .. (insertion.rest or "")
        if insertion and not seen[key] then
            seen[key] = true
            insertion.command = item.command
            local is_multi = insertion.rest or insertion.text:find("\n")
            table.insert(is_multi and multi or single, insertion)
        end
    end

    -- Fill the slots the other kind leaves empty
    local picked = vim.list_slice(single, 1, math.max(MAX_SINGLE_LINE, MAX_ITEMS - #multi))
    vim.list_extend(picked, vim.list_slice(multi, 1, MAX_ITEMS - #picked))

    local col = #req.before
    local eol = { line = req.row, character = col + #req.after }
    local line_end = { start = eol, ["end"] = eol }
    local result = {}
    for i, insertion in ipairs(picked) do
        local text, rest = insertion.text, insertion.rest
        local shown = rest and text .. req.after .. rest or text
        local lines = vim.split(vim.trim(shown), "\n", { plain = true })
        result[i] = {
            label = lines[1] .. (#lines > 1 and " ⏎" or ""),
            -- Start with the word being typed, or blink would filter the item out
            filterText = req.keyword .. shown,
            sortText = tostring(i),
            kind = vim.lsp.protocol.CompletionItemKind.Event,
            insertTextFormat = vim.lsp.protocol.InsertTextFormat.PlainText,
            cursor_column = col,
            textEdit = {
                newText = text,
                range = {
                    start = { line = req.row, character = insertion.start },
                    ["end"] = { line = req.row, character = col },
                },
            },
            additionalTextEdits = rest and { { newText = rest, range = line_end } } or nil,
            documentation = {
                kind = "markdown",
                value = ("```%s\n%s\n```"):format(req.filetype, shown),
            },
            data = { command = insertion.command },
        }
    end
    return result
end

-- ============================================================================
-- Request
-- ============================================================================

--- Request completions at the cursor of the current buffer.
---@param keyword string word being typed before the cursor
---@param callback fun(items: table[], err?: string)
---@return fun() cancel
local function request(keyword, callback)
    local buf = vim.api.nvim_get_current_buf()
    local cursor = vim.api.nvim_win_get_cursor(0)
    local row = cursor[1] - 1
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local line = lines[row + 1]
    local filetype = vim.bo[buf].filetype
    local req = {
        row = row,
        before = line:sub(1, cursor[2]),
        after = line:sub(cursor[2] + 1),
        keyword = keyword,
        filetype = filetype,
    }

    -- The shadow copies: what follows the cursor goes to the next line, or away
    local mid_line = vim.trim(req.after) ~= ""
    lines[row + 1] = mid_line and req.before or line
    local whole_line_text = table.concat(lines, "\n") .. "\n"
    if mid_line then
        table.insert(lines, row + 2, req.after)
    end
    local split_text = table.concat(lines, "\n") .. "\n"

    local name = vim.api.nvim_buf_get_name(buf)
    local uri = vim.uri_from_fname(name ~= "" and name or vim.fn.getcwd() .. "/untitled")
    local done = false
    local cancel_current = function() end

    local function finish(items, err)
        if not done then
            done = true
            callback(items, err)
        end
    end

    local function attempt(client, number, whole_line)
        if done then
            return
        end
        doc_version = doc_version + 1
        local version, settled, request_id = doc_version, false, nil

        client:notify("textDocument/didOpen", {
            textDocument = {
                uri = uri,
                languageId = LANGUAGE_IDS[filetype] or filetype,
                version = version,
                text = whole_line and whole_line_text or split_text,
            },
        })

        -- Returns false when this attempt was already over
        local function settle()
            if settled then
                return false
            end
            settled = true
            client:notify("textDocument/didClose", { textDocument = { uri = uri } })
            return true
        end

        cancel_current = function()
            if settle() and request_id then
                client:cancel_request(request_id)
            end
        end

        local _, id = client:request("textDocument/copilotPanelCompletion", {
            textDocument = { uri = uri, version = version },
            position = { line = row, character = vim.str_utfindex(req.before, "utf-16") },
        }, function(err, result)
            if not settle() then
                return
            end
            if err then
                return finish({}, err.message)
            end
            local items = M.to_blink_items(result and result.items or {}, req, whole_line)
            if #items == 0 and mid_line and number < ATTEMPTS then
                return attempt(client, number + 1, true)
            end
            finish(items)
        end)
        request_id = id

        vim.defer_fn(function()
            if settled then
                return
            end
            cancel_current()
            if number < ATTEMPTS then
                attempt(client, number + 1, whole_line)
            else
                finish({}, "Request timed out")
            end
        end, TIMEOUT_MS)
    end

    with_client(function(client)
        if not client then
            return finish({})
        end
        attempt(client, 1)
    end)

    return function()
        done = true
        cancel_current()
    end
end

-- ============================================================================
-- blink.cmp source
-- ============================================================================

function M.new()
    return setmetatable({}, { __index = M })
end

function M:enabled()
    return vim.bo.buftype == ""
end

function M:get_completions(ctx, callback)
    local empty = { is_incomplete_forward = false, is_incomplete_backward = false, items = {} }

    if ctx.trigger.initial_kind ~= "manual" then
        return callback(empty)
    end

    -- blink asks again on every keystroke while a source is pending or empty.
    -- The same context is the same trigger: reuse its request.
    if self.ctx_id == ctx.id then
        if self.response then
            callback(vim.deepcopy(self.response))
        else
            table.insert(self.waiting, callback)
        end
        return
    end

    if self.cancel then
        self.cancel()
    end
    self.ctx_id, self.response, self.waiting = ctx.id, nil, { callback }

    local keyword = ctx.line:sub(ctx.bounds.start_col, ctx.cursor[2])
    self.cancel = request(keyword, function(items, err)
        if self.ctx_id ~= ctx.id then
            return
        end
        if err then
            notify(err, vim.log.levels.WARN)
        elseif #items == 0 then
            notify("No suggestions")
        end
        self.cancel = nil
        self.response = vim.tbl_extend("force", empty, { items = items })
        local waiting = self.waiting
        self.waiting = {}
        for _, cb in ipairs(waiting) do
            cb(vim.deepcopy(self.response))
        end
    end)
end

--- Insert the item, then report the acceptance as the server's protocol asks.
function M:execute(_, item, resolve, default_implementation)
    default_implementation()
    local client = client_id and vim.lsp.get_client_by_id(client_id)
    local command = item.data and item.data.command
    if client and command then
        client:request("workspace/executeCommand", {
            command = command.command,
            arguments = command.arguments,
        }, function() end)
    end
    resolve()
end

return M
