local M = {}

--------------------------------------------------------------------------------
-- 1. FILE & TEXT UTILITIES
--------------------------------------------------------------------------------

function M.copy_project_path()
    local buf_name = vim.api.nvim_buf_get_name(0)
    if buf_name == "" then
        vim.notify("No file in current buffer", vim.log.levels.WARN)
        return
    end

    -- Find the project root directory (e.g., where .git lives)
    local root = vim.fs.root(0, { ".git", "package.json", "Makefile" }) or vim.fn.getcwd()

    -- Calculate path relative to that root
    local path = vim.fs.relpath(root, buf_name) or buf_name

    vim.fn.setreg("+", path)
    vim.notify("Copied: " .. path)
end

---Override the current buffer's filetype through a picker, mirroring
---`:setfiletype {language}` (which also fires the |FileType| autocommand).
---Suggestions come from `:setfiletype` argument completion, i.e. every
---syntax/ftplugin language on 'runtimepath', plus the buffer's current one.
function M.set_buffer_filetype()
    local buf = vim.api.nvim_get_current_buf()
    local current = vim.bo[buf].filetype

    local seen = {}
    local filetypes = {}
    for _, ft in ipairs(vim.fn.getcompletion("", "filetype")) do
        -- `syntax/nosyntax.vim` is not a real language.
        if ft ~= "nosyntax" and not seen[ft] then
            seen[ft] = true
            filetypes[#filetypes + 1] = ft
        end
    end
    table.sort(filetypes)

    -- Keep the buffer's current filetype at the top and always selectable.
    local current_idx = vim.fn.index(filetypes, current)
    if current_idx >= 0 then
        table.remove(filetypes, current_idx + 1)
    end
    if current ~= "" then
        table.insert(filetypes, 1, current)
    end

    vim.ui.select(filetypes, {
        prompt = current ~= "" and ("Filetype (current: " .. current .. ")") or "Filetype",
        format_item = function(ft)
            return ft == current and (ft .. "  (current)") or ft
        end,
    }, function(choice)
        if not choice then
            return
        end
        if not vim.api.nvim_buf_is_valid(buf) then
            vim.notify("Cannot set filetype: buffer is no longer valid", vim.log.levels.WARN)
            return
        end

        vim.api.nvim_buf_call(buf, function()
            vim.cmd("setfiletype " .. choice)
        end)
        vim.notify(("Filetype set to '%s'"):format(choice), vim.log.levels.INFO)
    end)
end

function M.trim_whitespace_file()
    local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    for i, line in ipairs(lines) do
        lines[i] = line:gsub("%s+$", "")
    end
    vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
    print("Trailing whitespace trimmed in file!")
end

function M.trim_whitespace_selection()
    -- Exit visual mode to force Neovim to update '< and '> marks
    vim.cmd("normal! \27")

    local start_line = vim.fn.line("'<") - 1
    local end_line = vim.fn.line("'>")

    local lines = vim.api.nvim_buf_get_lines(0, start_line, end_line, false)
    for i, line in ipairs(lines) do
        lines[i] = line:gsub("%s+$", "")
    end

    vim.api.nvim_buf_set_lines(0, start_line, end_line, false, lines)
    print("Trailing whitespace trimmed in selection!")
end

--- Copy the current line number to the `+` register.
function M.copy_line_number()
    local line = vim.fn.line(".")
    vim.fn.setreg("+", tostring(line))
    vim.notify("Copied: " .. line)
end

--- Copy the visual selection's line range to the `+` register as
--- `<first>:<last>`. A one-line selection copies just the line number.
function M.copy_line_number_range()
    -- Exit visual mode so the '< and '> marks are up to date
    vim.cmd("normal! \27")

    local first = vim.fn.line("'<")
    local last = vim.fn.line("'>")
    if first > last then
        first, last = last, first
    end

    local text = first == last and tostring(first) or (first .. ":" .. last)
    vim.fn.setreg("+", text)
    vim.notify("Copied: " .. text)
end

function M.delete_all_marks()
    -- Delete local marks (a-z) across all loaded buffers
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_loaded(buf) then
            vim.api.nvim_buf_call(buf, function()
                vim.cmd("delmarks!")
            end)
        end
    end

    -- Delete global marks (A-Z, 0-9)
    vim.cmd("delmarks A-Z0-9")

    vim.notify("Cleared all marks across all buffers", vim.log.levels.INFO)
end

function M.delete_line_marks()
    local cur_line = vim.fn.line(".")
    local marks = vim.fn.getmarklist()
    vim.list_extend(marks, vim.fn.getmarklist(vim.api.nvim_get_current_buf()))

    local deleted_count = 0
    for _, mark in ipairs(marks) do
        if mark.pos[2] == cur_line then
            -- Remove only the leading single quote
            local mark_name = mark.mark:sub(2)

            -- Only delete user-created marks (a-z, A-Z, 0-9)
            if mark_name:match("^[a-zA-Z0-9]$") then
                vim.cmd("delmarks " .. mark_name)
                deleted_count = deleted_count + 1
            end
        end
    end

    if deleted_count > 0 then
        vim.notify("Deleted " .. deleted_count .. " mark(s) from line " .. cur_line .. ".", vim.log.levels.INFO)
    else
        vim.notify("No user marks found on line " .. cur_line .. ".", vim.log.levels.WARN)
    end
end

--------------------------------------------------------------------------------
-- 2. SEARCH & PICKERS
--------------------------------------------------------------------------------

function M.grep_latin1()
    Snacks.picker.grep({
        cwd = LazyVim.root(),
        icon = { icon = "󱥰", hl = "SnacksIconCandy" },
        prompt = "Grep (Latin1)> ",
        args = { "--encoding", "latin1" },
        win = { preview = { wrap = true } },
        previewers = { file = { ft = nil } },
    })
end

--------------------------------------------------------------------------------
-- 3. GIT & DIFFING
--------------------------------------------------------------------------------

function M.diffview_compare_branches()
    local actions = require("telescope.actions")
    local action_state = require("telescope.actions.state")

    require("telescope.builtin").git_branches({
        prompt_title = "Select Base Branch",
        attach_mappings = function(prompt_bufnr, _)
            actions.select_default:replace(function()
                local base_branch = action_state.get_selected_entry().value
                actions.close(prompt_bufnr)

                require("telescope.builtin").git_branches({
                    prompt_title = "Compare " .. base_branch .. " with:",
                    attach_mappings = function(prompt_bufnr2, _)
                        actions.select_default:replace(function()
                            local target_branch = action_state.get_selected_entry().value
                            actions.close(prompt_bufnr2)
                            vim.cmd("DiffviewOpen " .. base_branch .. ".." .. target_branch)
                        end)
                        return true
                    end,
                })
            end)
            return true
        end,
    })
end

function M.diff_two_buffers()
    local actions = require("telescope.actions")
    local action_state = require("telescope.actions.state")

    require("telescope.builtin").buffers({
        attach_mappings = function(prompt_bufnr, _)
            actions.select_default:replace(function()
                local picker = action_state.get_current_picker(prompt_bufnr)
                local selections = picker:get_multi_selection()

                if #selections ~= 2 then
                    actions.close(prompt_bufnr)
                    vim.notify("You must select exactly 2 buffers using <Tab>", vim.log.levels.ERROR)
                    return
                end

                actions.close(prompt_bufnr)
                -- Open the first buffer directly in a new tab so no unnamed
                -- empty buffer is left behind (as `tabnew` + `:buffer` would).
                vim.cmd("tab sbuffer " .. selections[1].bufnr)
                vim.cmd("diffthis")
                vim.cmd("vsplit")
                vim.cmd("buffer " .. selections[2].bufnr)
                vim.cmd("diffthis")
                vim.cmd("wincmd h")
            end)
            return true
        end,
    })
end

--------------------------------------------------------------------------------
-- 4. CONVERTERS & TRANSFORMATIONS
--------------------------------------------------------------------------------

function M.toggle_date_timestamp()
    vim.cmd('normal! "xy')
    local text = vim.fn.getreg("x"):gsub("^%s*(.-)%s*$", "%1")
    local new_text = ""

    if text:match("^%d+$") then
        new_text = os.date("%Y-%m-%d %H:%M:%S", tonumber(text))
        print("Converted Timestamp -> Date")
    else
        local y, m, d, hr, min, sec = text:match("(%d+)-(%d+)-(%d+) (%d+):(%d+):(%d+)")
        if y then
            new_text = tostring(os.time({ year = y, month = m, day = d, hour = hr, min = min, sec = sec }))
            print("Converted Date -> Timestamp")
        else
            print("Error: Selection is not a valid timestamp or YYYY-MM-DD HH:MM:SS string")
            return
        end
    end

    vim.cmd("normal! gvd")
    vim.api.nvim_put({ new_text }, "c", false, true)
end

local function hex_to_hsl(hex)
    local r = tonumber(hex:sub(1, 2), 16) / 255
    local g = tonumber(hex:sub(3, 4), 16) / 255
    local b = tonumber(hex:sub(5, 6), 16) / 255
    local max, min = math.max(r, g, b), math.min(r, g, b)
    local h, s, l = 0, 0, (max + min) / 2

    if max ~= min then
        local d = max - min
        s = l > 0.5 and d / (2 - max - min) or d / (max + min)
        if max == r then
            h = (g - b) / d + (g < b and 6 or 0)
        elseif max == g then
            h = (b - r) / d + 2
        elseif max == b then
            h = (r - g) / d + 4
        end
        h = h / 6
    end

    local function fmt(val)
        return (string.format("%.2f", val):gsub("%.?0+$", ""))
    end
    return string.format("hsl(%s, %s%%, %s%%)", fmt(h * 360), fmt(s * 100), fmt(l * 100))
end

local function hsl_to_hex(h, s, l)
    h, s, l = h / 360, s / 100, l / 100
    local function hue2rgb(p, q, t)
        if t < 0 then
            t = t + 1
        end
        if t > 1 then
            t = t - 1
        end
        if t < 1 / 6 then
            return p + (q - p) * 6 * t
        end
        if t < 1 / 2 then
            return q
        end
        if t < 2 / 3 then
            return p + (q - p) * (2 / 3 - t) * 6
        end
        return p
    end

    local r, g, b
    if s == 0 then
        r, g, b = l, l, l
    else
        local q = l < 0.5 and l * (1 + s) or l + s - l * s
        local p = 2 * l - q
        r, g, b = hue2rgb(p, q, h + 1 / 3), hue2rgb(p, q, h), hue2rgb(p, q, h - 1 / 3)
    end

    return string.format(
        "#%02x%02x%02x",
        math.floor(r * 255 + 0.5),
        math.floor(g * 255 + 0.5),
        math.floor(b * 255 + 0.5)
    )
end

function M.toggle_hex_hsl()
    local line = vim.api.nvim_get_current_line()
    local col = vim.api.nvim_win_get_cursor(0)[2] + 1

    for start_idx, hex_val, end_idx in line:gmatch("()#(%x%x%x%x%x%x)()") do
        if col >= start_idx and col <= end_idx - 1 then
            vim.api.nvim_set_current_line(line:sub(1, start_idx - 1) .. hex_to_hsl(hex_val) .. line:sub(end_idx))
            return
        end
    end

    for start_idx, h, s, l, end_idx in line:gmatch("()hsl%(([%d%.]+)%s*,%s*([%d%.]+)%%?%s*,%s*([%d%.]+)%%?%)()") do
        if col >= start_idx and col <= end_idx - 1 then
            vim.api.nvim_set_current_line(
                line:sub(1, start_idx - 1) .. hsl_to_hex(tonumber(h), tonumber(s), tonumber(l)) .. line:sub(end_idx)
            )
            return
        end
    end

    vim.notify("No Hex or HSL format found under cursor", vim.log.levels.WARN)
end

--- Decode a PHP `serialize()` payload into an ordered intermediate tree.
--- Scalars stay plain; arrays/objects become `{ type = ..., entries = { ... } }`
--- so key order (which Lua tables cannot preserve) survives into the JSON.
local function php_unserialize(text, allow_trailing)
    local pos = 1
    local text_length = #text
    local refs = {}
    local ref_id = 0

    local function fail(message)
        error(("invalid PHP serialized data at byte %d: %s"):format(pos, message), 0)
    end

    local function take(count)
        if pos + count - 1 > text_length then
            fail("unexpected end of input")
        end
        local chunk = text:sub(pos, pos + count - 1)
        pos = pos + count
        return chunk
    end

    local function expect(token)
        if text:sub(pos, pos + #token - 1) ~= token then
            fail(("expected %q"):format(token))
        end
        pos = pos + #token
    end

    local function read_until(token)
        local stop = text:find(token, pos, true)
        if not stop then
            fail(("expected %q"):format(token))
        end
        local value = text:sub(pos, stop - 1)
        pos = stop + #token
        return value
    end

    -- PHP mangles private/protected property names with NUL bytes
    -- (`\0Class\0name` / `\0*\0name`); expose the readable part as the JSON key.
    local function clean_key(key)
        if type(key) == "table" and key.type == "number" then
            return tonumber(key.raw)
        end
        if type(key) == "string" then
            -- `%z` rather than a literal NUL: Lua patterns cannot contain one.
            return (key:gsub("^%z[^%z]*%z", ""))
        end
        return key
    end

    local parse_value

    local function parse_entries(count)
        local entries = {}
        for index = 1, count do
            local key = parse_value(true)
            local value = parse_value()
            entries[index] = { key = clean_key(key), value = value }
        end
        expect("}")
        return entries
    end

    parse_value = function(is_key)
        -- PHP numbers references by value only (array keys are not counted),
        -- including the root value and pre-order for containers; mirror that so
        -- `R`/`r` resolve to the right node.
        local id
        if not is_key then
            ref_id = ref_id + 1
            id = ref_id
        end

        local function record(value)
            if id then
                refs[id] = value
            end
            return value
        end

        local kind = text:sub(pos, pos)

        if kind == "N" then
            expect("N;")
            return record(vim.NIL)
        end

        if kind == "b" then
            expect("b:")
            local raw = read_until(";")
            if raw ~= "0" and raw ~= "1" then
                fail("invalid boolean " .. raw)
            end
            return record(raw == "1")
        end

        if kind == "i" then
            expect("i:")
            local raw = read_until(";")
            if not raw:match("^-?%d+$") then
                fail("invalid integer " .. raw)
            end
            return record({ type = "number", raw = raw })
        end

        if kind == "d" then
            expect("d:")
            local raw = read_until(";")
            if raw == "NAN" or raw == "INF" or raw == "-INF" then
                -- JSON has no non-finite numbers; keep the marker as a string.
                return record(raw)
            end
            if not tonumber(raw) then
                fail("invalid float " .. raw)
            end
            return record({ type = "number", raw = raw })
        end

        if kind == "s" then
            expect("s:")
            local count = tonumber(read_until(':"'))
            if not count then
                fail("invalid string length")
            end
            local value = take(count)
            expect('";')
            return record(value)
        end

        if kind == "a" then
            expect("a:")
            local count = tonumber(read_until(":{"))
            if not count then
                fail("invalid array length")
            end
            local node = { type = "array", entries = {} }
            if id then
                refs[id] = node
            end
            node.entries = parse_entries(count)
            return node
        end

        if kind == "O" then
            expect("O:")
            local class_length = tonumber(read_until(':"'))
            if not class_length then
                fail("invalid class name length")
            end
            local class = take(class_length)
            expect('":')
            local count = tonumber(read_until(":{"))
            if not count then
                fail("invalid object property count")
            end
            local node = { type = "object", class = class, entries = {} }
            if id then
                refs[id] = node
            end
            node.entries = parse_entries(count)
            return node
        end

        if kind == "C" then
            expect("C:")
            local class_length = tonumber(read_until(':"'))
            if not class_length then
                fail("invalid class name length")
            end
            take(class_length)
            expect('":')
            local count = tonumber(read_until(":{"))
            if not count then
                fail("invalid payload length")
            end
            local payload = take(count)
            expect("}")
            -- Custom `Serializable` payloads are opaque; return them verbatim.
            return record(payload)
        end

        if kind == "E" then
            expect("E:")
            local name_length = tonumber(read_until(':"'))
            if not name_length then
                fail("invalid enum name length")
            end
            local name = take(name_length)
            expect('";')
            return record((name:gsub(":", "::", 1)))
        end

        if kind == "R" or kind == "r" then
            expect(kind .. ":")
            local target = tonumber(read_until(";"))
            if not target then
                fail("invalid reference")
            end
            local value = refs[target]
            if value == nil then
                fail(("unknown reference %d"):format(target))
            end
            return record(value)
        end

        fail(("unsupported type %q"):format(kind))
    end

    local value = parse_value()
    if not allow_trailing and pos <= text_length then
        fail("trailing data")
    end
    return value, pos
end

--- Unserialize a PHP payload, also unwrapping a string that is itself a
--- serialized array/object (doubly serialized database values, e.g.
--- `s:54304:"O:36:\"...":23:{...}";`).
local function php_unserialize_deep(text, depth)
    depth = depth or 0
    local value = php_unserialize(text)
    if type(value) == "string" and depth < 8 and value:match("^[aOC]:") then
        local ok, nested = pcall(php_unserialize_deep, value, depth + 1)
        if ok then
            return nested
        end
    end
    return value
end

local simple_json_escapes = {
    ['"'] = '"',
    ["\\"] = "\\",
    ["/"] = "/",
    b = "\b",
    f = "\f",
    n = "\n",
    r = "\r",
    t = "\t",
}

--- Decode a JSON string literal, tolerating stray backslashes (for example a
--- PHP namespace such as `App\Domain` pasted with single backslashes).
local function decode_json_string(raw)
    local ok, decoded = pcall(vim.json.decode, raw)
    if ok and type(decoded) == "string" then
        return decoded
    end

    local body = raw:sub(2, -2)
    local result = {}
    local index = 1
    while index <= #body do
        local char = body:sub(index, index)
        if char ~= "\\" then
            result[#result + 1] = char
            index = index + 1
        else
            local next_char = body:sub(index + 1, index + 1)
            if next_char == "u" then
                local hex = body:sub(index + 2, index + 5)
                local code = hex:match("^%x%x%x%x$") and tonumber(hex, 16)
                if code then
                    if code >= 0xD800 and code <= 0xDBFF and body:sub(index + 6, index + 7) == "\\u" then
                        local low = tonumber(body:sub(index + 8, index + 11), 16)
                        if low and low >= 0xDC00 and low <= 0xDFFF then
                            code = 0x10000 + (code - 0xD800) * 0x400 + (low - 0xDC00)
                            index = index + 6
                        end
                    end
                    result[#result + 1] = vim.fn.nr2char(code)
                    index = index + 6
                else
                    result[#result + 1] = "\\u"
                    index = index + 2
                end
            elseif simple_json_escapes[next_char] then
                result[#result + 1] = simple_json_escapes[next_char]
                index = index + 2
            else
                -- Preserve the backslash for unknown escapes (`\D` -> `\D`).
                result[#result + 1] = "\\" .. next_char
                index = index + 2
            end
        end
    end
    return table.concat(result)
end

--- Parse JSON text into the same ordered tree format as `php_unserialize`,
--- decoding any string value that contains a PHP `serialize()` payload
--- (e.g. a Laravel queue payload's `data.command` field).
local function json_parse(text)
    local pos = 1
    local text_length = #text

    local function fail(message)
        error(("invalid JSON at byte %d: %s"):format(pos, message), 0)
    end

    local function skip_ws()
        pos = text:find("[^ \t\r\n]", pos) or text_length + 1
    end

    local function is_closing_quote(is_key)
        local probe = pos + 1
        while probe <= text_length do
            local char = text:sub(probe, probe)
            if char == " " or char == "\t" or char == "\r" or char == "\n" then
                probe = probe + 1
            else
                break
            end
        end
        if probe > text_length then
            return true
        end
        local next_char = text:sub(probe, probe)
        if is_key then
            return next_char == ":"
        end
        return next_char == "," or next_char == "}" or next_char == "]"
    end

    local function parse_string(is_key)
        if text:sub(pos, pos) ~= '"' then
            fail("expected string")
        end
        local start = pos
        pos = pos + 1
        while pos <= text_length do
            local char = text:sub(pos, pos)
            if char == "\\" then
                pos = pos + 2
            elseif char == '"' and is_closing_quote(is_key) then
                pos = pos + 1
                return decode_json_string(text:sub(start, pos - 1))
            else
                pos = pos + 1
            end
        end
        fail("unterminated string")
    end

    local function parse_number()
        local raw = text:sub(pos):match("^-?%d+%.?%d*[eE]?[+-]?%d*")
        if not raw or not tonumber(raw) then
            fail("invalid number")
        end
        pos = pos + #raw
        return { type = "number", raw = raw }
    end

    local parse_value

    parse_value = function()
        skip_ws()
        local char = text:sub(pos, pos)

        if char == '"' then
            local str = parse_string(false)
            local ok, php_value = pcall(php_unserialize_deep, str)
            if ok then
                return php_value
            end
            return str
        end

        if char == "{" then
            pos = pos + 1
            local entries = {}
            skip_ws()
            if text:sub(pos, pos) == "}" then
                pos = pos + 1
                return { type = "object", entries = entries }
            end
            while true do
                skip_ws()
                local key = parse_string(true)
                skip_ws()
                if text:sub(pos, pos) ~= ":" then
                    fail("expected ':'")
                end
                pos = pos + 1
                entries[#entries + 1] = { key = key, value = parse_value() }
                skip_ws()
                char = text:sub(pos, pos)
                if char == "," then
                    pos = pos + 1
                elseif char == "}" then
                    pos = pos + 1
                    break
                else
                    fail("expected ',' or '}'")
                end
            end
            return { type = "object", entries = entries }
        end

        if char == "[" then
            pos = pos + 1
            local entries = {}
            skip_ws()
            if text:sub(pos, pos) == "]" then
                pos = pos + 1
                return { type = "array", entries = entries }
            end
            while true do
                entries[#entries + 1] = { key = #entries, value = parse_value() }
                skip_ws()
                char = text:sub(pos, pos)
                if char == "," then
                    pos = pos + 1
                elseif char == "]" then
                    pos = pos + 1
                    break
                else
                    fail("expected ',' or ']'")
                end
            end
            return { type = "array", entries = entries }
        end

        if text:sub(pos, pos + 3) == "true" then
            pos = pos + 4
            return true
        end
        if text:sub(pos, pos + 4) == "false" then
            pos = pos + 5
            return false
        end
        if text:sub(pos, pos + 3) == "null" then
            pos = pos + 4
            return vim.NIL
        end

        if char == "-" or char:match("%d") then
            return parse_number()
        end

        fail(("unexpected character %q"):format(char))
    end

    local value = parse_value()
    skip_ws()
    if pos <= text_length then
        fail("trailing data")
    end
    return value
end

local json_escapes = {
    ['"'] = '\\"',
    ["\\"] = "\\\\",
    ["\b"] = "\\b",
    ["\f"] = "\\f",
    ["\n"] = "\\n",
    ["\r"] = "\\r",
    ["\t"] = "\\t",
}

local function json_string(value)
    local escaped = value:gsub('[%z\1-\31\\"]', function(char)
        return json_escapes[char] or ("\\u%04x"):format(char:byte())
    end)
    return '"' .. escaped .. '"'
end

--- Encode the tree produced by `php_unserialize` as pretty JSON.
local function json_encode(value)
    local seen = {}
    local encode

    local function encode_entries(entries, as_list, depth)
        local pad = ("  "):rep(depth + 1)
        local parts = {}
        for index, entry in ipairs(entries) do
            if as_list then
                parts[index] = pad .. encode(entry.value, depth + 1)
            else
                parts[index] = pad .. json_string(tostring(entry.key)) .. ": " .. encode(entry.value, depth + 1)
            end
        end
        return table.concat(parts, ",\n")
    end

    encode = function(node, depth)
        if node == vim.NIL then
            return "null"
        end

        local node_type = type(node)
        if node_type == "string" then
            return json_string(node)
        end
        if node_type == "boolean" then
            return node and "true" or "false"
        end
        if node_type == "number" then
            return tostring(node)
        end
        if node_type ~= "table" then
            return "null"
        end
        if node.type == "number" then
            return node.raw
        end
        if node.type ~= "array" and node.type ~= "object" then
            return "{}"
        end
        if seen[node] then
            -- PHP references can form cycles, which JSON cannot express.
            return "null"
        end

        seen[node] = true
        local entries = node.entries
        local result

        if #entries == 0 then
            result = node.type == "array" and "[]" or "{}"
        else
            local as_list = node.type == "array"
            for index, entry in ipairs(entries) do
                if type(entry.key) ~= "number" or entry.key ~= index - 1 then
                    as_list = false
                    break
                end
            end

            local open, close = as_list and "[" or "{", as_list and "]" or "}"
            local body = encode_entries(entries, as_list, depth)
            result = open .. "\n" .. body .. "\n" .. ("  "):rep(depth) .. close
        end

        seen[node] = nil
        return result
    end

    return encode(value, 0)
end

--- Decode the quoted byte string used by Redis `SET` output (for example
--- `~/test-unserialize`): `\xHH` becomes a byte and `\"` a quote; any other
--- backslash is a literal backslash rather than an escape introducer.
local function unescape_quoted_bytes(text)
    local result = {}
    local index = 1
    while index <= #text do
        local char = text:sub(index, index)
        if char == "\\" then
            local next_char = text:sub(index + 1, index + 1)
            local hex = text:sub(index + 2, index + 3)
            if next_char == "x" and #hex == 2 and hex:match("^%x%x$") then
                result[#result + 1] = string.char(tonumber(hex, 16))
                index = index + 4
            elseif next_char == '"' then
                result[#result + 1] = '"'
                index = index + 2
            else
                result[#result + 1] = "\\"
                index = index + 1
            end
        else
            result[#result + 1] = char
            index = index + 1
        end
    end
    return table.concat(result)
end

--- Fallback byte-string decoder for standard C/Redis escaping (`\\`, `\n`,
--- `\t`, `\xHH`, …).
local function unescape_standard_bytes(text)
    local simple = {
        n = "\n",
        r = "\r",
        t = "\t",
        b = "\b",
        a = "\a",
        ['"'] = '"',
        ["\\"] = "\\",
    }
    local result = {}
    local index = 1
    while index <= #text do
        local char = text:sub(index, index)
        if char == "\\" then
            local next_char = text:sub(index + 1, index + 1)
            local hex = text:sub(index + 2, index + 3)
            if next_char == "x" and #hex == 2 and hex:match("^%x%x$") then
                result[#result + 1] = string.char(tonumber(hex, 16))
                index = index + 4
            elseif simple[next_char] then
                result[#result + 1] = simple[next_char]
                index = index + 2
            else
                result[#result + 1] = "\\" .. next_char
                index = index + 2
            end
        else
            result[#result + 1] = char
            index = index + 1
        end
    end
    return table.concat(result)
end

local function run_stdin_filter(cmd, input)
    local ok, proc = pcall(vim.system, cmd, { stdin = input })
    if not ok then
        return nil, tostring(proc)
    end
    local completed = proc:wait()
    if completed.code ~= 0 then
        local message = completed.stderr and vim.trim(completed.stderr) or ""
        return nil, message ~= "" and message or "decompression failed"
    end
    return completed.stdout
end

local zstd_magic = string.char(0x28, 0xb5, 0x2f, 0xfd)
local gzip_magic = string.char(0x1f, 0x8b)

--- Decompress zstd, gzip or zlib bytes; other input is returned unchanged.
local function decompress_bytes(raw)
    if raw:sub(1, 4) == zstd_magic then
        return run_stdin_filter({ "zstd", "-q", "-d", "-c" }, raw)
    end

    if raw:sub(1, 2) == gzip_magic then
        return run_stdin_filter({
            "python3",
            "-c",
            "import sys, gzip; sys.stdout.buffer.write(gzip.decompress(sys.stdin.buffer.read()))",
        }, raw)
    end

    local first, second = raw:byte(1, 2)
    if first and second and first % 16 == 8 and (first * 256 + second) % 31 == 0 then
        return run_stdin_filter({
            "python3",
            "-c",
            "import sys, zlib; sys.stdout.buffer.write(zlib.decompress(sys.stdin.buffer.read()))",
        }, raw)
    end

    return raw
end

--- Parse PHP's default session serialization (`key|serialized_value` pairs)
--- into an ordered tree.
local function php_session_to_tree(text)
    local entries = {}
    local index = 1
    local total = #text
    while index <= total do
        local bar = text:find("|", index, true)
        if not bar then
            return nil, ("invalid PHP session data at byte %d: expected '|'"):format(index)
        end
        local key = text:sub(index, bar - 1)
        if key == "" then
            return nil, ("invalid PHP session data at byte %d: empty key"):format(index)
        end
        local remainder = text:sub(bar + 1)
        local ok, value, next_pos = pcall(php_unserialize, remainder, true)
        if not ok then
            return nil, ("invalid PHP session value for %q: %s"):format(key, tostring(value))
        end
        if type(value) == "string" and value:match("^[aOC]:") then
            local nested_ok, nested = pcall(php_unserialize_deep, value)
            if nested_ok then
                value = nested
            end
        end
        entries[#entries + 1] = { key = key, value = value }
        index = bar + next_pos
    end
    if #entries == 0 then
        return nil, "empty PHP session data"
    end
    return { type = "object", entries = entries }
end

--- Decode JSON, PHP serialize() or PHP session data into the ordered tree.
local function decode_structured(text)
    text = text:match("^%s*(.-)%s*$")
    if text == "" then
        return nil, "empty input"
    end

    local first = text:sub(1, 1)
    if first == "{" or first == "[" then
        local ok, value = pcall(json_parse, text)
        if not ok then
            return nil, "JSON decode failed: " .. tostring(value)
        end
        return value
    end

    if text:match("^N;") or text:match("^[abidsOCERr]:") then
        local ok, value = pcall(php_unserialize_deep, text)
        if not ok then
            return nil, "PHP unserialize failed: " .. tostring(value)
        end
        return value
    end

    if text:find("|", 1, true) then
        local node, err = php_session_to_tree(text)
        if not node then
            return nil, "PHP session decode failed: " .. tostring(err)
        end
        return node
    end

    local ok, value = pcall(php_unserialize_deep, text)
    if ok then
        return value
    end
    return nil, "PHP unserialize failed: " .. tostring(value)
end

--- Convert a PHP `serialize()` string to pretty-printed JSON.
--- Also accepts JSON containing PHP serialized strings (for example a Laravel
--- queue payload whose `data.command` field is serialized) and decodes those
--- strings into JSON values. Redis `SET "key" "escaped-bytes"` values whose
--- payload is compressed (zstd/zlib/gzip) PHP session data are unwrapped too.
--- Returns the JSON string, or `nil` plus an error message.
function M.php_unserialize_to_json(text)
    text = text:match("^%s*(.-)%s*$")
    local set_body = text:match('^%s*SET%s+"[^"]*"%s+"([%s%S]*)"%s*$')
    local value, err

    if set_body then
        local raw = unescape_quoted_bytes(set_body)
        local decompressed, decompress_err = decompress_bytes(raw)
        if decompressed then
            value, err = decode_structured(decompressed)
        else
            err = "decompression failed: " .. tostring(decompress_err)
        end

        if not err then
            local fallback = unescape_standard_bytes(set_body)
            if fallback ~= raw then
                local fallback_bytes = decompress_bytes(fallback)
                if fallback_bytes then
                    local fallback_value, fallback_err = decode_structured(fallback_bytes)
                    if not fallback_err then
                        value, err = fallback_value, nil
                    end
                end
            end
        end
    else
        value, err = decode_structured(text)
    end

    if err then
        return nil, err
    end

    local encoded_ok, json = pcall(json_encode, value)
    if not encoded_ok then
        return nil, "JSON encoding failed: " .. tostring(json)
    end
    return json
end

--- Replace the visual selection with the JSON form of a PHP serialized string.
function M.php_unserialize_selection()
    -- `mode()` still reports the active visual mode here; `visualmode()` only
    -- remembers the last one and is empty until visual mode has been left once.
    local mode = vim.fn.mode()
    if mode ~= "v" and mode ~= "V" and mode ~= "\22" then
        mode = "v"
    end
    vim.cmd("normal! \27")

    local start_pos = vim.fn.getpos("'<")
    local end_pos = vim.fn.getpos("'>")
    local ok, region = pcall(vim.fn.getregion, start_pos, end_pos, { type = mode })
    if not ok or not region or #region == 0 or table.concat(region, ""):match("^%s*$") then
        vim.notify("No serialized PHP string selected", vim.log.levels.WARN)
        return
    end

    local text = table.concat(region, "\n"):gsub("^%s+", ""):gsub("%s+$", "")
    local json, err = M.php_unserialize_to_json(text)
    if not json then
        vim.notify(err, vim.log.levels.ERROR)
        return
    end

    local start_row, start_col = start_pos[2] - 1, start_pos[3] - 1
    local end_row, end_col = end_pos[2] - 1, end_pos[3]
    if mode == "V" then
        start_col = 0
        local line = vim.api.nvim_buf_get_lines(0, end_row, end_row + 1, false)[1] or ""
        end_col = #line
    end

    vim.api.nvim_buf_set_text(0, start_row, start_col, end_row, end_col, vim.split(json, "\n", { plain = true }))
    vim.notify("PHP unserialize: converted selection to JSON", vim.log.levels.INFO)
end

--------------------------------------------------------------------------------
-- 5. SPELLCHECK (CSPELL) INTEGRATION
--------------------------------------------------------------------------------

_G.cspell_active = true

function M.jump_to_typo(dir)
    return function()
        if not _G.cspell_active then
            vim.notify("Spell check is currently turned off!", vim.log.levels.WARN, { title = "Spell Checker" })
            return
        end

        local bufnr = vim.api.nvim_get_current_buf()
        local cursor = vim.api.nvim_win_get_cursor(0)
        local crow, ccol = cursor[1] - 1, cursor[2]
        local diagnostics = vim.diagnostic.get(bufnr)
        local typos = {}

        for _, d in ipairs(diagnostics) do
            if d.source and d.source:lower():match("cspell") then
                table.insert(typos, d)
            end
        end

        if #typos == 0 then
            vim.notify("No typos found in this file!", vim.log.levels.INFO, { title = "Spell Checker" })
            return
        end

        table.sort(typos, function(a, b)
            if a.lnum == b.lnum then
                return a.col < b.col
            end
            return a.lnum < b.lnum
        end)

        local target = nil
        if dir == "next" then
            for _, d in ipairs(typos) do
                if d.lnum > crow or (d.lnum == crow and d.col > ccol) then
                    target = d
                    break
                end
            end
            target = target or typos[1]
        else
            for i = #typos, 1, -1 do
                local d = typos[i]
                if d.lnum < crow or (d.lnum == crow and d.col < ccol) then
                    target = d
                    break
                end
            end
            target = target or typos[#typos]
        end

        if target then
            if vim.diagnostic.jump then
                vim.diagnostic.jump({ diagnostic = target })
            else
                vim.api.nvim_win_set_cursor(0, { target.lnum + 1, target.col })
            end
        end
    end
end

function M.toggle_cspell()
    _G.cspell_active = not _G.cspell_active

    for ns_id, ns in pairs(vim.diagnostic.get_namespaces()) do
        if ns.name:lower():match("cspell") then
            vim.diagnostic.config({
                underline = _G.cspell_active,
                virtual_text = _G.cspell_active,
                signs = _G.cspell_active,
            }, ns_id)
        end
    end

    if _G.cspell_active then
        vim.notify("CSpell Turned ON (Squiggles Visible)", vim.log.levels.INFO, { title = "Spell Checker" })
    else
        vim.notify("CSpell Turned OFF (Squiggles Hidden)", vim.log.levels.WARN, { title = "Spell Checker" })
    end
end

vim.api.nvim_create_autocmd("LspAttach", {
    group = vim.api.nvim_create_augroup("CSpellWorkspaceToggle", { clear = true }),
    callback = function(args)
        local client = vim.lsp.get_client_by_id(args.data.client_id)
        if client and client.name == "cspell_ls" then
            local ns_id = vim.lsp.diagnostic.get_namespace(client.id)
            if not _G.cspell_active then
                vim.diagnostic.config({ underline = false, virtual_text = false, signs = false }, ns_id)
            end
        end
    end,
})

--------------------------------------------------------------------------------
-- 6. BROWSER INTEROP (WSL + DISTROBOX)
--------------------------------------------------------------------------------

-- `vim.ui.open`'s default handler on Linux is `xdg-open`. Inside a Distrobox
-- container that resolves to Distrobox's own host-delegating wrapper
-- (`/usr/local/bin/xdg-open` -> `distrobox-host-exec`), and the host process it
-- spawns runs with a sanitized PATH that drops the `/mnt/c/...` Windows interop
-- directories. On WSL, xdg-open only picks its WSL handler when `explorer.exe`
-- is reachable (xdg-utils 1.2.1: `/proc/version` contains "microsoft" AND
-- `command -v explorer.exe`), so inside the container detection fails and it
-- falls through to the generic method: no `BROWSER`, no GUI browser, only the
-- text-browser loop -> exits 3 "no method available", which Neovim reports as
-- `vim.ui.open: command failed (3): { "xdg-open", ... }` on `gx`.
--
-- Fix: when Neovim runs in a container on a WSL kernel with working interop,
-- open things directly with the Windows binaries by absolute path, mirroring
-- the host xdg-open's own WSL branch (rundll32 for URIs, explorer.exe for
-- files/directories). Native Linux (no WSL kernel) keeps the stock handler, so
-- the same config keeps working there unchanged.
do
    local rundll32 = "/mnt/c/Windows/System32/rundll32.exe"
    local explorer = "/mnt/c/Windows/explorer.exe"

    local is_wsl = vim.uv.os_uname().release:find("microsoft", 1, true) ~= nil
    local has_interop = vim.uv.fs_stat(rundll32) ~= nil and vim.uv.fs_stat(explorer) ~= nil
    local in_container = vim.uv.fs_stat("/run/.containerenv") ~= nil or vim.uv.fs_stat("/.dockerenv") ~= nil

    if is_wsl and has_interop and in_container then
        --- Convert a Linux path to a Windows-openable one: `/mnt/<drive>/...`
        --- becomes `<DRIVE>:/...` and everything else is addressed through the
        --- WSL UNC share (`\\wsl.localhost\<distro>\...`).
        local function windows_path(path)
            local p = vim.fs.normalize(path)
            local drive, rest = p:match("^/mnt/(%a)/?(.*)$")
            if drive then
                return drive:upper() .. ":/" .. rest
            end
            local distro = vim.env.WSL_DISTRO_NAME or "Ubuntu"
            return "\\\\wsl.localhost\\" .. distro .. "\\" .. (p:sub(2):gsub("/", "\\"))
        end

        --- WSL's interop binfmt handler connects to the Unix socket named by
        --- `$WSL_INTEROP`. A long-lived tmux server keeps the value from the
        --- WSL session that started it; after a WSL restart that socket no
        --- longer exists, Distrobox forwards the stale value into the container,
        --- and Windows binaries fail with `UtilConnectUnix: connect failed` and
        --- exit 1. Keep the inherited socket when it is live, otherwise fall
        --- back to a live socket currently exposed under `/run/WSL`, preferring
        --- WSL's main `2_interop` socket.
        local function interop_socket()
            local function is_socket(path)
                local stat = vim.uv.fs_stat(path)
                return stat ~= nil and stat.type == "socket"
            end

            local current = vim.env.WSL_INTEROP
            if current and is_socket(current) then
                return current
            end

            local candidates = {}
            local scan = vim.uv.fs_scandir("/run/WSL")
            while scan do
                local name, kind = vim.uv.fs_scandir_next(scan)
                if not name then
                    break
                end
                if kind == "socket" or kind == "link" then
                    candidates[#candidates + 1] = "/run/WSL/" .. name
                end
            end
            table.sort(candidates, function(a, b)
                local function rank(path)
                    if path:match("/2_interop$") then
                        return 0
                    elseif path:match("/1_interop$") then
                        return 1
                    end
                    return 2
                end
                local rank_a, rank_b = rank(a), rank(b)
                if rank_a ~= rank_b then
                    return rank_a < rank_b
                end
                return a < b
            end)
            for _, path in ipairs(candidates) do
                if is_socket(path) then
                    return path
                end
            end
            return current
        end

        local stock_open = vim.ui.open
        ---@param path string
        ---@param opt? vim.SystemOpenOpts
        vim.ui.open = function(path, opt)
            -- Explicit overrides are passed through untouched.
            if opt and opt.cmd then
                return stock_open(path, opt)
            end

            -- rundll32's FileProtocolHandler handles URIs and Windows paths
            -- alike (it is what the host xdg-open's WSL branch uses for URIs),
            -- and exits 0 on success. explorer.exe would also work for paths
            -- but exits 1 on success, which stock error reporting cannot tell
            -- apart from a failure, so it is avoided.
            local is_uri = path:match("^%w+:")
            local arg = is_uri and path or windows_path(path)

            local job_opt = { detach = true }
            local interop = interop_socket()
            if interop then
                job_opt.env = { WSL_INTEROP = interop }
            end

            local ok, out = pcall(
                vim.system,
                { rundll32, "url.dll,FileProtocolHandler", arg },
                job_opt
            )
            if not ok then
                return nil, out ---@cast out string
            end
            return out, nil
        end
    end
end

--------------------------------------------------------------------------------
-- 7. LARAVEL NAVIGATION (gd)
--------------------------------------------------------------------------------

-- Query the LSP for the definition of the symbol under the cursor and return
-- the first location found WITHOUT jumping to it, so the caller can decide
-- whether it is worth opening. Returns nil when no definition was found.
-- @return { item: table, encoding: string, filename: string, lnum: integer }|nil
local function first_definition_location()
    local clients = vim.lsp.get_clients({ bufnr = 0 })
    local client = clients[1]
    local offset_encoding = client and client.offset_encoding or "utf-16"

    local params = vim.lsp.util.make_position_params(0, offset_encoding)
    local results = vim.lsp.buf_request_sync(0, "textDocument/definition", params, 1000)
    if not results or vim.tbl_isempty(results) then
        return nil
    end

    for client_id, response in pairs(results) do
        local result = response.result
        if result and not vim.tbl_isempty(result) then
            local resp_client = vim.lsp.get_client_by_id(client_id)
            if resp_client then
                local item = (type(result) == "table" and result[1]) and result[1] or result
                local uri = item.uri or item.targetUri
                local range = item.range or item.targetSelectionRange or item.targetRange
                if uri then
                    return {
                        item = item,
                        encoding = resp_client.offset_encoding or "utf-16",
                        filename = vim.uri_to_fname(uri),
                        lnum = range and range.start.line or 0,
                    }
                end
            end
        end
    end
    return nil
end

-- Resolve a fully qualified PHP class name to its file through the PSR-4 maps
-- of the project (composer.json) and of the installed packages
-- (vendor/composer/autoload_psr4.php). This is what lets `gd` follow the
-- `@see` hints ide-helper writes, without booting PHP or searching the tree.
-- @return string|nil absolute path
local function php_class_file(fqcn)
    local root = vim.fs.root(0, { "composer.json", ".git" })
    if not root then
        return nil
    end

    ---@type { prefix: string, dir: string }[]
    local psr4 = {}
    local function add(prefix, dir)
        psr4[#psr4 + 1] = { prefix = prefix, dir = dir }
    end

    local ok, composer = pcall(function()
        return vim.json.decode(table.concat(vim.fn.readfile(root .. "/composer.json"), "\n"))
    end)
    if ok and type(composer) == "table" then
        for _, section in ipairs({ "autoload", "autoload-dev" }) do
            local map = composer[section] and composer[section]["psr-4"]
            if type(map) == "table" then
                for prefix, dirs in pairs(map) do
                    if type(dirs) == "string" then
                        dirs = { dirs }
                    end
                    for _, dir in ipairs(dirs) do
                        add(prefix, root .. "/" .. dir)
                    end
                end
            end
        end
    end

    -- Composer's generated map covers vendor packages too; every entry reads
    -- `'Prefix\' => array($vendorDir . '/some/package/src')` (only the first
    -- directory is used: it is the only one Composer itself prefers).
    local vendor_ok, vendor_lines = pcall(vim.fn.readfile, root .. "/vendor/composer/autoload_psr4.php")
    if vendor_ok then
        for _, text in ipairs(vendor_lines) do
            local prefix, base, dir = text:match("^%s*'([%w_\\]+)'%s*=>%s*array%(%$(%a+)%s*%.%s*'([^']+)'")
            if prefix then
                add(prefix, (base == "baseDir" and root or root .. "/vendor") .. dir)
            end
        end
    end

    -- Longest namespace prefix wins: `Database\Factories\` beats `Database\`.
    table.sort(psr4, function(a, b)
        return #a.prefix > #b.prefix
    end)

    for _, entry in ipairs(psr4) do
        if vim.startswith(fqcn, entry.prefix) then
            local relative = fqcn:sub(#entry.prefix + 1):gsub("\\", "/")
            local path = entry.dir .. "/" .. relative .. ".php"
            if vim.uv.fs_stat(path) then
                return path
            end
        end
    end
    return nil
end

-- Namespace of a generated stub. `_ide_helper_models.php` groups its classes
-- in `namespace App\Models{...}` blocks, so the closest preceding declaration
-- gives the FQCN of the class a stub belongs to.
-- @return string|nil
local function php_namespace_at(lines, line)
    for i = line, 1, -1 do
        local namespace = lines[i]:match("^%s*namespace%s+([%w_\\]+)")
        if namespace then
            return namespace
        end
    end
    return nil
end

-- Locate the real file of a model class: prefer the project's PSR-4 map and
-- fall back to a path glob for models outside of it.
-- @return string|nil absolute path
local function model_file(class_name, fqcn)
    if fqcn then
        local path = php_class_file(fqcn)
        if path then
            return path
        end
    end

    local root = vim.fs.root(0, { "composer.json", ".git" }) or vim.fn.getcwd()
    local matches = vim.fn.glob(root .. "/app/**/" .. class_name .. ".php", false, true)
    if #matches == 0 then
        matches = vim.fn.glob(root .. "/**/" .. class_name .. ".php", false, true)
    end
    return matches[1]
end

-- Open the class declaration of a real PHP class and place the cursor on it.
-- This is where `gd` lands for a model stub that only declares the class.
local function open_class_definition(class_name, fqcn)
    local path = model_file(class_name, fqcn)
    if not path then
        vim.notify("Class file " .. class_name .. ".php not found", vim.log.levels.WARN)
        return false
    end

    vim.cmd("edit " .. vim.fn.fnameescape(path))

    local line = vim.fn.search("\\<class\\s\\+" .. vim.pesc(class_name) .. "\\>", "wn")
    if line > 0 then
        vim.api.nvim_win_set_cursor(0, { line, 0 })
        vim.cmd("normal! zz")
    end
    return true
end

-- Read the `@see \Fully\Qualified\Class::method()` target from the docblock
-- directly above a generated stub. ide-helper adds that hint to the stubs it
-- generates for runtime macros (`Http::macro(...)`) and for methods it proxies,
-- pointing at the provider that registered them.
-- @return string|nil fqcn, string|nil method
local function stub_see_target(lines, stub_line)
    -- Stub locations point either at the method name (LocationLink) or at the
    -- start of the declaration (Location): normalise to the `function` line.
    local anchor = stub_line
    for i = stub_line, math.min(#lines, stub_line + 40) do
        if lines[i]:find("function%s+") then
            anchor = i
            break
        end
    end

    for i = anchor - 1, math.max(1, anchor - 60), -1 do
        if not lines[i]:find("^%s*%*") then
            return nil -- start of the docblock (or no docblock at all)
        end
        local class, method = lines[i]:match("@see%s+\\?([%w_\\]+)::(%w+)%(")
        if class then
            return class, method
        end
    end
    return nil
end

-- Follow the `@see` hint of a generated stub to the code that really defines
-- the symbol: the `macro('word', ...)` registration when the stub stands for a
-- runtime macro, otherwise the referenced method. Returns true when the cursor
-- was moved to a real file.
local function open_stub_reference(word, lines, stub_line)
    local class, method = stub_see_target(lines, stub_line)
    if not class or not method then
        return false
    end

    local path = php_class_file(class)
    if not path then
        return false
    end

    local ok, target_lines = pcall(vim.fn.readfile, path)
    if not ok or #target_lines == 0 then
        return false
    end

    local macro_pattern = word ~= "" and ("macro%s*%(%s*['\"]" .. vim.pesc(word) .. "['\"]") or nil
    local method_pattern = "function%s+" .. vim.pesc(method) .. "%s*%("
    local target = nil
    for i, text in ipairs(target_lines) do
        if macro_pattern and text:find(macro_pattern) then
            target = i
            break
        end
        if not target and text:find(method_pattern) then
            target = i
        end
    end
    if not target then
        return false
    end

    vim.cmd("edit " .. vim.fn.fnameescape(path))
    vim.api.nvim_win_set_cursor(0, { target, 0 })
    vim.cmd("normal! zz")
    return true
end

-- Name of the stub's class when the definition points at the class declaration
-- itself (`class Customer extends \Eloquent {}`) rather than at a property or
-- method documented in the preceding docblock.
-- @return string|nil
local function stub_class_name(lines, stub_line, word)
    for i = stub_line, math.min(#lines, stub_line + 40) do
        local name = lines[i]:match("^%s*class%s+([%w_]+)")
        if name then
            return name == word and name or nil
        end
    end
    return nil
end

-- Nearest `class <Name>` after `stub_line`: model stubs are a `@property`
-- docblock immediately followed by the class declaration they document.
local function class_after(lines, stub_line)
    for i = stub_line, #lines do
        local name = lines[i]:match("class%s+ide_helper_([%w_]+)") or lines[i]:match("class%s+([%w_]+)")
        if name then
            return name
        end
    end
    return nil
end

-- Convert a snake_case attribute name to the StudlyCase suffix of its accessor:
-- `is_elearning` -> `IsElearning`.
local function studly(word)
    return (
        word:gsub("_(%l)", function(c)
            return c:upper()
        end):gsub("^%l", function(c)
            return c:upper()
        end)
    )
end

-- True when `path` declares a method named `needle` (a mere mention in a
-- docblock or a call does not count).
local function file_matches(path, needle)
    local ok, lines = pcall(vim.fn.readfile, path)
    if not ok then
        return false
    end
    local pattern = "function%s+" .. vim.pesc(needle) .. "%s*%("
    for _, text in ipairs(lines) do
        if text:find(pattern) then
            return true
        end
    end
    return false
end

-- Open `path` on the declaration of the method named `needle`.
local function open_at_match(path, needle)
    vim.cmd("edit " .. vim.fn.fnameescape(path))
    local line = vim.fn.search("function\\s\\+" .. needle, "wn")
    if line > 0 then
        vim.api.nvim_win_set_cursor(0, { line, 0 })
        vim.cmd("normal! zz")
        return true
    end
    return false
end

-- Open the real model and place the cursor on the accessor implementing
-- `word`. This is the old `<leader>cj` behaviour. The ide-helper file is read
-- from disk with `readfile`, so it is never loaded into a buffer.
local function open_model_accessor(word, lines, stub_line)
    local class_name = class_after(lines, stub_line)
    if not class_name then
        vim.notify("Could not determine Model class from ide-helper", vim.log.levels.WARN)
        return false
    end

    -- Anchored at the project root so the lookup does not depend on the
    -- directory Neovim was started from.
    local path = model_file(class_name)
    if not path then
        vim.notify("Model file " .. class_name .. ".php not found", vim.log.levels.WARN)
        return false
    end

    vim.cmd("edit " .. vim.fn.fnameescape(path))

    local pascal = studly(word)
    local camel = pascal:sub(1, 1):lower() .. pascal:sub(2)
    local pattern = "\\(get" .. pascal .. "Attribute\\|function\\s\\+" .. camel .. "\\)"
    local line = vim.fn.search(pattern, "wn")

    if line > 0 then
        vim.api.nvim_win_set_cursor(0, { line, 0 })
        vim.cmd("normal! zz")
        return true
    end

    -- The symbol is a plain column/relation, not an accessor: land on the
    -- model's class declaration instead of the generated stub.
    line = vim.fn.search("\\<class\\s\\+" .. vim.pesc(class_name) .. "\\>", "wn")
    if line > 0 then
        vim.api.nvim_win_set_cursor(0, { line, 0 })
        vim.cmd("normal! zz")
    end
    return true
end

-- Intelephense resolves magic Eloquent attributes through the ide-helper stubs
-- only for typed receivers. For a chained call such as
-- `Product::find($id)?->is_elearning` it returns no definition at all, so look
-- up the `getIsElearningAttribute()` accessor directly. Returns true when the
-- cursor was moved.
local function open_magic_accessor(word)
    if word == "" or word:find("^%u") or word:find("\\") then
        return false
    end

    local needle = "get" .. studly(word) .. "Attribute"

    -- Prefer the class named on the current line (`Product::find(...)?->word`).
    local cursor = vim.api.nvim_win_get_cursor(0)
    local prefix = vim.api.nvim_get_current_line():sub(1, cursor[2])
    local receiver = prefix:match(".*([%u][%w_]*)%s*::")
    local preferred = receiver and model_file(receiver) or nil
    if preferred and file_matches(preferred, needle) then
        return open_at_match(preferred, needle)
    end

    local root = vim.fs.root(0, { "composer.json", ".git" }) or vim.fn.getcwd()
    local candidates = {}
    for _, path in ipairs(vim.fn.glob(root .. "/app/**/*.php", false, true)) do
        if file_matches(path, needle) then
            candidates[#candidates + 1] = path
        end
    end
    if #candidates ~= 1 then
        return false
    end
    return open_at_match(candidates[1], needle)
end

-- Name of the `$variable` whose method is being called at the cursor:
-- `$customer->representative()` returns "$customer". Chained receivers
-- (`$customer->companies()->where()`) have no single variable, so return nil.
-- @return string|nil
local function receiver_variable()
    local line = vim.api.nvim_get_current_line()
    local cursor = vim.api.nvim_win_get_cursor(0)[2]
    local init = 1
    while true do
        local start, finish = line:find("[%$]?[%w_]+", init)
        if not start then
            return nil
        end
        if cursor >= start - 1 and cursor <= finish then
            return line:sub(1, start - 1):match("([%$][%w_]+)%s*%->%s*$")
        end
        init = finish + 1
    end
end

-- Class of a `$variable`, read from the current buffer without booting PHP.
-- Intelephense loses the type of variables assigned from magic Eloquent
-- statics (`$customer = Customer::where(...)->first()`), so relation calls on
-- them resolve to nothing. Recover the class from an explicit `@var`, a typed
-- parameter/property, or the nearest earlier `$var = new Class` /
-- `$var = Class::` assignment.
-- @return string|nil
local function receiver_class(variable)
    if not variable or not variable:find("^%$") then
        return nil
    end

    local var = vim.pesc(variable:sub(2))
    local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    local cursor = vim.api.nvim_win_get_cursor(0)[1]

    for i = cursor, 1, -1 do
        local class = lines[i]:match("%$" .. var .. "%s*=%s*new%s+([%u][%w_\\]*)")
            or lines[i]:match("%$" .. var .. "%s*=%s*([%u][%w_\\]*)%s*::")
        if class then
            return class
        end
    end

    for _, text in ipairs(lines) do
        local class = text:match("@var%s+([%u][%w_\\]*)%s+%$" .. var .. "%f[%W]")
            or text:match("([%u][%w_\\]*)%s+%$" .. var .. "%f[%W]")
        if class then
            return class
        end
    end

    for _, text in ipairs(lines) do
        local class = text:match("%$" .. var .. "%s*=%s*new%s+([%u][%w_\\]*)")
            or text:match("%$" .. var .. "%s*=%s*([%u][%w_\\]*)%s*::")
        if class then
            return class
        end
    end
    return nil
end

-- Intelephense cannot follow a method call when it loses the type of the
-- receiver (`$customer` above). Open the declaration on the receiver's class;
-- when no class can be inferred, accept the only declaration in `app/`.
-- Returns true when the cursor was moved.
local function open_receiver_method(word)
    if word == "" or word:find("^%u") or word:find("\\") then
        return false
    end

    local class = receiver_class(receiver_variable())
    local path = class and model_file(class)
    if path and file_matches(path, word) then
        return open_at_match(path, word)
    end

    local root = vim.fs.root(0, { "composer.json", ".git" }) or vim.fn.getcwd()
    local candidates = {}
    for _, candidate in ipairs(vim.fn.glob(root .. "/app/**/*.php", false, true)) do
        if file_matches(candidate, word) then
            candidates[#candidates + 1] = candidate
        end
    end
    if #candidates ~= 1 then
        return false
    end
    return open_at_match(candidates[1], word)
end

-- Given a definition the LSP resolved inside a generated `_ide_helper` file,
-- open the code that really defines the symbol. Macro/facade stubs are resolved
-- through ide-helper's own `@see` hint; model stubs (`_ide_helper_models.php`)
-- resolve to the real model class declaration or accessor. Returns true when
-- the cursor was moved.
local function open_stub_definition(word, ide_helper_file, ide_helper_line)
    local lines = vim.fn.readfile(ide_helper_file)
    if not lines or #lines == 0 then
        vim.notify("Could not read ide-helper file", vim.log.levels.WARN)
        return false
    end

    -- `ide_helper_line` is 0-based (from the LSP range).
    local stub_line = ide_helper_line + 1

    if open_stub_reference(word, lines, stub_line) then
        return true
    end

    if not ide_helper_file:find("_ide_helper_models%.php$") then
        return false
    end

    -- A class reference (`new Customer`) resolves to the stub that declares the
    -- class: open the real model instead of the docblock-only stub.
    local class_name = stub_class_name(lines, stub_line, word)
    if class_name then
        local namespace = php_namespace_at(lines, stub_line)
        local fqcn = namespace and (namespace .. "\\" .. class_name) or nil
        return open_class_definition(class_name, fqcn)
    end

    return open_model_accessor(word, lines, stub_line)
end

--- The old `<leader>cj` Laravel accessor jump, folded into `gd`.
---
--- Outside PHP this is LazyVim's stock definition jump. In a PHP buffer it first
--- performs the same LSP definition lookup, and only when that yields nothing (or
--- only a generated `_ide_helper` stub) does it resolve the real implementation:
--- the `@see` hint ide-helper writes for runtime macros, or the model class /
--- accessor, as the removed `<leader>cj` shortcut used to do. The ide-helper file
--- is only read from disk when it needs to be parsed, never loaded as a buffer.
function M.goto_definition()
    if vim.bo.filetype ~= "php" then
        return vim.lsp.buf.definition()
    end

    -- Capture the symbol before resolving: the definition points elsewhere.
    local word = vim.fn.expand("<cword>"):gsub("^%$", "")

    local def = first_definition_location()
    if not def then
        -- Fall back to the model accessor for magic attributes the LSP cannot
        -- resolve through a chained receiver, then to the method's receiver
        -- class when an Eloquent static erased the variable's type.
        if open_magic_accessor(word) then
            return
        end
        if open_receiver_method(word) then
            return
        end
        if word ~= "" then
            vim.notify("LSP definition not found for: " .. word, vim.log.levels.WARN)
        end
        return
    end

    if not def.filename:match("_ide_helper") then
        -- A real definition: jump to it exactly like the stock `gd`.
        vim.lsp.util.show_document(def.item, def.encoding)
        return
    end

    -- The LSP only resolved a generated stub: prefer the real implementation.
    -- Model stubs are never opened, since they only repeat properties and
    -- methods documented in the real model; other stubs remain a last resort.
    if not open_stub_definition(word, def.filename, def.lnum) then
        if def.filename:find("_ide_helper_models%.php$") then
            vim.notify(
                "Definition only available in generated model stubs: " .. (word ~= "" and word or "symbol"),
                vim.log.levels.WARN
            )
            return
        end
        vim.lsp.util.show_document(def.item, def.encoding)
    end
end

return M
