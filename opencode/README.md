# OpenCode Configuration

A token-optimized global [OpenCode](https://opencode.ai) configuration intended for
OpenCode Go / Zen (Console) subscriptions. It keeps junk directories out of indexing,
caps tool output and image sizes, compacts context earlier, and generates session
titles with a **free** model — while keeping API keys out of this public repository.

It also ships the [oh-my-opencode-slim](https://github.com/alvinunreal/oh-my-opencode-slim)
plugin, which turns OpenCode into an **orchestrator plus a team of specialist
subagents** running on the OpenCode Go subscription, the
[opencode-tps-meter](https://github.com/ChiR24/opencode-tps-meter) plugin, which adds a
live tokens-per-second meter to the TUI ([section 6](#-6-live-throughput-meter-opencode-tps-meter)),
and the standalone [opencode-session-usage](https://github.com/Chromiell/opencode-session-usage)
sidebar plugin ([section 10](#-10-usage-sidebar)). The tracked `academic-research` skill
and `/research` / `/paper` commands build source-backed papers in plain Markdown
([section 11](#-11-academic-research-workspace)).

---

## 📑 Index

- [1. Install Node.js & OpenCode](#-1-install-nodejs--opencode)
- [2. Deploy Configuration with GNU Stow](#-2-deploy-configuration-with-gnu-stow)
  - [Fresh-machine checklist](#fresh-machine-checklist)
- [3. Configuration Structure](#-3-configuration-structure)
- [4. Token & Usage Optimizations](#-4-token--usage-optimizations)
- [5. Multi-Agent Setup (oh-my-opencode-slim)](#-5-multi-agent-setup-oh-my-opencode-slim)
  - [Active preset (`opencode-go`)](#active-preset-opencode-go)
    - [Orchestrator: decide and delegate](#orchestrator-decide-and-delegate)
    - [Oracle: planner and advisor](#oracle-planner-and-advisor)
  - [Marketplace agents](#marketplace-agents)
  - [Usage](#usage)
  - [Browser control with the `browse` extension](#browser-control-with-the-browse-extension)
  - [Browser testing with `playwright-cli`](#browser-testing-with-playwright-cli)
  - [Desktop control with `desktop-use`](#desktop-control-with-desktop-use)
  - [Background subagents](#background-subagents)
  - [Using a single model instead](#using-a-single-model-instead)
  - [Updating](#updating)
- [6. Live Throughput Meter (opencode-tps-meter)](#-6-live-throughput-meter-opencode-tps-meter)
- [7. Secrets & Environment Variables](#-7-secrets--environment-variables)
- [8. MCP Servers](#-8-mcp-servers)
- [Related Modules](#-related-modules)
- [9. Editor Schema Warnings (Neovim)](#-9-editor-schema-warnings-neovim)
- [10. Usage Sidebar](#-10-usage-sidebar)
- [11. Academic Research Workspace](#-11-academic-research-workspace)

---

## 📦 1. Install Node.js & OpenCode

OpenCode is distributed as an npm package. The recommended way to manage Node.js is
[nvm](https://github.com/nvm-sh/nvm); install it in your base system, then install the
latest LTS version of Node.

Install OpenCode globally with npm:

```bash
npm install -g @opencode/cli
```

Verify the installation and the version (this configuration targets OpenCode **v2**):

```bash
opencode --version
```

---

## 🔗 2. Deploy Configuration with GNU Stow

From the dotfiles repository (assumed to be `~/.dotfiles`), stow the `opencode` package:

```bash
cd ~/.dotfiles
stow opencode
```

This folds the whole configuration directory into a single symlink:

- `~/.config/opencode` $\rightarrow$ `~/.dotfiles/opencode/.config/opencode`

> [!IMPORTANT]
> `service.json` is generated locally by OpenCode and contains a service password. It
> lives inside this module directory but is **never** committed — the module
> `.gitignore` excludes it.

### Fresh-machine checklist

Config files travel through Git, but a few things are per-machine:

1. `stow opencode` (and `stow zsh`, which provides the environment variables below).
2. `opencode auth login` and sign in to **OpenCode Go** — credentials live in
   `~/.local/share/opencode/opencode.db`, not in this repository.
3. Ensure the OpenCode env vars are present (they are in the tracked `zsh/.zshenv`
   once stowed — see [section 5](#-5-multi-agent-setup-oh-my-opencode-slim)).
4. Install the two marketplace agents. They are **not** vendored here and are not
   downloaded automatically by `stow` or by the plugin on first start:

   ```bash
   npx -y oh-my-opencode-slim@latest marketplace install alvin/paladin
   npx -y oh-my-opencode-slim@latest marketplace install alvin/documenter
   ```

   The tracked preset already selects both under `marketplace.agents_add`, so no
   `marketplace enable` step is needed.
5. The usage panel is installed from npm as `opencode-session-usage`,
   as described in [section 10](#-10-usage-sidebar).
6. `opencode service restart`, then confirm the plugin loaded with `opencode plugin list`.

`service.json`, the npm plugin cache (`~/.cache/opencode/npm`), plugin runtime
state, and session/credential data are recreated automatically. Marketplace agent
packages are the exception: they live in the shared store at
`~/.local/share/opencode/storage/oh-my-opencode-slim/marketplace/` and must be
installed once per machine as described above.

---

## 🧱 3. Configuration Structure

```text
~/.config/opencode/            → symlink to ~/.dotfiles/opencode/.config/opencode/
├── opencode.jsonc            # Tracked (stowed): global config, MCP servers, plugins
├── cli.json                  # Tracked: TUI-only settings + external usage-sidebar plugin
├── usage-sidebar.json        # Tracked: usage panel options (refresh, position, display)
├── oh-my-opencode-slim.json  # Tracked: multi-agent presets (opencode-go active)
├── gridcraft-mcp/            # Tracked: self-contained GridCraft MCP server
│   ├── server.mjs            #   bundled-CLI proxy (--connect / headless)
│   ├── tools.json            #   tool schemas mirrored from GridCraft (review only)
│   └── smoke.mjs             #   headless smoke test (manual, after AppImage upgrades)
├── wordcraft-mcp/            # Tracked: self-contained WordCraft MCP launcher
│   ├── server.mjs            #   bundled-CLI proxy (roots; CLI routes per call)
│   ├── tools.json            #   tool schemas mirrored from WordCraft (review only)
│   └── smoke.mjs             #   headless smoke test (manual, after AppImage upgrades)
├── photocraft-mcp/           # Tracked: self-contained PhotoCraft MCP launcher
│   ├── server.mjs            #   token-verified bridge / headless fallback
│   ├── tools.json            #   tool schemas mirrored from PhotoCraft (review only)
│   └── smoke.mjs             #   headless smoke test (manual, after AppImage upgrades)
├── commands/                 # Tracked: custom slash commands (/research, /paper)
├── skills/                   # Tracked: custom skills (academic-research, desktop-use, playwright-cli, oh-my-opencode-slim)
└── service.json              # Local service password (git-ignored)
```

`opencode.jsonc` is **JSONC**, so it supports comments and trailing commas.
`cli.json` is **strict JSON** (no comments) and holds terminal-only preferences,
which are separate from the server/project config in `opencode.jsonc`. For example,
`"prompt": { "paste": "full" }` shows pasted text in full instead of a
`[Pasted ~N lines]` placeholder so it can be edited in the prompt input (set it to
`"compact"` to restore the placeholder). Valid edits reload while the TUI is running.
`keybinds` in the same file binds `ctrl+home` / `ctrl+end` to
`input.buffer.home` / `input.buffer.end`, which jump to the first character of the
first line and the last character of the last line in the prompt editor.

> [!NOTE]
> Older plugin releases wrote a `.oh-my-opencode-slim/` skills manifest in this
> directory. Current releases register bundled skills in-process and remove that
> legacy directory; runtime state (TUI state and the marketplace package store)
> lives under `~/.local/share/opencode/storage/oh-my-opencode-slim/`. Nothing
> under `~/.config/opencode` needs restoring by hand.

---

## ⚡ 4. Token & Usage Optimizations

| Setting | Value | Why |
| :--- | :--- | :--- |
| `agents.title.model` | `opencode/mimo-v2.6-flash-free` | Session titles are generated by a **free** model instead of a paid one (Haiku / Nano / Flash). |
| `tool_output` | 1000 lines / 45 KB | Truncates tool results before they enter the context; the full output is still saved to disk. Stays below the `read` tool's own 2000-line / 50 KiB page so ordinary file reads arrive in one call. |
| `media.image` | 1600×1600, 2 MiB | Resizes oversized image attachments before they reach the model. |

**Compaction is deliberately left at its defaults** (`keep.tokens: 15000`,
`auto: true`, and an implicit `buffer` of 15% of the model window, minimum 16k).
It triggers when the estimated next request approaches the model's context
window, not every N tokens: on a 1M-token model (DeepSeek V4.1 Flash) that is
around 850k tokens, so most sessions never compact. A smaller `buffer` pushes the
trigger to the edge and leaves no room for the summary, which then has to drop
older exchanges.

**`watcher.ignore` was removed.** It only filters filesystem-watch events and
does not affect what `glob`, `grep`, or `read` can see, so it saved no tokens.
Search exclusion belongs in a repository's `.gitignore` or a ripgrep `.ignore`
file, both of which the tools already honour.

The free model lineup changes over time. Confirm what your account offers with
`opencode models` (or `/models` in the TUI) and update `agents.title.model` if needed.

---

## 🧠 5. Multi-Agent Setup (oh-my-opencode-slim)

The plugin is loaded by both the server and the TUI from the `plugins` array in
`opencode.jsonc`:

```jsonc
"plugins": [
  "@tarquinen/opencode-dcp@latest",
  "oh-my-opencode-slim",
  { "package": "opencode-tps-meter@latest", "options": { /* see section 6 */ } }
]
```

OpenCode resolves the plugin from npm on first start, so no install step is
needed for the plugin itself. Marketplace agent packages are separate: they are
not downloaded automatically and must be installed once per machine (see
[Marketplace agents](#marketplace-agents)). `oh-my-opencode-slim`'s behavior is
configured in `oh-my-opencode-slim.json`,
which defines two model presets — **`opencode-go` is active**, and `openai` is kept
for quick switching with the `/preset` command.

### Active preset (`opencode-go`)

The mapping below was chosen per role for the best fit/price trade-off on the Go
subscription (prices are USD per million tokens, in/out):

| Agent | Model | Variant | Rationale |
| :--- | :--- | :--- | :--- |
| orchestrator (primary) | `opencode-go/glm-5.3` | `max` | Strong reasoning + instruction-following for reliable delegation at $1.40/$4.40 (GLM model family, distinct from the DeepSeek specialists). No prompt append and no edit-deny permission are applied. |
| oracle | `opencode-go/deepseek-v4-pro` | `max` | Strongest high-reasoning on Go at $0.66/$1.98 — ~4× cheaper than `qwen3.7-max`. |
| explorer | `opencode-go/deepseek-v4.1-flash` | `high` | Fast model with higher reasoning for codebase recon plus external docs and web research (`context7`, `gh_grep`, `websearch`); 1M ctx, vision, $0.15/$0.60. |
| designer | `opencode-go/deepseek-v4.1-flash` | `max` | Same fast, vision-capable model as explorer but at max reasoning for UI/UX and frontend polish; $0.15/$0.60. |
| fixer | `opencode-go/deepseek-v4.1-flash` | `high` | Reliable scoped coding at the lowest cost tier. |
| observer | `opencode-go/mimo-v2.6-flash` | *(none)* | Paid Go variant of the same MiMo flash model; vision-capable at $0.14/$0.28, so visual analysis stays within the Go subscription. |
| council (synthesiser) | `opencode-go/glm-5.3` | `max` | Strong synthesiser from the GLM family; council is manual/high-cost. |
| councillor-alpha | `opencode-go/deepseek-v4-pro` | `max` | DeepSeek perspective. |
| councillor-beta | `opencode-go/qwen3.8-max` | `xhigh` | Qwen perspective (different model family). |
| councillor-gamma | `opencode-go/glm-5.3` | `max` | GLM perspective (different model family). |

> [!TIP]
> **Subagents can reach `@observer` too.** `explorer`, `oracle` and `designer`
> carry a `task` permission of `{"*": "deny", "observer": "allow"}`, so a
> screenshot or diagram found mid-reconnaissance can be described by the vision
> model without routing back through the orchestrator. OpenCode rejects nested
> subagents at its default depth of 1, so `opencode.jsonc` sets
> `"experimental": { "subagent_depth": 2 }` — exactly one extra hop. `fixer`,
> `observer` itself and the council synthesiser keep deny-all `task` maps and
> stay non-spawning.

> [!NOTE]
> **`librarian` was merged into `explorer`** in oh-my-opencode-slim 3.0.5
> ([PR #1581](https://github.com/alvinunreal/oh-my-opencode-slim/pull/1581)), so there is
> no separate `@librarian` subagent. `explorer` now owns both codebase recon and
> external docs/library research (`context7`, `gh_grep`). Legacy `librarian` config
> keys and `librarian_append.md` files still alias to explorer, but canonical
> `explorer` fields win per-field. This config uses `explorer` directly and lists its
> MCPs explicitly (`context7`, `gh_grep`, `websearch`): the plugin's explorer default is
> only `context7` + `gh_grep`, so `websearch` must be named to give explorer Exa web
> search in addition to fetching known URLs.

The **council** exists only because a top-level `council` block is present in
`oh-my-opencode-slim.json`; delete that block to remove `@council` entirely. It is
never auto-delegated and runs three parallel frontier councillors plus a synthesiser,
so treat it as a deliberate, higher-cost escalation.

#### Orchestrator: decide and delegate

The orchestrator is the plugin's built-in primary agent: it plans, delegates,
monitors, reconciles, and verifies specialist work. Upstream also lets it act
directly when it already holds the needed context, the change is small and clear,
or the work is mostly context (docs, changelogs, summaries) — a fresh delegate
would have to rediscover that context.

Append prompts are the supported tuning mechanism: `{agent}_append.md` files
live in `~/.config/opencode/oh-my-opencode-slim/` (or a `{preset}/` subdirectory
for preset-specific tuning) and are added *after* the built-in prompt, unlike
`agents.<name>.prompt` in config which *replaces* it. This repository no longer
ships an append file, so every agent runs on its stock prompt (see below).

> [!WARNING]
> Upstream presets are generated by the installer and are often **outdated**. The
> bundled `opencode-go` preset assigned `"variant": "max"` to the oracle on
> `qwen3.7-max`, but that model exposes **no variants**, so OpenCode aborted every
> oracle child session with
> `SessionRunnerModel.VariantUnavailableError: Variant unavailable for opencode-go/qwen3.7-max: max`.
> The preset was re-audited and every model/variant pair below was checked against
> the provider. A model only accepts variants OpenCode actually exposes — verify
> before trusting any preset. List them with `opencode api get /api/model`
> (the `variants` field), or pick a model/variant in `/models`.

#### Deepwork is opt-in

**The always-on deepwork append was removed.** The tracked
`oh-my-opencode-slim/orchestrator_append.md` used to be appended to the built-in
orchestrator prompt. It told the orchestrator to load the `deepwork` skill at the
start of every session, treat the first user message as the deepwork task, and
pin its router head to `.slim/deepwork/$OPENCODE_SESSION_ID.md` (matching what
`/deepwork` does). That file is no longer in this repository — the
`oh-my-opencode-slim/` override directory is gone — so an orchestrator session
now starts from the stock prompt and enters deepwork only when you ask for it
with `/deepwork <task>`.

The plugin's bundled `deepwork` skill is registered in-process, so `/deepwork`
works without a tracked skill copy. The older tracked `skills/deepwork/SKILL.md`
copy was removed earlier so it would not shadow that bundled workflow. Always-on
deepwork can be restored deliberately by dropping an `orchestrator_append.md`
back into `~/.config/opencode/oh-my-opencode-slim/`; append prompts remain fully
supported.

#### Oracle: planner and advisor

`@oracle` is the plugin's built-in high-reasoning advisor, configured here as
`opencode-go/deepseek-v4-pro` at `max` with the `simplify` skill. Consult it for
architecture, approach, hard-bug, and debugging decisions.

### Marketplace agents

Two marketplace agents are **selected** by the active `opencode-go` preset in the
user-level plugin config (`~/.config/opencode/oh-my-opencode-slim.json`, not a
project-local `.opencode/` override):

- **`alvin/paladin`** v1.0.1 — standalone, read-only security reviewer.
- **`alvin/documenter`** v1.0.0 — documentation architect with documentation-only
  write authority.

`marketplace.agents_add` only activates a package; it does **not** download one.
There is no auto-install hook: GNU Stow only creates symlinks, and the plugin
resolves the configured package IDs at startup but never downloads missing
packages. The packages are not vendored in this repository, and `stow opencode`
only links the config. On a new machine, install them once **before** opening
OpenCode:

```bash
npx -y oh-my-opencode-slim@latest marketplace install alvin/paladin
npx -y oh-my-opencode-slim@latest marketplace install alvin/documenter
```

Then restart OpenCode (`opencode service restart`). No `marketplace enable` step is
needed because the tracked preset already lists both packages. If OpenCode is
started first, the agents are absent; `marketplace status` reports
`alvin/... is not installed` until they are installed.

Alternatively, ask the orchestrator to install them; it exposes the
`marketplace_manage` tool. Marketplace packages live in the shared store at
`~/.local/share/opencode/storage/oh-my-opencode-slim/marketplace/`, outside Stow
and Git.

A top-level `agents` block in the same file pins each one's model and variant under
its runtime name (`paladin`, `documenter`):

| Agent | Model | Variant | Role |
| :--- | :--- | :--- | :--- |
| `paladin` | `opencode-go/glm-5.3` | `max` | Read-only security review |
| `documenter` | `opencode-go/deepseek-v4.1-flash` | `high` | Documentation-only edits |

Both pins are deliberate: `paladin` stays on `glm-5.3` at `max` for strong
reasoning because security review is infrequent and read-only, while `documenter` is
pinned to the cheap flash tier so documentation work never inherits a frontier
per-token price. Documenter runs at `high` rather than
`low` because coherence and cross-document reconciliation depend on reasoning
effort, and the extra thinking tokens cost ~$0.002 per run at $0.15/$0.60.
`deepseek-v4.1-flash` cache reads ($0.003/M) also suit its read-heavy source
trawling far better than Claude/GPT-tier models, whose cache writes cost ~40×
more.

Their versions follow what the marketplace serves; the versions above are the ones
installed when they were enabled. Update them with `marketplace update <id>` and
restart OpenCode.

### Usage

- `build` is pinned as the default primary agent in `opencode.jsonc`
  (`"default_agent": "build"`). The plugin would otherwise auto-select its
  orchestrator, but it only does so when `default_agent` is unset or points at a
  subagent, so the explicit value wins and a fresh session is plain single-model
  OpenCode. Switch to the team per session with `shift+tab` (cycles
  `build` → `plan` → `orchestrator`).
- The **orchestrator** delegates automatically once selected.
- Delegate explicitly with `@explorer`, `@fixer`, `@oracle`, `@designer`,
  `@council`, `@observer`, `@paladin`, or `@documenter`.
- Deepwork: opt-in — run `/deepwork <task>` when a task warrants the full
  workflow; the orchestrator no longer enters it automatically.
- Skills: `run codemap`, `/reflect`, `work in a worktree`, `clone dependencies`,
  `playwright-cli` (isolated browser automation), and `desktop-use` (local GUI
  automation). Interactive browsing goes through the `browse` MCP extension.
- Swap the whole team's models at runtime with `/preset` (reload to apply).
- Verify delegation with `ping all agents`.

### Browser control with the `browse` extension

The preferred way to work with a browser is the `browse` MCP server, configured
under `mcp.servers.browse` in `opencode.jsonc`. It drives the user's real
Chrome-family browser through the OpenCode Browse extension, so existing logins,
sessions, installed extensions, and open tabs are available, and the user can
watch or take over the tab. It exposes navigation, accessibility snapshots,
clicks, form fills, keyboard and pointer input, scrolling, waits, screenshots,
tab management, and a human `handoff` for logins, 2FA, captchas, and payments.

Use it for interactive browsing, authenticated sites, and anything where the real
session matters. Keep using `playwright-cli` (below) for isolated, scripted UI
tests that should not touch the user's browser.

Prerequisites: install the OpenCode Browse extension in Chrome (or a Chromium
derivative), keep that browser running, and make sure the `browse` CLI is on
`PATH`. The config runs `browse mcp` with `cwd` set to `~` instead of an
absolute path, so it works for any username on any machine and keeps working
when nvm moves the binary to a new Node version. OpenCode starts the MCP server
on demand; `OPENCODE_BROWSER_RUNTIME=auto-update` keeps its browser runtime
current.

### Browser testing with `playwright-cli`

A custom `playwright-cli` skill (tracked at `skills/playwright-cli/SKILL.md`) wraps
the globally installed `@playwright/cli`, letting agents drive a clean, disposable
browser from the shell for reproducible checks. Ownership follows the normal role
split: **`@designer`** drives it for UI/visual verification, **`@fixer`** for
automated test suites, **`@explorer`** for read-only page reconnaissance, and
**`@observer`** analyses the resulting screenshots.
The skill documents the session model (`-s=<session>`), the open → snapshot →
interact → verify workflow, and the full command reference.

### Desktop control with `desktop-use`

A custom `desktop-use` skill (tracked at `skills/desktop-use/`) lets an agent
drive the **local** desktop — the same Wayland/niri screen a human sees — for GUI
apps, game launchers, and native dialogs (browsers still go through `browse` or
`playwright-cli`). It ships `SKILL.md` plus a helper at
`skills/desktop-use/scripts/desktop-use` that wraps `grim` (screenshots),
`ydotool` (pointer/keyboard), and `niri msg` (windows).

The helper encapsulates the two error-prone primitives: pointer movement
(clamp-to-origin + relative move, because `ydotool --absolute` overshoots under
pointer acceleration) and region-scoped cursor detection (a full-screen
`grim -c` diff is corrupted by animated content). The skill documents the closed
loop — screenshot, read the PNG, act, verify — plus the grim/ydotool/niri
gotchas learned from real use.

The primary `build`/`plan` agents and the orchestrator (`skills: ["*"]`) load it
automatically; to let a specialist drive the desktop, add `desktop-use` to that
agent's `skills` list in `oh-my-opencode-slim.json`. Prerequisites are `grim`,
`ydotool` (with `ydotoold` running), `niri`, `imagemagick`, and `jq`; check with
`~/.config/opencode/skills/desktop-use/scripts/desktop-use info`.

### Background subagents

Two environment variables (in the tracked [`zsh`](../zsh) module's `.zshenv`) enable
the orchestrator's parallel background work:

```bash
export OPENCODE_EXPERIMENTAL_BACKGROUND_SUBAGENTS=true  # native V2 async subagent sessions
export OPENCODE_ENABLE_EXA=1                            # built-in Exa web search, no key needed
```

The background OpenCode service reads these at startup, so `opencode service restart`
after adding a new shell. The plugin exposes `task_status`, `task_result`,
`task_message`, `task_cancel`, `task_revive`, and `wait_for_user` to track background
tasks.

### Using a single model instead

- Per session: `build` is already the default (see above); `shift+tab` cycles
  between `build`, `plan`, and the plugin's primary agents.
- One shot: start OpenCode with `OH_MY_OPENCODE_SLIM_DISABLE=1 opencode`.
- Permanently: comment out `"oh-my-opencode-slim"` in the `plugins` array and run
  `opencode service restart`.

### Updating

| Layer | Command |
| :--- | :--- |
| OpenCode | `opencode upgrade` |
| Plugin | Auto-updates by default (`autoUpdate: true`); manual: `opencode plugin check` then `opencode plugin update`. |
| Bundled skills | Registered in-process when the plugin loads; restart OpenCode after a plugin update. |
| Marketplace agents | `npx -y oh-my-opencode-slim@latest marketplace update <id>` for each installed package, then restart OpenCode. |

Apply config changes with `opencode reload`; apply plugin code changes with
`opencode service restart`.

> [!NOTE]
> Prefer hand-editing `opencode.jsonc`. `opencode plugin add/remove` may re-serialize
> the file and **strip its comments**. Use `opencode plugin update` for version bumps.

---

## 📊 6. Live Throughput Meter (opencode-tps-meter)

The [opencode-tps-meter](https://github.com/ChiR24/opencode-tps-meter) plugin renders a
live tokens-per-second readout beside the prompt while the model streams. While tokens
are flowing, the leading figure is the rolling instant rate; once the turn settles it
switches to the session average, so a frozen meter reads as a summary rather than a
stale live value. Final totals always come from the provider-reported token counts, so
they are exact rather than estimated.

It is configured in two places with identical values: inline in the `plugins` array of
`opencode.jsonc` (the commented block documents every option) **and** in the plugin's
own `tps-meter.json` under this directory. The global file is the reliable source: the
plugin reads `~/.config/opencode/tps-meter.json` directly, whereas the inline `options`
may not reach the TUI half on every build. The options produce a compact footer format
with instant/average TPS, total tokens and elapsed time, TPS-based color coding
(red < 10 t/s, yellow 10–50, green > 50), and a 1.5 s rolling window.
`updateIntervalMs` is deliberately left unset — keeping the default value selects the
plugin's fast 8 ms V2 TUI refresh instead of the 50 ms fallback.

`tps-meter.json` must be **strict JSON** (no comments, no trailing commas): the plugin
parses it with `JSON.parse` and silently ignores the whole file on any error.

| Command | Effect |
| :--- | :--- |
| `/tps` | Open the throughput dashboard: per-model mean/best t/s, mean TTFT and step count, backed by a durable ledger. |
| `/tps detail` | Toast with per-session t/s, tokens, generation rate (tool time excluded), TTFT, and title/compaction overhead. |
| `/tps reset` | Clear the durable per-model ledger. |
| `/tps detailed` | Footer detail mode: adds generation rate, TTFT, overhead and an `aborted` marker to the meter line. |
| `/tps hidden` / `/tps compact` | Hide the footer meter / restore the compact line. |

When the active session has subagent children (e.g. the orchestrator's specialists), a
per-subagent throughput breakdown appears in the sidebar automatically.

Inline options win over the plugin's other configuration sources (project
`.opencode/tps-meter.json` < global `~/.config/opencode/tps-meter.json` <
`TPS_METER_*` environment variables < inline `options`). Apply option changes with
`opencode reload`.

> [!NOTE]
> **Color coding does not render on OpenCode 2.0.24+.** The released plugin (v0.4.0)
> resolves its colors from old theme token names (`text.default`, `text.subdued`,
> `text.feedback.*.default`) that V2 no longer exposes, so every branch returns
> `undefined` and the meter falls back to the default (white) foreground — even with
> `enableColorCoding: true` and the thresholds above. The fix is upstream
> [PR #10](https://github.com/ChiR24/opencode-tps-meter/pull/10); until it is merged and
> released, only the text/elapsed options apply. Revisit this section after the next
> `opencode plugin update`.

---

## 🔑 7. Secrets & Environment Variables

No secrets are stored in this repository. `opencode.jsonc` reads the Exa web search
key from the environment using OpenCode's `{env:...}` substitution:

```jsonc
"headers": {
  "x-api-key": "{env:EXA_API_KEY}"
}
```

Export the value in `~/.zshadditions` (untracked, sourced by the
[`zsh`](../zsh) module):

```bash
export EXA_API_KEY="your-exa-api-key"
```

Non-secret OpenCode variables (background subagents, Exa web search) live in the
tracked `zsh/.zshenv` so they travel with the dotfiles — see
[section 5](#-5-multi-agent-setup-oh-my-opencode-slim).

Then open a new shell and restart the OpenCode service so it inherits the variables:

```bash
opencode service restart
```

> [!NOTE]
> The background OpenCode service reads environment variables when it starts. If
> `EXA_API_KEY` is unset, the web search MCP server receives an empty key and will not
> work until the service is restarted from a shell that has it.

---

## 🧩 8. MCP Servers

| Server | Type | Purpose | Secret |
| :--- | :--- | :--- | :--- |
| `context7` | Remote | Up-to-date library / framework documentation | None |
| `grep-app` | Remote | GitHub code search | None |
| `websearch` | Remote (Exa) | Real-time web search | `EXA_API_KEY` |
| `browse` | Local (Node) | Drive the user's real Chrome via the OpenCode Browse extension (see [Browser control](#browser-control-with-the-browse-extension)) | None |
| `gridcraft` | Local (Node) | GridCraft spreadsheets — live GUI workbook or bundled headless engine | None |
| `wordcraft` | Local (Node) | WordCraft documents — live GUI document or bundled headless engine | None |
| `photocraft` | Local (Node) | PhotoCraft images — live GUI window (token-verified) or bundled headless engine | None |

> `gridcraft`, `wordcraft` and `photocraft` are configured with
> `"disabled": true`, so they stay unconnected by default and cost nothing until
> you need them. Enable one by hand — remove its `"disabled"` line in
> `opencode.jsonc` (or toggle it in the client) and restart the service.

### GridCraft

The GridCraft MCP server is tracked in `gridcraft-mcp/` and is fully
self-contained: there are no helper scripts in `~/.local/bin`. It requires the
GridCraft AppImage (default `~/AppImages/gridcraft.appimage`). The launcher
extracts the bundled `gridcraft-cli` to `~/.cache/gridcraft-mcp/` on first use
(the cache records the AppImage's size and mtime and refreshes automatically
when either changes) and proxies the MCP protocol to it, so the tool surface
always matches the installed app (22 tools in GridCraft 0.20.0, including
`list_windows`, plus the `gridcraft://` resources):

- If GridCraft is running with its token-authenticated control channel
  (`gridcraft.appimage --control 7979`), the CLI's `--connect` mode operates
  on the live GUI workbook. The launcher first verifies the listener with the
  CLI's authenticated `send <port> document.inspect` probe, so a WordCraft
  listener on the same default port falls back to headless instead of
  breaking the session. The CLI reads the control token itself (the app's
  `$XDG_RUNTIME_DIR/gridcraft/control-<port>.token`, or
  `GRIDCRAFT_CONTROL_TOKEN`).
- Otherwise the headless engine runs in-process.

On top of the bundled surface the launcher adds `gridcraft_status` and
requires a `search` string on `list_commands`, so the full ~124 KB catalogue
(391 commands) is only returned when explicitly requested with
`{"search": ""}`. `tools.json` mirrors the bundled surface for review only
(the launcher never reads it). Note that GridCraft's CLI has no read/write
root confinement flags: the headless engine can open and save any path the
user can — see the module README's security note.

| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `GRIDCRAFT_PORT` | `7979` | Control-channel port |
| `GRIDCRAFT_APPIMAGE` | `~/AppImages/gridcraft.appimage` | AppImage location (`~/` expands) |
| `GRIDCRAFT_CLI` | extracted cache | Use an explicit `gridcraft-cli` binary (`~/` expands) |
| `GRIDCRAFT_MODE` | auto | Force `direct` or `headless` |
| `GRIDCRAFT_CONTROL_TOKEN` | unset | Control token for `--connect` (usually read from the app's token file) |
| `GRIDCRAFT_IN` | unset | Headless start-up workbook file |
| `GRIDCRAFT_SAMPLE` | unset | Headless start-up sample (`budget`, `sales`, `grades`) |

After changing the config, run `opencode reload` (or restart the service) so the
new command is picked up.

### WordCraft

The WordCraft MCP server is tracked in `wordcraft-mcp/` and follows the same
self-contained pattern. It requires the WordCraft AppImage (default
`~/AppImages/wordcraft.appimage`) and no helper scripts. The launcher extracts
`wordcraft-cli` from the AppImage to `~/.cache/wordcraft-mcp/` on first use
(the cache records the AppImage's size and mtime and refreshes automatically
when either changes) and always passes the read/write roots: since WordCraft
0.20 the CLI finds the open WordCraft window on every call while AI agents are
on in the app, otherwise it runs a headless session confined to those roots.
`WORDCRAFT_MODE=headless` forces the headless session; `direct` is kept as a
legacy alias for `auto`.

The bundled CLI owns the MCP surface (19 tools in WordCraft 0.20.2 plus the
`wordcraft://document` and `wordcraft://commands` resources), so tool names
and result shapes match the installed app. `list_commands` needs no
launcher-side filtering any more — 0.20.2 applies its `query` itself (the
instructions note that the unfiltered catalogue is ~179 KB). The launcher
adds `wordcraft_status` (app state, routing, effective roots, paths).
`tools.json` mirrors the bundled surface for review only (the launcher never
reads it). The old `--connect` bridge and `WORDCRAFT_PORT` are deprecated and
ignored by wordcraft-cli >= 0.20 — WordCraft no longer uses a control port, so
it no longer collides with GridCraft's `7979`.

| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `WORDCRAFT_APPIMAGE` | `~/AppImages/wordcraft.appimage` | AppImage location (`~/` expands) |
| `WORDCRAFT_CLI` | extracted cache | Use an explicit `wordcraft-cli` binary (`~/` expands) |
| `WORDCRAFT_MODE` | auto | `auto`/`direct` (CLI routing) or `headless` |
| `WORDCRAFT_READ_ROOT` | `$HOME` | Headless read confinement — exactly one folder |
| `WORDCRAFT_WRITE_ROOT` | `$HOME` | Headless write confinement — exactly one folder |
| `WORDCRAFT_WHEN_CLOSED` | app setting | `launch`, `headless` or `error` while the app is closed |
| `WORDCRAFT_AUTHOR` | unset | Optional author name for tracked changes and comments |

Unlike PhotoCraft, wordcraft-cli accepts exactly one read root and one write
root (repeated flags are an upstream error), so a `:`-separated list is
refused at startup with an explanatory message.

### PhotoCraft

The PhotoCraft MCP server is tracked in `photocraft-mcp/` and follows the same
self-contained pattern. It requires the PhotoCraft AppImage (default
`~/AppImages/photocraft.appimage`) and no helper scripts.

PhotoCraft authenticates its control channel with a 64-hex token, so the
launcher is stricter than the other two: it identifies a listener with the
`auth.challenge` handshake and only bridges when a token is also available
(`PHOTOCRAFT_CONTROL_TOKEN`, `PHOTOCRAFT_CONTROL_TOKEN_FILE`, or the connection
record written by `photocraft_launch`) — and only when that token is exactly
64 hex digits, so an empty or stale token file counts as no credentials
instead of failing the handshake obscurely. Otherwise it extracts
`photocraft-cli` to `~/.cache/photocraft-mcp/` on first use (cache keyed by
the AppImage's size and mtime) and runs headless. Default port `7982` avoids
`7979`.

The bundled CLI owns the MCP surface (21 tools headless, 22 in bridge mode plus
the `photocraft://document` and `photocraft://commands` resources), so tool names
and result shapes match PhotoCraft 0.24.4. The launcher adds `photocraft_status`,
`photocraft_launch` and `photocraft_quit`, and defaults `command_list` to its
compact rows (the full ~1,000-command catalogue is ~350 KB).

| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `PHOTOCRAFT_APPIMAGE` | `~/AppImages/photocraft.appimage` | AppImage location |
| `PHOTOCRAFT_CLI` | extracted cache | Use an explicit `photocraft-cli` binary |
| `PHOTOCRAFT_MODE` | auto | Force `auto`, `bridge` or `headless` |
| `PHOTOCRAFT_PORT` | `7982` | Control-channel port |
| `PHOTOCRAFT_CONTROL_TOKEN` | unset | Control token (64 hex digits) |
| `PHOTOCRAFT_CONTROL_TOKEN_FILE` | launch record or cache token file | Token file |
| `PHOTOCRAFT_READ_ROOT` | `$HOME` | Headless read roots (`:` separates several) |
| `PHOTOCRAFT_WRITE_ROOT` | `$HOME` | Headless write roots (`:` separates several) |
| `PHOTOCRAFT_WAIT_MS` | `30000` | `photocraft_launch` readiness timeout |
| `PHOTOCRAFT_CONFIG_DIR` | `~/.config/photocraft` | App settings directory |

`photocraft_launch` starts the app with a control channel and records the
connection, but a session that started headless stays headless; restart the MCP
server to drive the live window. Local lifecycle tools never block other
requests: passthrough forwarding is unqueued, so a slow launch wait cannot
stall concurrent tool calls.

Each MCP launcher ships a headless `smoke.mjs` (minimal handshake plus
read-only calls, never touching the GUI) — run it after upgrading an AppImage:
`node ~/.config/opencode/<app>-mcp/smoke.mjs`.

---

## 🔗 Related Modules

- [`zsh`](../zsh) — provides `~/.zshenv` (OpenCode background-subagent variables) and
  `~/.zshadditions` (the untracked shell environment used to export `EXA_API_KEY`).
- [`.github`](../.github) — CI syntax-checks the MCP `server.mjs` files with
  `node --check` (see [CI.md](../.github/CI.md)); code scanning is not enabled for
  JavaScript/TypeScript because CodeQL skips the hidden `.config` directory.

---

## 🔧 9. Editor Schema Warnings (Neovim)

Some editors report that V2 fields such as `agents`, `media`, `compaction`,
`watcher`, or `tool_output` are "not allowed", or that `compaction.keep` /
`compaction.buffer` are unknown. This is a **false positive**, not a configuration error:

- The `$schema` points at <https://opencode.ai/config.json>, which still describes the
  **v1** configuration shape, so newer v2 fields are not in it yet.
- OpenCode itself (v2) accepts and uses all of them — verify with
  `opencode debug config`, which prints the loaded configuration with no warnings.

Leaving `$schema` in place keeps completion and validation for the fields that *are*
described, so this is only cosmetic noise in the editor.

---

## 📈 10. Usage Sidebar

The usage panel is a **standalone TUI-only plugin**, published on npm as
[`opencode-session-usage`](https://www.npmjs.com/package/opencode-session-usage);
its source and release process live in the
[GitHub repository](https://github.com/Chromiell/opencode-session-usage).
`cli.json` installs the published package:

```json
{
  "plugins": ["opencode-session-usage"]
}
```

`cli.json` is the correct place for a TUI-only plugin: OpenCode's `opencode.jsonc`
plugin list is for server plugins or packages that ship both parts. OpenCode
resolves and installs the package from npm on first load.

The panel shows a whole-session total (reported cost when available, catalog-price
fallback for subscriptions) plus the OpenCode Go/Console
rolling, weekly and monthly meters. Its options live in the tracked
`usage-sidebar.json` next to `cli.json`:

```json
{
  "refreshMs": 120000,
  "position": "top",
  "compact": false,
  "title": "Usage",
  "showEstimate": true,
  "showMeters": true,
  "showBars": true,
  "barWidth": 22,
  "showReset": true,
  "warnAt": 70,
  "criticalAt": 90
}
```

The file is watched and display changes apply immediately; `position` is read at
plugin load and needs `/reload`. `position: "top"` places the panel between the
built-in Context and MCP sections by claiming the built-in Limit slot (empty on
Go-only setups, replaced if Console budgets are in use). `position: "bottom"` uses
the footer, which only has room for one row before the prompt area, so it pairs
with `"compact": true`.

Go meters require an **OpenCode Console account connected through OAuth** (not just a
service-account API key), because the usage endpoint resolves the workspace from the
OAuth credential's `metadata.orgID`. See the project README for the full setup,
troubleshooting, cost and ToS notes.

---

## 🎓 11. Academic Research Workspace

A lightweight, plugin-free research workflow lives in `skills/academic-research/` with
two global commands in `commands/`. It turns a topic into a plain-Markdown workspace in
the active project — no database, embeddings, or background service — and keeps
references, notes, and citations verifiable.

| Command | What it does |
| :--- | :--- |
| `/research <topic>` | Creates or continues `research/<slug>/` and fills `brief.md`, `sources.md`, `references.bib`, `notes.md`, and `outline.md`. Stops before drafting unless asked. |
| `/paper <topic>` | Runs the full workflow and writes `paper.md` in Pandoc Markdown with `[@key]` citations, then runs the citation audit. |

Both accept an optional depth word (`quick`, `standard`, `deep`) and an optional
leading workspace path; the default depth is `standard`. The `academic-research` skill
is also discoverable without commands when you ask to research a topic, build a
bibliography, or write a cited paper.

Workspace layout:

```text
research/<slug>/
├── brief.md           # question, scope, audience, depth, assumptions, status
├── sources.md         # annotated sources; each ## @key heading defines a citation key
├── references.bib     # BibTeX entries matching the same keys
├── notes.md           # claim-to-evidence notes citing [@key]
├── outline.md         # section plan mapped to source keys
└── paper.md           # Pandoc Markdown draft with [@key] citations
```

Starters live in `skills/academic-research/templates/`; the skill's
`references/workspace-format.md` documents the exact formats, and
`references/source-quality.md` covers source vetting and search angles.

The stdlib-only audit script checks that every source key exists in `sources.md` and
`references.bib`, required BibTeX fields and placeholders, unresolved citations across
the workspace, and uncited bibliography entries:

```bash
python3 ~/.config/opencode/skills/academic-research/scripts/check-citations.py research/<slug>
```

Render the paper with Pandoc (generates the reference list from `references.bib`):

```bash
cd research/<slug>
pandoc paper.md --citeproc -o paper.pdf
```

Files are plain Markdown/BibTeX, so workspaces can be versioned with Git, edited by
hand, or opened in any editor; the workflow needs no install step beyond stowing this
module. OpenCode discovers the tracked skill and commands automatically and reloads
them on save.
