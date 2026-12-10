# WordCraft MCP

Self-contained MCP server for [WordCraft](https://getartcraft.com/apps/wordcraft)
documents. It needs only Node.js and the WordCraft AppImage; there are no helper
scripts in `~/.local/bin`.

The launcher extracts the `wordcraft-cli` bundled inside the AppImage and hands
the MCP protocol to it, so tools, result shapes and resources are exactly the
ones shipped with the installed WordCraft. On top of the bundled surface it
adds a `wordcraft_status` tool.

## Backends

Since WordCraft 0.20 the CLI routes calls itself: plain `wordcraft-cli mcp`
with read/write roots finds the open WordCraft window on every call while AI
agents are on in the app (ArtCraft Launcher › Settings › AI agents),
otherwise it runs a headless session confined to those roots. The launcher
therefore always passes the roots and leaves routing to the CLI:

| `WORDCRAFT_MODE` | Backend |
| :--- | :--- |
| `auto` (default), `direct` (legacy alias) | CLI routing: open window per call when AI agents are on, else headless |
| `headless` | Forced headless session (`--headless`), never touches the GUI |

The old `--connect <port>` bridge and `WORDCRAFT_PORT` are deprecated and
ignored by wordcraft-cli >= 0.20 (the launcher logs and ignores the variable);
there is no port to choose any more. GridCraft still defaults to port 7979,
but WordCraft no longer uses a control port, so the two no longer collide.

The first run extracts the bundled CLI (about 77 MB) to
`~/.cache/wordcraft-mcp/`. The cache records the AppImage's size and
modification time in `wordcraft-cli.meta.json` and is refreshed automatically
when either changes. Delete the cache directory to force a fresh extraction.

## Tools

The bundled CLI owns the MCP surface — 19 tools in WordCraft 0.20.2 plus the
`wordcraft://document` and `wordcraft://commands` resources. The launcher
adds `wordcraft_status` (whether the app is running, how calls are routed,
the effective read/write roots, author and when-closed policy, AppImage and
CLI paths).

`list_commands` needs no launcher-side filtering any more: 0.20.2 applies its
`query` argument itself (without it the full catalogue is ~680 commands /
179 KB, so always pass `query`).

`tools.json` mirrors the 19 headless tools of WordCraft 0.20.2 **for review
only** — the launcher never reads it. Regenerate it after an upgrade to diff
the surface:

```bash
cd ~/.dotfiles/opencode/.config/opencode/wordcraft-mcp
CLI=~/.cache/wordcraft-mcp/wordcraft-cli

( printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"schema-refresh","version":"1"}}}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}'; sleep 3 ) |
  "$CLI" mcp --headless --automation-read-root "$HOME" --automation-write-root "$HOME" 2>/dev/null |
  node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const m=s.trim().split("\n").map(JSON.parse).find(x=>x.id===2);process.stdout.write(JSON.stringify(m.result.tools,null,2)+"\n")})' \
  > tools.json
```

The trailing `sleep 3` keeps stdin open; closing it immediately can truncate
the `tools/list` response.

## Headless smoke test

`smoke.mjs` spawns the launcher in forced headless mode (it never touches the
GUI), runs a minimal handshake plus read-only calls, and exits non-zero on
failure:

```bash
node ~/.config/opencode/wordcraft-mcp/smoke.mjs
```

Run it after upgrading the WordCraft AppImage.

## Configuration

| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `WORDCRAFT_APPIMAGE` | `~/AppImages/wordcraft.appimage` | AppImage location (`~/` expands) |
| `WORDCRAFT_CLI` | extracted cache | Use an explicit `wordcraft-cli` binary (`~/` expands) |
| `WORDCRAFT_MODE` | auto | `auto`/`direct` (CLI routing) or `headless` |
| `WORDCRAFT_READ_ROOT` | `$HOME` | Headless read confinement — exactly one folder |
| `WORDCRAFT_WRITE_ROOT` | `$HOME` | Headless write confinement — exactly one folder |
| `WORDCRAFT_WHEN_CLOSED` | app setting | `launch`, `headless` or `error` while the app is closed |
| `WORDCRAFT_AUTHOR` | unset | Author name for tracked changes and comments |

Unlike PhotoCraft, wordcraft-cli accepts exactly one read root and one write
root (repeated flags are an upstream error), so a `:`-separated list is
refused at startup with an explanatory message — point the variables at a
single parent folder instead.

`WORDCRAFT_PORT` is recognised but ignored (see above).

OpenCode launches it from `opencode.jsonc`:

```jsonc
"wordcraft": {
    "type": "local",
    "disabled": true,
    "command": [
        "node",
        "{env:HOME}/.config/opencode/wordcraft-mcp/server.mjs",
    ],
},
```
