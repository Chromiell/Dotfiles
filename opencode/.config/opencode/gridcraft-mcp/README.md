# GridCraft MCP

Self-contained MCP server for [GridCraft](https://gridcraft.ai) spreadsheets.
It needs only Node.js and the GridCraft AppImage; there are no helper scripts
in `~/.local/bin`.

The launcher extracts the `gridcraft-cli` bundled inside the AppImage and hands
the MCP protocol to it (headless, or `--connect` to the live GUI), so tools,
result shapes and resources are exactly the ones shipped with the installed
GridCraft. On top of the bundled surface it adds a `gridcraft_status` tool and
a guard that keeps `list_commands` from returning the full ~124 KB catalogue
unless a `search` string is given.

## Backends

| Condition | Backend |
| :--- | :--- |
| GridCraft is listening on `127.0.0.1:7979` with a usable control token | Direct — the bundled CLI's `--connect` mode operates on the live GUI workbook |
| Port closed, no token, or the listener is another app | Headless — extracts `gridcraft-cli` to `~/.cache/gridcraft-mcp/` and runs its MCP engine |

Since GridCraft 0.20 the control channel is token-authenticated: the app
writes its token to `$XDG_RUNTIME_DIR/gridcraft/control-<port>.token`, and
`gridcraft-cli` reads it itself (or from `GRIDCRAFT_CONTROL_TOKEN`); tokens
are only sent to loopback. Before bridging, the launcher confirms the
listener really is GridCraft by running the CLI's authenticated
`gridcraft-cli send <port> document.inspect` probe — so a WordCraft listener
on the same default port `7979` correctly falls back to headless instead of
killing the session.

Start GridCraft with its control channel enabled to use the live workbook:

```bash
~/AppImages/gridcraft.appimage --control 7979
```

The first headless run extracts the bundled CLI (about 23 MB). The cache
records the AppImage's size and modification time in
`gridcraft-cli.meta.json` and is refreshed automatically when either changes.

## Tools

The bundled CLI owns the MCP surface — 22 tools in GridCraft 0.20.0
(including `list_windows` for multi-window workbooks) plus the
`gridcraft://workbook`, `gridcraft://commands` and `gridcraft://functions`
resources. The launcher adds `gridcraft_status` (whether the app is running,
which backend is active, control port and token availability, AppImage and
CLI paths) and requires a `search` string on `list_commands` (pass
`{"search": ""}` only when the full catalogue is genuinely needed).

`tools.json` mirrors the 22 tools of GridCraft 0.20.0 **for review only** —
the launcher never reads it; the live list always comes from the bundled CLI.
Regenerate it after an upgrade to diff the surface:

```bash
cd ~/.dotfiles/opencode/.config/opencode/gridcraft-mcp
CLI=~/.cache/gridcraft-mcp/gridcraft-cli

printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"schema-refresh","version":"1"}}}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}' |
  "$CLI" mcp 2>/dev/null |
  node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const m=s.trim().split("\n").map(JSON.parse).find(x=>x.id===2);process.stdout.write(JSON.stringify(m.result.tools,null,2)+"\n")})' \
  > tools.json
```

## Headless smoke test

`smoke.mjs` spawns the launcher headlessly (it never touches the GUI), runs a
minimal handshake plus read-only calls — including the `list_commands`
guard — and exits non-zero on failure:

```bash
node ~/.config/opencode/gridcraft-mcp/smoke.mjs
```

Run it after upgrading the GridCraft AppImage.

## Configuration

| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `GRIDCRAFT_PORT` | `7979` | Control-channel port |
| `GRIDCRAFT_APPIMAGE` | `~/AppImages/gridcraft.appimage` | AppImage location (`~/` expands) |
| `GRIDCRAFT_CLI` | extracted cache | Use an explicit `gridcraft-cli` binary (`~/` expands) |
| `GRIDCRAFT_MODE` | auto | Force `direct` or `headless` |
| `GRIDCRAFT_CONTROL_TOKEN` | unset | Control token for `--connect` (usually unnecessary: the CLI reads the app's token file) |
| `GRIDCRAFT_IN` | unset | Headless start-up workbook file |
| `GRIDCRAFT_SAMPLE` | unset | Headless start-up sample (`budget`, `sales`, `grades`) |

`GRIDCRAFT_TIMEOUT` from the previous hand-rolled client is gone; the bundled
CLI owns control-request behaviour now.

## Security note

GridCraft's CLI offers no read/write-root confinement flags: the headless
engine can open and save any path the user can. The direct channel is
protected by the app's loopback-only token. The server is registered
`"disabled": true`, so it costs nothing until enabled by hand.

OpenCode launches it from `opencode.jsonc`:

```jsonc
"gridcraft": {
    "type": "local",
    "disabled": true,
    "command": [
        "node",
        "{env:HOME}/.config/opencode/gridcraft-mcp/server.mjs",
    ],
},
```
