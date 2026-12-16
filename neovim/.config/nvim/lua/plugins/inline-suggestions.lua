return {
    -- 1. Install the Copilot language server. It is driven by lua/config/copilot_source.lua,
    --    which explains why no Copilot plugin is used.
    {
        "mason-org/mason.nvim",
        opts = function(_, opts)
            opts.ensure_installed = opts.ensure_installed or {}
            vim.list_extend(opts.ensure_installed, { "copilot-language-server" })
        end,
    },

    -- Keep mason-lspconfig from attaching the server to every buffer as a regular LSP
    {
        "neovim/nvim-lspconfig",
        opts = {
            servers = {
                copilot = { enabled = false },
            },
        },
    },

    -- 2. Instruct blink.cmp to handle manual trigger and render ghost text
    {
        "saghen/blink.cmp",
        init = function()
            vim.api.nvim_create_user_command("CopilotSignIn", function()
                require("config.copilot_source").sign_in()
            end, { desc = "Sign in to GitHub Copilot" })
        end,
        opts = function(_, opts)
            -- Ensure native ghost text preview is turned on globally
            opts.completion = opts.completion or {}
            opts.completion.ghost_text = opts.completion.ghost_text or {}
            opts.completion.ghost_text.enabled = true

            -- Dynamic Custom Menu Rendering Interception
            opts.completion.menu = opts.completion.menu or {}
            opts.completion.menu.draw = opts.completion.menu.draw or {}
            opts.completion.menu.draw.components = opts.completion.menu.draw.components or {}
            opts.completion.menu.draw.components.kind_icon = {
                text = function(ctx)
                    -- Check if the item originated from our Copilot source
                    if ctx.source_name == "copilot" or (ctx.item and ctx.item.source_name == "copilot") then
                        return "" .. (ctx.icon_gap or " ")
                    end
                    -- Fallback to the default LSP icons for other providers
                    return ctx.kind_icon .. (ctx.icon_gap or " ")
                end,
                highlight = function(ctx)
                    -- Give the custom robot icon a distinct color
                    if ctx.source_name == "copilot" or (ctx.item and ctx.item.source_name == "copilot") then
                        return "BlinkCmpKindEvent"
                    end
                    return ctx.kind_hl
                end,
            }

            -- Configure the Copilot provider parameters. It is left out of `sources.default`
            -- on purpose: every request spends free credit, so it only runs on demand.
            opts.sources = opts.sources or {}
            opts.sources.providers = opts.sources.providers or {}
            opts.sources.providers.copilot = {
                name = "copilot",
                module = "config.copilot_source",
                score_offset = 100, -- Forces tokens directly to the top item slot
                async = true,
            }

            -- Bind Alt+A (or Option+A) to manually request up to 3 suggestions
            vim.keymap.set("i", "<M-a>", function()
                require("blink.cmp").show({ providers = { "copilot" } })
            end, { desc = "Trigger Copilot Suggestions" })

            -- Orchestrate keymaps so Tab accepts whichever ghost text preview is active
            opts.keymap = opts.keymap or {}
            opts.keymap["<Tab>"] = {
                "accept",
                "select_next",
                "snippet_forward",
                "fallback",
            }
        end,
    },
}
