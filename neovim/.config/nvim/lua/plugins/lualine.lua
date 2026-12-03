return {
    {
        "nvim-lualine/lualine.nvim",
        opts = function(_, opts)
            -- Match the real-icons showcase statusline: drop the usual
            -- section/component separators so the bar stays flat, then draw
            -- each cluster as a rounded block/pill.
            opts.options = opts.options or {}
            opts.options.section_separators = { left = "", right = "" }
            opts.options.component_separators = { left = "", right = "" }

            -- Shared palette helpers. `block_bg` is the darker lualine `b`
            -- section colour used for the branch/git and navigation blocks.
            local function status_bg()
                return Snacks.util.color({ "StatusLine", "Normal" }, "bg") or "#1e1e2e"
            end

            local function block_bg()
                local hl = vim.api.nvim_get_hl(0, { name = "lualine_b_normal", link = false })
                return hl.bg and ("#%06x"):format(hl.bg) or "#2f334d"
            end

            local function normal_fg()
                return Snacks.util.color("Normal") or "#c8d3f5"
            end

            local function flat_color()
                return { fg = normal_fg(), bg = status_bg() }
            end

            local function block_cap_color()
                return { fg = block_bg(), bg = status_bg() }
            end

            -- Branch text borrows the active mode's background colour while it
            -- sits on the darker block background.
            local function mode_block_color()
                local suffix = require("lualine.highlight").get_mode_suffix()
                local hl = vim.api.nvim_get_hl(0, { name = "lualine_a" .. suffix, link = false })
                local fg = hl.bg and ("#%06x"):format(hl.bg)
                return { fg = fg or normal_fg(), bg = block_bg() }
            end

            -- Rounded cap component. `side` is "left" or "right".
            local function block_cap(side)
                return {
                    function()
                        return side == "left" and "" or ""
                    end,
                    color = block_cap_color,
                    padding = { left = 0, right = 0 },
                    separator = "",
                }
            end

            -- Branch caps only exist when lualine's own branch component has a
            -- branch, so the caps and the branch text always agree.
            local function branch_cap(side)
                return {
                    function()
                        local ok, branch = pcall(
                            require("lualine.components.branch.git_branch").get_branch,
                            vim.api.nvim_get_current_buf()
                        )
                        if not ok or branch == nil or branch == "" then
                            return ""
                        end
                        return side == "left" and "" or ""
                    end,
                    color = block_cap_color,
                    padding = { left = 0, right = 0 },
                    separator = "",
                }
            end

            -- Time pill at the far right. Built by hand so the body and both
            -- caps repaint with the active mode, while the navigation beside it
            -- stays on the darker block background.
            local function time_pill()
                local suffix = require("lualine.highlight").get_mode_suffix()
                local hl = vim.api.nvim_get_hl(0, { name = "lualine_a" .. suffix, link = false })
                local dark = status_bg()
                local bg = hl.bg and ("#%06x"):format(hl.bg)
                local fg = hl.fg and ("#%06x"):format(hl.fg)
                if not bg then
                    bg = Snacks.util.color({ "Function", "DiagnosticInfo", "Title" }) or "#7aa2f7"
                    fg = dark
                end
                vim.api.nvim_set_hl(0, "LualineTimeBody", { fg = fg or dark, bg = bg, bold = hl.bold })
                -- Left cap melds into the dark navigation block instead of the
                -- flat bar, so the two backgrounds meet without a neutral gap.
                vim.api.nvim_set_hl(0, "LualineTimeLeftCap", { fg = bg, bg = block_bg() })
                vim.api.nvim_set_hl(0, "LualineTimeCap", { fg = bg, bg = dark })
                return "%#LualineTimeLeftCap#%#LualineTimeBody#  " .. os.date("%R") .. " %#LualineTimeCap#"
            end

            -- 1. Define the Git project-wide status function scoped to the current buffer
            local function git_project_status()
                -- Get the full path of the current buffer
                local buf_name = vim.api.nvim_buf_get_name(0)
                if buf_name == "" then
                    return ""
                end

                -- Extract the directory path of the current file
                local buf_dir = vim.fs.dirname(buf_name)
                if not buf_dir then
                    return ""
                end

                -- Check if the buffer's directory is inside a git repo using git -C
                local is_git = os.execute(
                    string.format(
                        "git -C %s rev-parse --is-inside-work-tree >/dev/null 2>&1",
                        vim.fn.shellescape(buf_dir)
                    )
                )
                if is_git ~= 0 then
                    return ""
                end

                -- Run git status from the buffer's directory and count lines
                local cmd =
                    string.format("git -C %s status --porcelain 2>/dev/null | wc -l", vim.fn.shellescape(buf_dir))
                local handle = io.popen(cmd)
                if not handle then
                    return ""
                end

                local result = handle:read("*a")
                handle:close()

                local count = tonumber(result:match("%d+"))
                if count and count > 0 then
                    -- This icon 󰊢 represents a Git branch/repo
                    return "󰊢 " .. count
                end
                return ""
            end

            -- 2. Add the Git counter to the left side (next to branch name)
            table.insert(opts.sections.lualine_b, {
                git_project_status,
                color = function()
                    -- Orange counter on the darker branch block.
                    return { fg = "#ff9e64", bg = block_bg(), gui = "bold" }
                end,
                padding = { left = 1, right = 1 },
            })

            -- 3. Keep your existing encoding component on the right
            table.insert(opts.sections.lualine_x, "encoding")

            -- 4. Replace LazyVim's default `{ "filetype", icon_only = true }`
            --    statusline component (a mini.icons glyph) with the real-icons
            --    component. real-icons' own lualine integration is disabled in
            --    lua/plugins/icons.lua (it clobbers this section on every
            --    ColorScheme event), so we insert the icon ourselves. The
            --    `real_icons_lualine` marker key is kept as a guard: it makes
            --    real-icons.integrations.lualine.has_real_icon detect this
            --    component and skip auto-insertion, so exactly one icon is
            --    shown: a real terminal image on Ghostty/Kitty, or real-icons'
            --    glyph fallback elsewhere.
            local lualine_c = opts.sections.lualine_c
            for i, component in ipairs(lualine_c) do
                if type(component) == "table" and component[1] == "filetype" and component.icon_only then
                    table.remove(lualine_c, i)
                    table.insert(lualine_c, i, {
                        function()
                            local ok, integration = pcall(require, "real-icons.integrations.lualine")
                            if ok then
                                return integration.component()
                            end
                            return ""
                        end,
                        real_icons_lualine = true,
                        -- The icon emits its own MiniIcons* highlight, but
                        -- lualine still needs a background for the separator
                        -- transition on its left. Without this, the rounded
                        -- cap after the mode pill inherits MiniIconsAzure and
                        -- loses its dark background.
                        color = flat_color,
                        -- The real component already supplies its leading space.
                        padding = { left = 1, right = 0 },
                        separator = "",
                    })
                    break
                end
            end

            -- 5. Use the showcase's compact mode indicator: a single letter
            --    (N/I/V/R/C/T) inside a rounded pill instead of the full mode
            --    word in a square block. `separator` draws the pill caps; the
            --    colours still come from lualine's active theme, so Normal is
            --    blue, Insert green, Visual magenta, etc.
            opts.sections.lualine_a = {
                {
                    "mode",
                    fmt = function(str)
                        return str:sub(1, 1)
                    end,
                    separator = { left = "", right = "" },
                    padding = { left = 1, right = 1 },
                },
            }

            -- 6. Restore the darker branch/git block. The mode pill's right
            --    cap transitions directly into it (mode colour -> block), and
            --    the block's right cap transitions back to the flat bar, so
            --    there is no neutral gap between the two backgrounds.
            local lualine_b = opts.sections.lualine_b or {}
            local new_b = {}
            for _, component in ipairs(lualine_b) do
                if component == "branch" then
                    component = { "branch", color = mode_block_color }
                elseif type(component) == "table" and component[1] == "branch" then
                    component.color = mode_block_color
                end
                new_b[#new_b + 1] = component
            end
            new_b[#new_b + 1] = branch_cap("right")
            opts.sections.lualine_b = new_b

            -- Put the real file icon + filename at the front of `c`.
            for i, component in ipairs(lualine_c) do
                if type(component) == "table" and component.real_icons_lualine then
                    local icon = table.remove(lualine_c, i)
                    local filename = table.remove(lualine_c, i)
                    if filename then
                        table.insert(lualine_c, 1, filename)
                    end
                    table.insert(lualine_c, 1, icon)
                    break
                end
            end

            -- 7. Rebuild the right side as:
            --    [ navigation block (dark, rounded) ] [ time pill (mode colour) ]
            --    The navigation stays outside the pill on the darker block.
            local location
            for _, section in ipairs({ "lualine_x", "lualine_y", "lualine_z" }) do
                for i, component in ipairs(opts.sections[section] or {}) do
                    if type(component) == "table" and component[1] == "location" then
                        location = table.remove(opts.sections[section], i)
                        break
                    end
                end
                if location then
                    break
                end
            end

            location = location or { "location" }
            if type(location) == "string" then
                location = { location }
            end
            location.color = mode_block_color
            location.padding = { left = 1, right = 1 }

            local new_y = { block_cap("left") }
            for _, component in ipairs(opts.sections.lualine_y or {}) do
                if type(component) == "string" then
                    component = { component, color = mode_block_color }
                elseif type(component) == "table" then
                    component.color = mode_block_color
                end
                new_y[#new_y + 1] = component
            end
            new_y[#new_y + 1] = location
            opts.sections.lualine_y = new_y

            opts.sections.lualine_z = {
                { time_pill, padding = { left = 0, right = 0 }, separator = "" },
            }
        end,
    },
}
