-- The bundled `after/queries/vim/matchup.scm` still targets the pre-rewrite
-- tree-sitter-vim grammar (`return_statement`, `elseif_statement`, ...), so it
-- fails to compile against the current parser whenever a Vim script buffer is
-- matched. Override it with the equivalent query for the rewritten grammar,
-- where return/break/continue are `(command name: (command_name))` nodes and
-- else/elseif live in `*_clause` nodes.
local vim_matchup_query = [[
(function_definition
  "function" @open.function
  "endfunction" @close.function) @scope.function

((command
  name: (command_name) @mid.function.1)
  (#any-of? @mid.function.1 "retu" "retur" "return"))

(if_statement
  "if" @open.if
  "endif" @close.if) @scope.if

(elseif_clause
  "elseif" @mid.if.1)

(else_clause
  "else" @mid.if.2)

(for_loop
  "for" @open.loop
  "endfor" @close.loop) @scope.loop

(while_loop
  "while" @open.loop
  "endwhile" @close.loop) @scope.loop

((command
  name: (command_name) @mid.loop.1)
  (#any-of? @mid.loop.1 "con" "cont" "conti" "contin" "continu" "continue"))

((command
  name: (command_name) @mid.loop.2)
  (#any-of? @mid.loop.2 "brea" "break"))
]]

-- Uses treesitter to provide % matching for html tags, etc.
return {
    {
        "andymass/vim-matchup",
        event = "BufReadPost",
        init = function()
            -- Takes precedence over runtime query files, including the stale
            -- Vim query bundled with vim-matchup.
            vim.treesitter.query.set("vim", "matchup", vim_matchup_query)
            -- Disable off-screen match display. By default matchup replaces the
            -- window statusline (lualine) with the off-screen match, which
            -- briefly overrides the bottom bar and draws over the last row.
            vim.g.matchup_matchparen_offscreen = {}
            -- Defers highlighting updates until cursor stops, preventing insert-mode event collisions
            vim.g.matchup_matchparen_deferred = 1
            vim.g.matchup_matchparen_deferred_show_delay = 50
            -- Prevents synchronous match updates from blocking typed characters in insert mode
            vim.g.matchup_matchparen_insert_timeout = 60
        end,
        keys = {
            {
                "<leader>uM",
                function()
                    local is_enabled = (vim.g.matchup_enabled == nil or vim.g.matchup_enabled == 1)

                    if is_enabled then
                        -- 1. Disable flags globally and for buffer
                        vim.g.matchup_enabled = 0
                        vim.g.matchup_matchparen_enabled = 0
                        vim.b.matchup_enabled = 0
                        vim.b.matchup_matchparen_enabled = 0

                        -- 2. Stop highlighting engine
                        vim.fn["matchup#matchparen#disable"]()

                        -- 3. Restore LazyVim's default matchit behavior
                        vim.keymap.set("n", "%", "<Plug>(MatchitNormalForward)", { remap = true, silent = true })
                        vim.keymap.set("x", "%", "<Plug>(MatchitVisualForward)", { remap = true, silent = true })
                        vim.keymap.set("o", "%", "<Plug>(MatchitOperationForward)", { remap = true, silent = true })

                        vim.notify("vim-matchup disabled", vim.log.levels.INFO)
                    else
                        -- 1. Re-enable flags
                        vim.g.matchup_enabled = 1
                        vim.g.matchup_matchparen_enabled = 1
                        vim.b.matchup_enabled = 1
                        vim.b.matchup_matchparen_enabled = 1

                        -- 2. Start highlighting engine
                        vim.fn["matchup#matchparen#enable"]()

                        -- 3. Rebind % back to vim-matchup
                        vim.keymap.set("n", "%", "<Plug>(matchup-%)", { remap = true, silent = true })
                        vim.keymap.set("x", "%", "<Plug>(matchup-%)", { remap = true, silent = true })
                        vim.keymap.set("o", "%", "<Plug>(matchup-%)", { remap = true, silent = true })

                        vim.notify("vim-matchup enabled", vim.log.levels.INFO)
                    end
                end,
                desc = "Toggle vim-matchup",
            },
        },
    },
    {
        "nvim-treesitter/nvim-treesitter",
        opts = {
            matchup = {
                enable = true, -- Enables Treesitter integration for vim-matchup
            },
        },
    },
}
