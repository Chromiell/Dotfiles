# PhotoCraft MCP

Self-contained MCP server for [PhotoCraft](https://getartcraft.com/apps/photocraft)
image editing (0.24.4). It needs only Node.js and the PhotoCraft AppImage; there
are no helper scripts in `~/.local/bin`.

The launcher extracts the `photocraft-cli` bundled inside the AppImage and hands
the MCP protocol to it, so tools, result shapes and resources are exactly the
ones shipped with the installed PhotoCraft. The only changes on top of the
bundled surface are three lifecycle tools, a compact default for
`command_list`, and a short note in the server instructions.

## Backends

| Condition | Backend |
| :--- | :--- |
| A verified PhotoCraft control channel and its token are available | Bridge — `photocraft-cli` drives the live GUI window |
| Otherwise | Headless — extracts `photocraft-cli` to `~/.cache/photocraft-mcp/` and runs its engine in-process |

PhotoCraft authenticates its control channel with a 64-hex token and an
`auth.challenge` handshake, so this server is stricter than the GridCraft and
WordCraft launchers: a listener is only used when it answers
`auth.challenge`/`serverNonce` (proof it is PhotoCraft, not another app on the
same port) **and** a token is available.

Start the app for agents with an explicit control channel:

```bash
~/AppImages/photocraft.appimage --control 7982 \
  --control-token-file ~/.cache/photocraft-mcp/control-token \
  --automation-read-root "$HOME" --automation-write-root "$HOME"
```

The app fills the token file when it is missing (mode `600`). The launcher finds
that path by itself, so no extra environment is needed. Port `7982` avoids
`7979`, which GridCraft and WordCraft use by default.

`photocraft_launch` does all of the above for you: it picks the port, writes the
token file location, records `~/.cache/photocraft-mcp/connection.json`, and waits
for the control server before returning.

The first headless run extracts the CLI (about 133 MB). The cache records the
AppImage's size and modification time in `photocraft-cli.meta.json` and is
refreshed automatically when either changes.

## Tools

The bundled CLI owns the MCP surface:

- **21 tools** headless: `doc_new`, `doc_open`, `doc_save`, `doc_export`,
  `doc_export_layers`, `doc_export_data_sets`, `doc_import_data_sets`,
  `doc_inspect`, `doc_select`, `doc_close`, `doc_place`,
  `doc_replace_smart_object`, `doc_render_preview`, `render_preview`,
  `command_run`, `command_batch`, `command_list`, `jobs_list`, `jobs_cancel`,
  `session_list`, `agent_folders`.
- **22 tools** in bridge mode: the same list minus the headless-only file tools,
  plus `control_call`, `ui_inspect`, `ui_pointer`, `ui_screenshot`,
  `ui_menu_invoke` and `ui_set`.
- The `photocraft://document` and `photocraft://commands` resources, and PNG
  image content from the preview tools, pass through untouched.

The launcher adds three tools:

| Tool | Purpose |
| :--- | :--- |
| `photocraft_status` | Whether the app is running, which backend is active, the control port/token file, agent folders, AppImage and CLI paths, and the app's agent settings |
| `photocraft_launch` | Start the AppImage with a control channel and agent folders, optionally opening files; waits until the server answers |
| `photocraft_quit` | Ask the running app to quit through its control channel (save first — this is destructive) |

It also defaults `command_list` to `compact: true` when neither `id` nor
`compact` is given. The full catalogue is about 1,000 commands and returns
~350 KB; compact rows are ~76 KB. Pass `compact: false` or an `id` explicitly
when full parameter docs are needed.

After `photocraft_launch` succeeds while this server runs headless, the session
stays headless. Restart the MCP server (`opencode service restart`, or reconnect
the server in the client) to drive the live window.

`tools.json` mirrors the 21-tool headless surface of PhotoCraft 0.24.4 for
review. The live list always comes from the bundled CLI, so upgrades do not need
it; refresh it to diff the surface after an update:

```bash
cd ~/.dotfiles/opencode/.config/opencode/photocraft-mcp
CLI=~/.cache/photocraft-mcp/photocraft-cli

( printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"schema-refresh","version":"1"}}}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}'; sleep 3 ) |
  "$CLI" mcp --headless 2>/dev/null |
  node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const m=s.trim().split("\n").map(JSON.parse).find(x=>x.id===2);process.stdout.write(JSON.stringify(m.result.tools,null,2)+"\n")})' \
  > tools.json
```

The trailing `sleep 3` keeps stdin open; closing it immediately can truncate the
`tools/list` response.

## Headless smoke test

`smoke.mjs` spawns the launcher in forced headless mode (it never touches the
GUI), runs a minimal handshake plus read-only calls — including the
`command_list` compact default and a non-spawning `photocraft_launch`
rejection — and exits non-zero on failure:

```bash
node ~/.config/opencode/photocraft-mcp/smoke.mjs
```

Run it after upgrading the PhotoCraft AppImage.

## Configuration

| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `PHOTOCRAFT_APPIMAGE` | `~/AppImages/photocraft.appimage` | AppImage location |
| `PHOTOCRAFT_CLI` | extracted cache | Use an explicit `photocraft-cli` binary |
| `PHOTOCRAFT_MODE` | auto | Force `auto`, `bridge` or `headless` |
| `PHOTOCRAFT_PORT` | `7982` | Control-channel port |
| `PHOTOCRAFT_CONTROL_TOKEN` | unset | Control token (64 hex digits) |
| `PHOTOCRAFT_CONTROL_TOKEN_FILE` | connection record, then `~/.cache/photocraft-mcp/control-token[-<port>]` | Token file |
| `PHOTOCRAFT_READ_ROOT` | `$HOME` | Headless read roots (`:` separates several) |
| `PHOTOCRAFT_WRITE_ROOT` | `$HOME` | Headless write roots (`:` separates several) |
| `PHOTOCRAFT_WAIT_MS` | `30000` | Default `photocraft_launch` readiness timeout |
| `PHOTOCRAFT_CONFIG_DIR` | `~/.config/photocraft` | App settings directory (for `photocraft_status`) |

Credentials are tried in this order: `PHOTOCRAFT_CONTROL_TOKEN`, then
`PHOTOCRAFT_CONTROL_TOKEN_FILE`, then the launch record, then the default cache
paths. A token only counts when it is exactly 64 hex digits — an empty or
stale token file is treated as no credentials (with a log line for a malformed
env token) instead of failing the bridge handshake obscurely. In `bridge`
mode a missing channel is a startup error; in `auto` the server falls back to
headless.

In headless mode, file paths are confined to the read and write roots; a path
outside them is refused. In bridge mode the app's own folders apply (set at
launch), and `agent_folders` reports them.

## OpenCode

OpenCode launches it from `opencode.jsonc`. It is registered with
`"disabled": true`, so it stays unconnected until you remove that line (or
enable it in the client) and restart the service:

```jsonc
"photocraft": {
    "type": "local",
    "disabled": true,
    "command": [
        "node",
        "{env:HOME}/.config/opencode/photocraft-mcp/server.mjs",
    ],
},
```
