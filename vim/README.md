# Vim Setup Guide

Portable standalone Vim configuration mirroring the local Neovim / LazyVim environment. It is designed to be exported to remote servers, minimal container environments, or machines where Neovim cannot be installed, while providing an editing experience that closely resembles the [Neovim module](../neovim) LazyVim setup.

---

## 📑 Index

- [Dotfiles Module Dependencies & Related Modules](#-dotfiles-module-dependencies--related-modules)
- [Structure](#-structure)
- [Usage with GNU Stow](#-usage-with-gnu-stow)
  - [Remote Deployment](#-remote-deployment)
- [Required Packages](#-required-packages)
- [Features & Included Utilities](#-features--included-utilities)

---

## 🧩 Dotfiles Module Dependencies & Related Modules

| Module | Relationship | Description |
| :--- | :--- | :--- |
| [`neovim`](../neovim) | Related Module | The `.vimrc` intentionally mirrors the LazyVim environment of the `neovim` module (keybinds, TokyoNight Moon palette, statusline ...). |

---

## 📂 Structure

- `.vimrc`: Portable standalone Vim configuration written in pure Vimscript, located in the module root.

---

## 🚀 Usage with GNU Stow

Symlink the configuration to your home directory:

```bash
cd ~/.dotfiles
stow vim
```

This creates the symbolic link `~/.vimrc` → `~/.dotfiles/vim/.vimrc`.

### 🌐 Remote Deployment

To quickly copy the `.vimrc` configuration to any remote machine via SSH:

```bash
scp ~/.dotfiles/vim/.vimrc user@remote-server:~/.vimrc
```

---

## 📦 Required Packages

```bash
sudo apt install vim
```

Vim 9 is recommended (the Which-Key popup tree lists derived mappings with `maplist()`); Vim 8.2 still enables popup menus and the core editing settings remain portable. The `.vimrc` is written in pure Vimscript with **zero plugin dependencies**.

Optional integrations use the following tools when they are available: Git, `rg`, `file`, `date`, `sudo`, `fd`/`fdfind`, and the Wayland clipboard utilities `wl-clipboard` (`wl-copy` / `wl-paste`).

---

## ✨ Features & Included Utilities

- **Editor foundation**: 4-space indentation, UTF-8 and clipboard defaults, hidden buffers, persistent swap/undo/viminfo data in runtime storage, relative line numbers, cursorline, mouse support, wrapping, whitespace visualization, smart search, history, and histogram-based diffs.
- **TokyoNight Moon UI**: TrueColor theme with syntax, search, popup, quickfix, diff, Git-sign, statusline, and bufferline highlights. The configuration falls back to terminal colors when TrueColor is unavailable.
- **Dynamic statusline**: Uses the Neovim/lualine showcase format: a compact single-letter mode pill (`N`) with rounded caps whose right edge melds directly into the darker rounded branch block, matching Neovim. The branch text uses the current mode's background colour, the changed-file count stays orange, and the block closes back into the flat bar with a `` cap. After the file name/state flags and encoding/format/file type, the far-right cursor-position pill follows the active mode's colours too. Normal/Insert/Visual/Replace/Command therefore recolour the mode and position pills together while the branch block keeps the darker background. It keeps the cached changed-file count and adapts its content to the available window width; set `g:statusline_powerline = 0` to fall back to plain ASCII markers when the terminal font lacks Powerline glyphs.
- **Top bufferline**: Displays listed buffers with active-buffer highlighting, modified indicators, optional pin markers, custom buffer ordering, and navigation/reordering commands.
- **Whitespace tools**: Highlights trailing whitespace and toggles that highlighting with `<leader>uR`; trims trailing whitespace from the current file or a Visual selection with `<leader>ct`.
- **Color conversion**: `<leader>co` and `:ToggleHexHsl` convert the color under the cursor between `#RRGGBB` and `hsl(H, S%, L%)`.
- **Date conversion**: `<leader>cx` converts a Visual selection between Unix timestamps and `YYYY-MM-DD HH:MM:SS` dates, using the system `date` command or a Python 3 fallback.
- **Project path utility**: `<leader>fP` detects a project root from `.git`, `package.json`, or `Makefile`, then copies the buffer’s relative path to the system and unnamed registers.
- **Formatting and editing**: `<leader>cf` indents a file or Visual selection; `<Tab>` and `<S-Tab>` preserve Visual mode while indenting; `gcc` and `gc` toggle comments; `gsa` surrounds a Visual selection; and `<leader>mi` starts the pure-Vim multi-cursor submode.
- **Save and file management**: `<C-s>` saves named and unnamed buffers, prompts for a filename when needed, and falls back to `sudo tee` for protected files. `<leader>fn` creates a new buffer, while `<leader>bp` pins the current buffer and `<leader>bP` closes unpinned buffers.
- **Marks and signs**: `m` interactively sets letter marks and displays them in the sign column; `<leader>md` removes marks from the current line; `<leader>mD` removes all local, global, and numbered marks.
- **Search and quickfix**: `<leader>fg` or `<leader>\` searches the project with `rg --vimgrep` or native `vimgrep`; `<leader>ff` searches normally using fuzzyfind with fzf if it's found in the system, otherwise it falls back to using find. Quickfix entries can be deleted with `dd` or Visual `d`, and `[q`/`]q` navigate the list.
- **Buffer and window navigation**: `H`/`L`, `[b`/`]b`, `<leader>b[`/`<leader>b]`, `<leader>bb`, and `<leader>bd` manage buffers; `<C-h>`, `<C-j>`, `<C-k>`, and `<C-l>` move between windows; `<leader>wd` closes the current window.
- **Line movement**: `<A-j>`/`<A-k>` and `<M-j>`/`<M-k>` move lines in Normal, Visual, and Insert modes with boundary checks. Terminal, Kitty, Windows Terminal, and tmux keycode compatibility mappings are included.
- **Git and diff helpers**: `<leader>bc` compares two open buffers; `<leader>gd` opens a Git index diff; `<leader>gb` opens a 35-column blame sidebar; `<leader>gH` shows file history; `[h`/`]h` navigate Git hunks; `<leader>ghp` previews a hunk; and `<leader>ghr` resets the current hunk.
- **Git signs and file helpers**: Modified lines receive add/change/delete signs, symlinks are followed on read, file MIME type is cached for the statusline, and system commands run through a stderr-suppressing wrapper.
- **Netrw explorer**: `<leader>e` toggles a banner-free tree at the current file’s directory and `<leader>fe` opens Netrw directly. Inside Netrw, `a`, `r`, and `d` create, rename, and delete entries.
- **Which-Key popup**: `<Space>`, `g`, `[`, or `]` followed by a pause shows a floating menu (Vim popup API, styled after Neovim's which-key, TokyoNight Moon colors) listing every mapping under that pressed prefix, including submenus for grouped prefixes. Continue typing to drill into groups, `<Backspace>` to go back one level, `<Esc>`/`<C-c>` to abort, and any unlisted key to close the menu and replay the keystrokes so built-in sequences (`gg`, `gv`, `ga`, ...) keep working. The menu only opens when the next keystroke is delayed past `g:which_key_delay` ms (default 250), so fast sequences like `gcc` or `gsa` resolve through the real mappings without a flash; the feature can be turned off with `let g:which_key_enabled = 0`. The menu tree is derived at runtime from `maplist()`, so popups always mirror the real mappings and anything added at runtime shows up too. Menu shortcuts are declared in Section 10 through the `s:Keymap()` / `s:KeymapGroup()` helpers, which create the mapping and register its friendly description together — e.g. `call s:Keymap('n', '<leader>ct', ':call <SID>TrimTrailingWhitespace()<CR>', 'Trim Trailing Whitespace')` — so descriptions live next to the key definitions instead of in a separate table. Descriptions can still be overridden or added from your own config with `let g:which_key_names = {'n:SPC:x': 'My Hint', ...}` (keys are `"<mode>:<root>:<path>"` for leaves and `"<root>:<path>"` for group titles, applied lazily at popup init); anything without a registered description gets a name derived from the mapping's right-hand side. Requires Vim 9.0+ (`maplist()`); on Vim 8.2 the popup still works but only shows groups without leaf descriptions, and below 8.2 the leader keys fall back to plain `<Nop>`. The popup interceptors are buffer-local `<nowait>` mappings reinstalled into every buffer, so each prefix (`<Space>`, `g`, `[`, `]`) opens after `g:which_key_delay` ms instead of waiting `timeoutlen` for prefix disambiguation.
- **Completion and spelling**: Insert-mode arrow keys navigate the completion menu, `<Tab>` confirms suggestions, and completion can trigger after matching words. `<leader>uo` toggles spelling with English dictionary; `[s` and `]s` navigate spelling errors.
- **Automatic integrations**: Autocommands refresh Git status and signs, restore the last cursor position, apply filetype-specific indentation/comment settings, configure Quickfix and Netrw buffers, sync yanks through `wl-copy`, and keep the completion and whitespace helpers updated.
