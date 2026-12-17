# Continuous Integration

GitHub Actions workflows that lint and sanity-check this repository on every push
to `main`, on every pull request, and on demand via **Run workflow**.

> [!NOTE]
> This file is intentionally **not** named `README.md`. GitHub prefers
> `.github/README.md` over the root `README.md` when choosing what to render on the
> repository home page, which would hide the main project README. Keeping the
> filename `CI.md` avoids that override.

---

## 📦 Required Tools

Nothing needs to be installed on the runner beyond the stock `ubuntu-latest`
image. Most linters run through their official marketplace action, pinned to a
full commit SHA, and Dependabot keeps those pins current (see
[`dependabot.yml`](./dependabot.yml)). GNU Stow, ShellCheck and zsh come from
`apt`, Node.js comes from the runner image, and `shfmt`, `actionlint`, `yamllint`
and `markdownlint-cli2` are installed in run steps at pinned versions (see
**Supply-chain & Version Pinning** below).

| Tool | Job | Purpose |
| :--- | :--- | :--- |
| [ShellCheck](https://www.shellcheck.net/) | `shellcheck` | Lint every tracked shell script (shebang-based discovery). |
| [shfmt](https://github.com/mvdan/sh) | `shfmt` | Enforce 4-space formatting of every tracked shell script. |
| [actionlint](https://github.com/rhysd/actionlint) | `actionlint` | Statically check the workflow files (syntax, expressions, inline shell). |
| [zsh](https://www.zsh.org/) | `zsh` | Parse every zsh config with `zsh -n` (syntax only). |
| [Node.js](https://nodejs.org/) | `javascript` | Parse every tracked JS file with `node --check` (syntax only). |
| [gitleaks](https://github.com/gitleaks/gitleaks) | `secrets` | Fail if a secret is committed (config: `linters/.gitleaks.toml`). |
| [typos](https://github.com/crate-ci/typos) | `spelling` | Spell-check documentation and comments (config: `linters/typos.toml`). |
| [lychee](https://github.com/lycheeverse/lychee) | `links` | Validate relative Markdown links and anchors (offline). |
| [markdownlint](https://github.com/DavidAnson/markdownlint-cli2) | `markdown` | Check Markdown style (config: `linters/.markdownlint-cli2.yaml`). |
| [StyLua](https://github.com/JohnnyMorganz/StyLua) | `lua` | Check Lua formatting (config: `neovim/.config/nvim/stylua.toml`). |
| [Ruff](https://docs.astral.sh/ruff/) | `python` | Lint the Python scripts in `pythonScripts` (config: `linters/ruff.toml`). |
| [yamllint](https://github.com/adrienverge/yamllint) | `yaml` | Check YAML style (config: `linters/yamllint.yml`). |
| [GNU Stow](https://www.gnu.org/software/stow/) | `stow` | Stow every package into a throwaway `$HOME` and verify the layout. |

---

## 🧩 Dotfiles Module Dependencies

| Module | Dependency Type | Description |
| :--- | :--- | :--- |
| [`scripts`](../scripts) | Linting target | Shell scripts are checked by ShellCheck and shfmt. |
| [`zsh`](../zsh) | Linting target | Every zsh file is parsed by `zsh -n`. |
| [`neovim`](../neovim) | Linting target | Lua files are checked by StyLua. |
| [`pythonScripts`](../pythonScripts) | Linting target | Python files are checked by Ruff. |
| [`opencode`](../opencode) | Linting target | The GridCraft, WordCraft and PhotoCraft `server.mjs` and `smoke.mjs` files are syntax-checked by `node --check`. |
| [`.github`](./workflows) | Linting target | Workflow files are validated by actionlint. |
| all modules | Linting target | Tracked YAML is checked by yamllint and tracked Markdown by markdownlint. |
| all modules | Layout check | The `stow` job stows every package into a temporary `$HOME` and asserts the resulting symlinks resolve back into the checkout. |

---

## 📂 Structure

- `workflows/ci.yml`: the CI workflow. Jobs: `shellcheck`, `shfmt`, `actionlint`,
  `zsh`, `secrets`, `spelling`, `links`, `markdown`, `lua`, `python`, `yaml`,
  `javascript`, `stow`, and `notify` (run-status alerts).
- `dependabot.yml`: weekly Dependabot updates for the GitHub Actions used by
  `ci.yml` (each pinned by commit SHA).
- `linters/`: tool configuration consumed by the workflow — `linters/typos.toml`
  (spell-check allow-list), `linters/ruff.toml` (Python lint rules),
  `linters/yamllint.yml` (YAML style), `linters/.markdownlint-cli2.yaml`
  (Markdown style) and `linters/.gitleaks.toml` (secret-scan allow-list). These
  live here rather than at the repository root to keep the top level uncluttered,
  and are read explicitly with each tool's `--config` flag or, for gitleaks, the
  `GITLEAKS_CONFIG` environment variable.

---

## 🔒 Supply-chain & Version Pinning

- The repository is checked out with [`actions/checkout`](https://github.com/actions/checkout)
  pinned to a commit SHA, not a floating tag.
- Every linter action (`gitleaks-action`, `crate-ci/typos`, `lychee-action`,
  `stylua-action`, `ruff-action`) is likewise pinned to a full commit SHA, so a
  moved or deleted tag cannot change what runs.
- Tools installed in run steps are pinned to an exact version rather than a
  floating range or `latest`: `shfmt` 3.14.1, `actionlint` 1.7.12, `yamllint`
  1.38.0 and `markdownlint-cli2` 0.23.3. ShellCheck and zsh come from `apt`, and
  Node.js is preinstalled on the runner, so all three track the runner image.
- [Dependabot](./dependabot.yml) opens a weekly PR whenever one of those pinned
  SHAs moves — that is how the tools are kept up to date.
- The workflow only requests `contents: read`. The `secrets` job additionally
  requests `pull-requests: read`, which `gitleaks-action` uses.

### Updating a tool

Merge the corresponding Dependabot PR. The tool version follows the action:
`lychee-action` bundles its own lychee release, and `stylua-action` is configured
with `version: latest` so StyLua tracks its latest release while Dependabot tracks
the action itself. The run-step tools (`shfmt`, `actionlint`, `yamllint`,
`markdownlint-cli2`) are bumped by editing their pinned version in
`workflows/ci.yml`; ShellCheck and zsh track the runner image through `apt`, and
Node.js comes from the runner image.

---

## 🛡️ Code Scanning (CodeQL)

Code scanning runs through **default setup**, not a workflow in this repository,
so it is configured in *Settings → Security and quality → Advanced Security* and
does not appear in `ci.yml`. It analyzes **Python** and **GitHub Actions** only.

JavaScript/TypeScript is intentionally **not** enabled. GitHub's language
detection added it when the MCP servers landed, but CodeQL's JavaScript extractor
skips dot-directories and the repository's only JavaScript lives under
`opencode/.config/opencode/` — a path Stow requires. The language therefore
produced `No JavaScript/TypeScript code found` and a permanently failing
configuration with zero alerts. The `javascript` CI job covers those files with
`node --check` instead, which needs no source-tree changes.

Re-enabling it would require advanced setup with an explicit `paths` entry for
the hidden directory; keep it disabled unless the JavaScript moves out of a
dot-directory.

---

## 🔔 Notifications

A `notify` job reports the outcome of **every completed run** — pass or fail — to a
Discord or Slack incoming webhook. It gates on `if: !cancelled()`, so runs superseded
by a newer push stay silent, but otherwise both successful and failed runs are
announced. The message is laid out in blocks separated by blank lines: a bold
title, the triggering commit subject in italics (the pull-request title for
PRs; omitted for manual runs without one), every job with a status icon —
✅ pass, ❌ fail, plus marks for other states — and finally a link to the run.

### Setup

1. Create an incoming webhook — Discord: *Server Settings → Integrations → Webhooks*;
   Slack: *Apps → Incoming Webhooks*.
2. Add its URL as a repository secret named **`CI_WEBHOOK_URL`**
   (*Settings → Secrets and variables → Actions → New repository secret*). The URL is
   never stored in the repository.
3. Nothing else to configure — the job detects Slack (`hooks.slack.com`) and otherwise
   uses the Discord payload format.

The webhook is optional: with no secret set (for example, on pull requests from forks,
which never receive secrets) the step is skipped, so CI still runs untouched.

Workflows triggered by Dependabot on `pull_request` only receive Dependabot
secrets, never regular Actions secrets, so `CI_WEBHOOK_URL` is also skipped on
Dependabot pull requests unless you add it again under
*Settings → Secrets and variables → Dependabot*. The `opencode-review` workflow
avoids this restriction by triggering on `workflow_run` after Pipeline completes,
where normal Actions secrets are available.

### Testing a failure

The workflow also has a manual **Run workflow** trigger (Actions → *Pipeline* →
**Run workflow**) with a **simulate_failure** checkbox. Tick it to make the
`shellcheck` job fail on purpose and confirm the failure notification arrives; run
again unticked to see the pass message. The forced failure only applies to manual
runs — normal pushes and pull requests are unaffected.

---

## 🤖 OpenCode Workflows

Two workflows run OpenCode (`opencode run --standalone`, pinned CLI) in
GitHub Actions. Both are inert until the `OPENCODE_API_KEY` secret (an
OpenCode Go key for *this* repository) is set, and both default to the
`opencode-go/deepseek-v4.1-flash` model, overridable with the
`OPENCODE_MODEL` repository variable.

- **`opencode-review.yml`** reviews pull requests and posts the verdict
  as a comment. Automatic runs happen only for Dependabot PRs (which
  here only bump the Actions pins in this directory's workflows) and
  are triggered via `workflow_run` after Pipeline completes, because
  Dependabot-triggered `pull_request` workflows cannot read regular
  Actions secrets. The repository owner can also trigger a review on
  any PR by commenting `@opencode ...` on it — the comment text becomes
  a review-focus instruction — or manually via **Run workflow**. A
  separate, deterministic job then auto-merges only when the verdict is
  approve, the author is `dependabot[bot]`, the bump is patch/minor
  (patch only for 0.x), and every status check passes. Doubtful PRs are
  labelled `needs-human-input` and never merged. The review job itself
  holds a read-only token and never checks out or executes PR code: it
  fetches the diff and metadata via the API, and runs OpenCode with a
  locked-down agent that can only read the scratch workspace and write
  the two review files (no shell, web, subagents, or external paths).
- **`opencode-issue.yml`** implements owner-authored issues. Only
  issues opened by the repository owner whose title or body contains
  `@opencode` trigger it (manual re-runs via **Run workflow** with an
  issue number are also possible); everyone else's issues spend no AI
  credits. The OpenCode agent runs with no shell, no network, and no
  GitHub token: it only reads and edits the workspace and records its
  result under `opencode-result/`. A separate deterministic step
  validates that result, rejects anything touching
  `.github/workflows/` or `.github/dependabot.yml` before pushing, then
  commits to an `opencode/issue-<number>-<slug>` branch, opens a pull
  request for human review (CI runs the checks), and comments on the
  issue. It never merges. Ambiguous or unsafe requests produce a
  clarifying question comment instead of a branch.

An optional `MERGE_TOKEN` secret (fine-grained PAT with contents,
pull-requests, and issues write on this repository) makes branches and
PRs created by these workflows trigger the usual CI/review runs; with
the default `GITHUB_TOKEN` they do not start follow-up workflows.

---

## 🚀 Running the Checks Locally

Each check can be reproduced locally; the commands mirror the workflow steps:

```bash
# ShellCheck (shebang-based discovery, identical to CI)
git grep -lzI -E '^#!.*(bash|/sh)\b' | xargs -0 shellcheck --severity=warning

# shfmt — shell formatting is 4-space
git grep -lzI -E '^#!.*(bash|/sh)\b' | xargs -0 shfmt -d -i 4

# actionlint (validates the workflow files)
actionlint

# zsh syntax
git ls-files '*.zsh' '*.zshenv' '*.zshrc' '*.zprofile' | xargs -r zsh -n

# JavaScript syntax (node --check accepts one file per invocation)
git ls-files '*.js' '*.mjs' '*.cjs' | xargs -r -n1 node --check

# Spelling, links, Markdown, YAML, Lua formatting, Python
typos --config .github/linters/typos.toml
lychee --offline --no-progress --include-fragments '**/*.md'
git ls-files '*.md' | xargs -r markdownlint-cli2 --config .github/linters/.markdownlint-cli2.yaml
git ls-files '*.yml' '*.yaml' | xargs -r yamllint --config-file .github/linters/yamllint.yml
stylua --check neovim/.config/nvim/lua
ruff check --config .github/linters/ruff.toml .

# Stow layout sanity check
fake_home="$(mktemp -d)"
mkdir -p "$fake_home/.local/bin" "$fake_home/Documents" "$fake_home/Projects"
bash -c "shopt -u dotglob; stow -t '$fake_home' */"
```

> **Ruff cache.** Running `ruff` locally writes a self-ignoring `.ruff_cache/`
> directory. Pass `--no-cache` (or set `RUFF_CACHE_DIR`) to keep it off the root.

> **Offline link checking.** `lychee` runs with `--offline`, so it validates
> relative links and anchors only. This keeps CI deterministic and immune to
> third-party sites being slow or down; external links are not fetched.
