# AGENTS.md

Guidance for AI coding agents working in this repository.

---

## What This Repository Is

This is a **GNU Stow-managed dotfiles repository** for **Debian-based systems**. Its goal is to provide a modular, reproducible, and version-controlled personal development environment: shell, terminal emulators, window manager, editor, CLI tools, container stacks, and administrative automation scripts.

The repository is the **source of truth** for these configurations. The live files under `$HOME` are **symlinks** created by GNU Stow that point back into this repository. Editing a file here changes the live configuration immediately; editing the live file edits this repository.

- **Remote:** `https://github.com/Chromiell/Dotfiles`
- **Default branch:** `main`
- **Target OS:** Debian / Ubuntu (some modules assume Wayland, X11, or containerized tooling)

### Core Model

Every **top-level directory is a Stow package**. Inside each package, the directory tree mirrors `$HOME`, so files land in the right place when stowed:

```text
~/.dotfiles/<package>/.config/<app>/...   ->   ~/.config/<app>/...
~/.dotfiles/<package>/.zshrc              ->   ~/.zshrc
~/.dotfiles/<package>/.local/bin/...      ->   ~/.local/bin/...
```

The hidden `.github/` directory is the one top-level directory that is **not** a
Stow package: it holds CI configuration and is never stowed (`stow */` skips
dot-directories because of `shopt -u dotglob`).

Stow is invoked from the repository root:

```bash
cd ~/.dotfiles
stow <package>          # create symlinks
stow -D <package>       # remove symlinks (source files are kept)
stow -R <package>       # restow / refresh after adding files
bash -c 'shopt -u dotglob; stow */'   # stow every module at once
```

### Shared Directories

Most packages own an exclusive subtree of `$HOME`, so Stow folds them into a
single symlink. A few packages instead write into directories that are shared
with other packages or with runtime tools. Those directories **must exist as
real directories before stowing**; otherwise Stow folds the whole directory into
one symlink pointing into the repository, and runtime writers would write into
the repo:

```bash
mkdir -p ~/.local/bin ~/Documents ~/Projects
```

| Directory | Stow packages | Layout after stowing | Also written at runtime by |
| :--- | :--- | :--- | :--- |
| `~/.local/bin` | `scripts` | real dir, files symlinked | Deja, znap, distrobox, `uv` |
| `~/Documents` | `scripts`, `guides` | real dir; `Scripts/`, `ScriptsData/` and `Guides/` are symlinks | — |
| `~/Projects` | `pythonScripts` | real dir; `PythonScripts/` is a symlink | — |

Because `~/Documents` itself already exists, Stow folds its subdirectories
(`Scripts`, `ScriptsData`, `Guides`) into symlinks rather than real
directories; likewise `pythonScripts` folds into `~/Projects/PythonScripts`.

---

## Repository Map

| Module | Category | Responsibility |
| :--- | :--- | :--- |
| `zsh/` | Shell | Zsh config split into numbered `00-startup` … `50-integrations` files (functions in `30-functions`, Nushell-style `jc`/`jq` verbs in `35-nushell`), Znap plugin manager, Powerlevel10k prompt, aliases. |
| `tmux/` | Multiplexer | Catppuccin Mocha tmux config, prefix-less navigation, status bar resource modules. |
| `neovim/` | Editor / IDE | LazyVim setup (run via an Arch Distrobox container), plus Yazi and Lazygit configs, and Laravel tooling via `laravel.nvim` (keymaps under `<leader>v`). Inline suggestions use GitHub Copilot through a custom blink.cmp source (`lua/config/copilot_source.lua`), triggered manually with `<M-a>`. Graphical file icons via `real-icons.nvim` (Flow Icons pack, installed by `lua/plugins/icons.lua` + `scripts/install-flow-icons.sh`). |
| `vim/` | Editor | Portable standalone `.vimrc` (pure Vimscript, zero plugins) mirroring LazyVim keybinds/theme; deployed via `stow vim` or `scp` to remote servers. |
| `git/` | Version Control | `.gitconfig` include chain, global ignore, and `_template` files copied to real secret files. |
| `scripts/` | Automation | Admin, DB backup/sync, Certbot/HAProxy, deployment, and desktop utility scripts, stowed into `~/Documents/Scripts`, `~/Documents/ScriptsData` and `~/.local/bin`. Sensitive values live in gitignored `Documents/ScriptsData/config.env`. |
| `guides/` | Documentation | Personal technical guides, how-to notes, and reference documents stowed into `~/Documents/Guides`. |
| `alacritty/` | Terminal | GPU-accelerated terminal emulator config (TOML + legacy YAML). |
| `kitty/` | Terminal | Kitty config and startup session profiles. |
| `niri/` | Window Manager | Modular KDL config for the scrollable-tiling Wayland compositor (DMS sub-configs). |
| `eza/` | CLI Tool | Custom theme for the `ls` replacement. |
| `fastfetch/` | CLI Tool | System information display config. |
| `fzf/` | CLI Tool | Fuzzy finder config and preview helper scripts. |
| `dockerFiles/` | Containers | Docker Compose stacks: Bugsink, Docmost, Gitea, Hoppscotch, Mailpit, Watchtower. |
| `pythonScripts/` | Input / Gaming | Python controller button-swap and macro scripts, plus a PDF-to-CSV table extractor, stowed into `~/Projects/PythonScripts`. |
| `composer/` | Development | Global PHP Composer settings. |
| `php-cs-fixer/` | Development | PHP coding-standards / PSR fixer config. |
| `opencode/` | AI / Development | Token-optimized OpenCode CLI config plus the `oh-my-opencode-slim` orchestrator and specialist team (including the Paladin security-review and Documenter docs marketplace agents), `opencode-tps-meter` plugin, self-contained GridCraft, WordCraft and PhotoCraft MCP servers (`gridcraft-mcp/`, `wordcraft-mcp/`, `photocraft-mcp/`), and the `browse` MCP server that drives the user's real Chrome through the OpenCode Browse extension. `cli.json` also installs the published `opencode-session-usage` TUI plugin from npm (source checkout at `~/Projects/opencode-session-usage`); its options live in `usage-sidebar.json`. |
| `images/` | Assets | Shared wallpapers and media assets. |
| `.github/` | CI | GitHub Actions workflows — ShellCheck, shfmt, actionlint, zsh syntax, Node.js syntax (`node --check`), gitleaks secret scan, typos, lychee, markdownlint, StyLua, Ruff, yamllint, a Stow-layout check, and a run-status notification webhook — plus Dependabot config. Code scanning uses GitHub's default setup (Python and Actions only; JavaScript/TypeScript stays disabled because CodeQL skips dot-directories). Not a Stow package; never stowed. Shared linter configs live in `.github/linters/`. Its docs live in `.github/CI.md` (deliberately **not** `README.md`, which GitHub would surface on the repository home page instead of the root `README.md`). The `opencode-review.yml` workflow reviews Dependabot PRs (auto-merging eligible patch/minor bumps) and `opencode-issue.yml` implements owner-authored `@opencode` issues as reviewable PRs; both are gated to Dependabot/the repository owner and inert without the `OPENCODE_API_KEY` secret (see the OpenCode Workflows section of `.github/CI.md`). |

Each module also has its own `README.md` with package requirements, module dependencies, structure, and setup steps. Read the relevant module README before changing that module.

---

## Conventions & Guardrails

1. **Stow layout is mandatory.** Any new file must be placed under the correct package at the path it should occupy in `$HOME`. Do not add files that would collide with existing `$HOME` files.
2. **Never commit secrets.** Sensitive values (passwords, hosts, tokens, service passwords) must stay in gitignored files:
   - `scripts/Documents/ScriptsData/config.env` (template: `config.env.example`)
   - `git/.config/git/.git_credentials`, `.git_user`, `.git_ignore_global` (templates: `*_template`)
   - `opencode/.config/opencode/service.json` and `*.local.json[c]`
   Always keep the tracked template (`*.example` / `*_template`) in sync with new variables, using sanitized placeholders.
3. **Respect per-module `.gitignore` files.** They intentionally exclude secrets, machine-local overrides, and regenerated runtime state (e.g. `lazy-lock.json`, the oh-my-opencode-slim manifest). Do not force-add ignored files.
4. **Keep module READMEs accurate.** When changing a module's packages, structure, or dependencies, update that module's `README.md`.
5. **Dependencies are cross-module.** Many modules depend on the Adwaita Mono and JetBrains Mono Nerd Fonts installed by `scripts/.local/bin/install-nerd-fonts`, and on `zsh/` for aliases. When adding a dependency, document it in both modules' READMEs (see existing "Dotfiles Module Dependencies" tables).
6. **No destructive operations.** Do not delete user configuration, remove Stow packages, or rewrite live `$HOME` files unless explicitly asked.
7. **Match existing style.** Config files, scripts, and READMEs follow consistent formatting and section conventions — mirror them.
8. **Shared directories must exist before stowing.** `~/.local/bin`, `~/Documents` and `~/Projects` are written to by multiple packages and/or runtime tools. Create them first (see **Shared Directories**) so Stow links files into them instead of folding them into repo symlinks.

---

## Licensing

- Original work in this repository is under the **MIT License** (`LICENSE`).
- Bundled third-party components are **excluded** from that license and keep their own terms. Always preserve their notices and license files:
  - `neovim/.config/nvim/**` → Apache-2.0 (`neovim/.config/nvim/LICENSE`, LazyVim)
- Full attribution lives in `THIRD-PARTY-NOTICES.md`. Update it (and the README License table) when you add or remove third-party/adapted content.
- Upstream dependencies installed at runtime (Zsh/Tmux plugins, Composer `vendor/`, the downloaded font binaries) are gitignored and not distributed, so their licenses do not apply to this repository.

---

## Maintaining This File

**Agents must keep this `AGENTS.md` current.** Whenever you add, remove, or meaningfully change something in this repository, update this file in the same change:

- **New module added** → add a row to the **Repository Map** table and a short description, and create/update its `README.md`.
- **Module removed or renamed** → remove or update its map row and any references here.
- **New top-level asset, script location, or convention** → document it in the relevant section (Repository Map, Conventions, or a new section).
- **Change to how the repo is installed, stowed, or structured** → update **What This Repository Is** / the Core Model.
- **New secret/template file** → add it to the **Never commit secrets** list.

Do not let this document drift from reality. If a change affects what an agent needs to know to work here safely and correctly, it belongs in `AGENTS.md`.
