# Neovim Setup Guide

This guide assumes you are using Debian as your base distribution. If you are using a different distribution, the package manager commands may differ.

## 📑 Index

- [1. Install Distrobox](#-1-install-distrobox)
- [2. Create a Distrobox Container](#-2-create-a-distrobox-container)
- [3. Enter the Distrobox Container](#-3-enter-the-distrobox-container)
- [4. Install Paru](#-4-install-paru)
- [5. Install Neovim and Dependencies](#-5-install-neovim-and-dependencies)
- [Dotfiles Module Dependencies](#-dotfiles-module-dependencies)
- [6. Install LazyVim & Dotfiles](#-6-install-lazyvim--dotfiles)
- [7. Exporting the nvim, yazi and lazygit binary](#-7-exporting-the-nvim-yazi-and-lazygit-binary)
- [8. Real File Icons (real-icons.nvim)](#-8-real-file-icons-real-iconsnvim)
- [9. Laravel support (laravel.nvim)](#-9-laravel-support-laravelnvim)
- [10. Inline suggestions (GitHub Copilot)](#-10-inline-suggestions-github-copilot)

---

## 📦 1. Install Distrobox

Distrobox allows you to create and manage containerized environments. To install Distrobox, run the following command:

```bash
sudo apt install distrobox
```

## 🏗 2. Create a Distrobox Container

You can create a Distrobox container using the following command. We use Arch Linux Toolbox because it ships directly with the latest version of Neovim.

```bash
distrobox create -n arch -i quay.io/toolbx/arch-toolbox:latest
```

## 🚪 3. Enter the Distrobox Container

To enter the Distrobox container, use the following command:

```bash
distrobox enter arch
```

## 🧰 4. Install Paru

Paru is an AUR helper that simplifies the process of installing packages from the Arch User Repository (AUR). To install Paru, run the following commands inside the Distrobox container:

```bash
sudo pacman -S --needed base-devel
git clone https://aur.archlinux.org/paru.git
cd paru
makepkg -si
```

## 📦 5. Install Neovim and Dependencies

Once you are inside the Distrobox container, you can install Neovim using the package manager. For Arch Linux, use the following command:

```bash
paru -S neovim tree-sitter-cli curl lazygit wl-clipboard yazi ffmpeg 7zip jq poppler fd ripgrep fzf eza zoxide resvg imagemagick micro nodejs
```

> [!TIP]
> To have PHP Intelephense  working, you will also need to install the `php` package and enable the iconv extension. You can do this by running the following command:

```bash
paru -S php composer
micro /etc/php/php.ini
```

Then, find the line that says `;extension=iconv` and remove the semicolon to enable the extension. Save the file and exit.

> [!TIP]
> To have spelling highlighting for English (US and UK) and Italian languages you need to manually install CSpell with NPM, you can install this package by exiting from the Distrobox container and installing [nvm](https://github.com/nvm-sh/nvm) in your base system, install the latest LTS version of Node and install the following package:

```bash
npm install -g cspell @cspell/dict-it-it @vlabo/cspell-lsp
```

Everything else should be taken care by Mason automatically.

---

## 🧩 Dotfiles Module Dependencies

| Module | Dependency Type | Description |
| :--- | :--- | :--- |
| [`php-cs-fixer`](../php-cs-fixer) | Formatter Config | Neovim's PHP formatter (`lua/plugins/php-cs-fixer.lua`) explicitly uses `~/.config/php-cs-fixer/.php-cs-fixer.php`. |
| [`composer`](../composer) | Package Manager | Global Composer configuration provides `friendsofphp/php-cs-fixer` used for formatting. |
| [`scripts`](../scripts) | Assets / Icons | File tree icons, Lualine statusline, and Snacks UI symbols require the **Adwaita Mono Nerd Font** installed by `install-nerd-fonts`. |
| [`tmux`](../tmux) | Terminal Pass-through | `set -g allow-passthrough on` in `~/.config/tmux/tmux.conf` is required so `real-icons.nvim` can render Kitty Graphics Protocol image icons while Neovim runs inside a tmux session. |
| [`vim`](../vim) | Related Module | Optional standalone Vim configuration mirroring this LazyVim environment on machines without Neovim. |

---

## 🚀 6. Install LazyVim & Dotfiles

To deploy the configurations, run GNU Stow from the dotfiles directory:

```bash
cd ~/.dotfiles && stow neovim
```

> [!NOTE]
> Running `stow neovim` creates the symbolic link for `~/.config/nvim` (a full folded directory link, so there is nothing else for it to link).

Once installed you can start Neovim by running:

```bash
nvim .
```

This will pull all necessary packages and set up LazyVim for you. You can customize your Neovim configuration by editing the files in the `~/.config/nvim` directory.

## 🔗 7. Exporting the nvim, yazi and lazygit binary

To use the Neovim, Yazi and Lazygit binaries outside of the Distrobox container, you can create symbolic links to the binaries in a directory that is included in your system's PATH. By default Distrobox exports binaries to `~/.local/bin`. Run the following commands:

```bash
distrobox-export --bin /bin/nvim
distrobox-export --bin /bin/yazi
distrobox-export --bin /bin/lazygit
```

---

## 🎨 8. Real File Icons (real-icons.nvim)

File and folder icons are rendered as **real terminal images** through the Kitty Graphics Protocol using [real-icons.nvim](https://github.com/Mirsmog/real-icons.nvim), with the icon pack taken from the **Flow Icons** VS Code theme (variant *Flow Deep*).

- **Pack source:** the icons.lua build step runs `~/.config/nvim/scripts/install-flow-icons.sh`, which downloads the Flow Icons extension from Open VSX into `~/.local/share/nvim/real-icons/packs/flow-icons`. The script resolves the **latest published version** every run (early-exits when the installed pack matches, replaces an outdated pack in place).
- **Startup update:** after `UIEnter`, `icons.lua` queries the Open VSX API in a background `vim.system` job; when a newer release exists and the network is reachable, the installer runs automatically and Neovim notifies the user to restart. Everything stays silent on network failure, and the existing pack is never touched in that case.
- **Recoloring:** Flow Icons' default (generic) directory icon is gray; the installer post-processes each manifest's top-level `folder` / `folderExpanded` / `rootFolder*` defaults from the `folder_gray` to the `folder_blue` definition (blue-ish fill `#3b82f6`), so plain folders render blue while named special folders (`src`, `test`, …) keep their own icons. NET: this is wired into the installer so re-installs/upgrades re-apply it automatically.
- **Switching variants:** edit `theme` in `lua/plugins/icons.lua` (`flow-deep`, `flow-dim`, `flow-dawn`, `flow-you`) or pick another pack at runtime with `:RealIcons packs` (use `s` to save the default).
- **Buffer tab icons:** LazyVim's `bufferline` spec ships its own `options.get_element_icon` (a filetype-only mini.icons glyph) that wins over real-icons' automatic integration merge, leaving the top-bar tabs on the default icons. `lua/plugins/bufferline.lua` explicitly points the option at real-icons' callback, so tab icons follow the Flow Icons theme (real images on Ghostty/Kitty, Nerd Font fallback elsewhere) and resolve the actual file name rather than just the filetype.
- **Statusline layout:** `lua/plugins/lualine.lua` keeps every customized component (project git counter, diagnostics, encoding, branch, clock, …) but adopts the real-icons showcase format on a flat bar. The mode is a single letter in a rounded pill (`N`); its right edge melds directly into the darker branch/git block (branch text tinted by the active mode's background colour), which then rounds back into the flat bar. On the right, the darker navigation block (progress + `line:col`, both tinted with the active mode's background colour) melds directly into the far-right mode-coloured time pill (`  15:38 `). Transitions use single ``/`` caps with the adjacent block's background, so there are no neutral gaps between the connected backgrounds; Normal/Insert/Visual/Replace/Command/Terminal recolour the mode and time pills together while the branch/navigation blocks stay darker.
- **Icon size:** `size = { padding = 7 }` in `lua/plugins/icons.lua` adds a transparent margin inside the 64px PNG canvas, shrinking the visible glyph (~22% at 7) while the reserved 2×1 terminal-cell footprint stays the same. Increase `padding` for smaller icons, decrease for larger; `size.pixels` controls raster sharpness only, not displayed size. Changing `padding` regenerates the PNG cache on first render.
- **Terminal requirements:** image icons only render in **Ghostty** or **Kitty**. Inside tmux the tmux module's `allow-passthrough` option is required. WezTerm, Neovide, Windows Terminal, etc. automatically fall back to font icons (`mini.icons` / Nerd Font).
- **tmux detach/reattach:** Kitty images belong to the alternate screen, so detaching a client makes the terminal discard every uploaded icon, and tmux cannot replay Kitty passthrough graphics. `real-icons` caches uploaded image ids and therefore does not resend them by itself. `icons.lua` keeps a `tmux wait-for real-icons-reattach` waiter per Neovim instance; tmux's `client-attached` hook signals that channel and the waiter re-runs `require("real-icons").setup(opts)`, which clears the upload cache and retransmits the icons. Without the watcher, `:lua require("real-icons").use_pack("flow")` restores them manually.
- **tmux terminal detection:** `real-icons` normally reads `#{client_termname}` itself, but inside the container there is no `tmux` on `PATH`, so it falls back to environment variables inherited from whichever terminal started the tmux server. Attaching from a different terminal (e.g. a Kitty-started server viewed from Windows Terminal) then kept the image backend active and rendered empty placeholder cells. `icons.lua` queries the client term with the host tmux binary and passes an explicit `backend`: Kitty/Ghostty (`xterm-kitty`, `xterm-ghostty`) force images, every other terminal forces the mini.icons glyph fallback. The backend is re-evaluated on every attach, so switching terminals works in both directions.
- **Input-buffer noise in tmux (`snacks.image`):** when a picker (e.g. `<leader><space>`) previews an image, `snacks.image` probes the terminal with `\e[>q` (XTVERSION). Its tmux workaround ([folke/snacks.nvim#2332](https://github.com/folke/snacks.nvim/issues/2332)) only runs when a `tmux` binary exists and `extended-keys` is exactly `on`. Inside the Distrobox container there is **no `tmux`**, so the workaround never runs and the probe reply (e.g. `kitty(0.48.2)`) leaks into the input buffer. `lua/plugins/snacks.lua` pre-seeds the terminal detection (kitty + tmux passthrough transform) whenever snacks' workaround is unusable, so no probe is sent; on the host (or if `tmux` is added to the container with `extended-keys on`) it is skipped and snacks handles it natively.
- **Dependencies:** `ImageMagick` (installed with the packages in section 5) rasterizes the SVG icons into a PNG cache.
- **`gx` on WSL (`vim.ui.open` in Distrobox):** Neovim resolves `gx` via `vim.ui.open`, whose Linux handler is `xdg-open`. Inside the Distrobox container that is Distrobox's own host-delegating wrapper and the spawned host process gets a PATH without the `/mnt/c` Windows interop directories, so on WSL xdg-open cannot detect `explorer.exe`, fails to classify the session as WSL, and exits **3** ("no method available") — surfaced as `vim.ui.open: command failed (3): { "xdg-open", ... }`. On the host itself the WSL branch is detected and rundll32 opens the Windows browser, and on native Debian the desktop's MIME handlers are found regardless of the sanitized PATH. `lua/config/functions.lua` (section 6) therefore replaces `vim.ui.open` **only when Neovim runs in a container on a WSL kernel with Windows interop binaries present** (`/mnt/c/Windows/System32/rundll32.exe` + `/mnt/c/Windows/explorer.exe`), routing URIs and paths through `rundll32 url.dll,FileProtocolHandler` by absolute path (paths are translated: `/mnt/<drive>/...` → `<DRIVE>:/...`, everything else → `\\wsl.localhost\<distro>\...` UNC; `explorer.exe` is deliberately avoided because it exits 1 on success). `vim.ui.open(path, { cmd = ... })` overrides pass through to the stock implementation. Native Linux and the WSL host keep the stock handler unchanged. rundll32 also needs a live `$WSL_INTEROP` socket: a long-lived tmux server retains the value from the WSL session that started it, which becomes stale after a WSL restart; Distrobox forwards that path into the container and the Windows binary exits **1** (`UtilConnectUnix: connect failed`) — surfaced as `vim.ui.open: command failed (1): { "/mnt/c/Windows/System32/rundll32.exe", ... }`. Section 6 therefore uses the inherited socket only while it is a live socket and otherwise picks a live `/run/WSL/*_interop` socket (preferring `2_interop`) for the `vim.system` call.

> [!NOTE]
> Flow Icons' upstream README markets the extension as a premium theme ("demo icons only" without a license). The published `2.0.9` VSIX verified here ships the complete icon set per its own manifests — verify your license terms at <https://flow-icons.pages.dev> before reuse outside this setup.

---

## 🐘 9. Laravel support (laravel.nvim)

[laravel.nvim](https://github.com/adalessa/laravel.nvim) turns a Laravel project into a first-class editing experience: pickers, virtual model / route info, a Blade-aware `gf`, tinker, an Artisan Hub, code actions and completion. It is configured in `lua/plugins/laravel.lua`.

- **Lazy loading:** the plugin loads on the `php` / `blade` filetypes, on `BufEnter composer.json`, and on the first `<leader>v*` keypress. Outside a Laravel project it is a no-op.
- **Keymaps:** bound under a dedicated **`<leader>v`** which-key group (`<leader>l` is already LazyVim's `:Lazy`): `vl` master picker, `va` artisan, `vr` routes, `vm` make, `vc` custom commands, `vo` resources, `vh` docs, `vt` code actions, `vu` Artisan Hub, `vp` Command Center. `<C-g>` opens the view finder and `gf` follows `route()` / `view()` / `config()` / `env()` / `Inertia::render()` strings.
- **`gf` on middleware aliases (config extension):** laravel.nvim's own `gf` cannot follow a middleware alias, so `lua/config/laravel_middleware.lua` extends the `gf` keymap in `lua/plugins/laravel.lua`: with the cursor on a string argument of `middleware(...)` / `->middleware(...)` (e.g. `Route::middleware('elearning.reset-password')`, `['auth:attendee,user']`, `->middleware('throttle:api')`) it opens the class that implements it. The alias → class map is read from the booted app's router (`app('router')->getMiddleware()`), so aliases registered in `bootstrap/app.php` resolve exactly as Laravel resolves them, and the file is located with laravel.nvim's `class_finder` (PHP reflection). Middleware parameters (`auth:attendee,user`), middleware groups (`web` / `api`) and class names passed directly are handled. Anything else falls through to the stock `gf`.
- **`gd` on Laravel symbols (config extension):** `gd` is LazyVim's definition jump, extended in `lua/config/functions.lua` (section 7) for what Intelephense cannot follow. When a symbol only resolves into a generated `_ide_helper.php` stub (facade methods and runtime macros registered with `Http::macro()`, `Str::macro()`, …), the `@see` hint ide-helper writes is followed: a macro lands on its `macro('name', …)` registration inside the service provider, a proxied method on its declaration. Model stubs (`_ide_helper_models.php`) always resolve to the real model in `app/**/<Model>.php`: a class reference lands on its class declaration, a property on its accessor (or on the class declaration when the model has no accessor — the old `<leader>cj` behaviour). The generated model stub itself is never opened. When Intelephense returns no definition at all for a magic attribute on a chained receiver (`Product::find(...)?->is_elearning`), the `getIsElearningAttribute()` accessor is located directly in the app. When it loses the receiver's type altogether because the variable was assigned from a magic Eloquent static (`$customer = Customer::where(...)->first()`), the class is inferred from an `@var`, a typed parameter/property, or the nearest `$var = new Class` / `$var = Class::` assignment, and the method is opened on that class (otherwise a method declared exactly once under `app/` is accepted). Namespaces are mapped through the PSR-4 maps of `composer.json` and `vendor/composer/autoload_psr4.php` (no PHP process involved); other unresolved ide-helper symbols open the stub itself, exactly like the stock jump.
- **Pickers & completion:** pickers are backed by **snacks.picker** (this config's primary picker); the completion source plugs into **blink.cmp** automatically.
- **Requirements:** `ripgrep` and `jq` (already installed in section 5), the `php` + `json` Tree-sitter parsers (`php` is added to `ensure_installed` in `lua/plugins/laravel.lua`), `nui.nvim` / `plenary.nvim` / `nvim-nio` (declared as dependencies), and a **writable `vendor/`** in each project — the plugin generates small server-side helper files there. Generated `_ide_helper*.php` stubs from `barryvdh/laravel-ide-helper` are what the `gd` stub resolution parses. Verify the setup with `:checkhealth laravel`.

---

## 🤖 10. Inline suggestions (GitHub Copilot)

Inline suggestions come from GitHub Copilot (the free plan is enough). They are configured in `lua/plugins/inline-suggestions.lua` and implemented by `lua/config/copilot_source.lua`, a `blink.cmp` source that talks to `copilot-language-server` directly.

- **Usage:** press `<M-a>` in insert mode to request up to 3 suggestions. They are listed in the completion menu with the selected one previewed as ghost text: `<C-n>` / `<C-p>` to choose, `<Tab>` to accept. Copilot often returns the same text more than once; duplicates are merged, so fewer than 3 may show.
- **Multi-line suggestions:** the source uses Copilot's panel request, which samples 10 solutions for the same single credit as an inline request. The first two slots get single-line solutions and the third a multi-line one (marked `⏎`), when Copilot wrote one; otherwise the slots are filled with whatever kind there is. Copilot decides the length itself: multi-line answers mostly come in empty blocks, at the start of a line, or for an argument such as a closure, and rarely inside a query or an attribute list. A multi-line suggestion made in the middle of a line that also finishes that line is inserted in two parts: the text before the rest of the line at the cursor, and the new lines below the line. The ghost text previews only the first part; the documentation window shows all of it.
- **Manual only:** nothing is requested while typing, because every request uses the free monthly allowance. One `<M-a>` is one request, or two when the first one comes back empty or hangs for 5 seconds.
- **Setup:** Mason installs `copilot-language-server` (it needs `nodejs`, installed in section 5). Run `:CopilotSignIn` once per machine; the session is stored in `~/.config/github-copilot`.
- **Why no Copilot plugin:** the language server refuses any position followed by more than closing punctuation, and it returns empty completions when the real buffer is open in it. Plugins such as `copilot.lua` therefore only work at the end of a line. The source sends a temporary copy of the buffer instead, with the text after the cursor moved to the next line. For the same reason the regular `copilot` LSP server is disabled.

---

## 🩹 11. Tree-sitter Vim compatibility

nvim-treesitter's `main` branch moved to the rewritten tree-sitter-vim grammar (Dec 2026), which renamed or replaced node types that third-party Vim queries still reference. Two local overrides keep Vim script buffers working until those plugins update:

- `queries/vim/rainbow-vim.scm` replaces rainbow-delimiters' stale `vim/rainbow-delimiters.scm` query (the old `dictionnary` node and removed unary/binary/ternary wrapper patterns) and is selected via `vim = "rainbow-vim"` in `lua/plugins/rainbow.lua`.
- `lua/plugins/matchup.lua` overrides vim-matchup's `vim` `matchup` query with `vim.treesitter.query.set()`, mapping `return_statement`, `elseif_statement`, `else_statement`, `break_statement` and `continue_statement` to the new `(command name: (command_name))` and `*_clause` nodes.
