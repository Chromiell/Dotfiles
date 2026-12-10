#!/usr/bin/env node
//
// Self-contained GridCraft MCP server.
//
// GridCraft ships a complete MCP server inside its AppImage
// (`gridcraft-cli mcp`). This launcher locates the AppImage, extracts that CLI
// on first use, then hands the MCP protocol to it, so the tool surface always
// matches the installed app:
//
//   direct   - the GridCraft app is listening on its token-authenticated
//              control channel; the CLI's `--connect` mode operates on the
//              live GUI workbook (the CLI reads the control token itself:
//              GRIDCRAFT_CONTROL_TOKEN, or the token file the app writes to
//              $XDG_RUNTIME_DIR/gridcraft/control-<port>.token).
//   headless - no GUI (or the listener on the port is another app); the
//              bundled engine runs in-process.
//
// The launcher only adds a `gridcraft_status` tool, a guard that keeps
// `list_commands` from flooding the model with the full ~124 KB catalogue,
// and a startup probe (`gridcraft-cli send <port> document.inspect`) that
// confirms the listener is really GridCraft before bridging — WordCraft
// defaults to the same port 7979.
//
// Environment: GRIDCRAFT_APPIMAGE, GRIDCRAFT_CLI, GRIDCRAFT_MODE
// (auto|direct|headless), GRIDCRAFT_PORT, GRIDCRAFT_CONTROL_TOKEN,
// GRIDCRAFT_IN, GRIDCRAFT_SAMPLE (headless start-up workbook).

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import readline from "node:readline";
import { spawn, spawnSync } from "node:child_process";

const HOME = os.homedir();
const HOST = "127.0.0.1";
const PORT = Number.parseInt(process.env.GRIDCRAFT_PORT ?? "7979", 10) || 7979;
const MODE = (process.env.GRIDCRAFT_MODE ?? "auto").toLowerCase();
const CACHE_DIR = path.join(
    process.env.XDG_CACHE_HOME || path.join(HOME, ".cache"),
    "gridcraft-mcp",
);
const CLI_CACHE = path.join(CACHE_DIR, "gridcraft-cli");
const CLI_META = `${CLI_CACHE}.meta.json`;

const state = { cli: null, backend: "headless", appVersion: null };

function log(message) {
    process.stderr.write(`[gridcraft-mcp] ${message}\n`);
}

function fail(message) {
    log(message);
    process.exit(1);
}

// ── Paths and process helpers ────────────────────────────────────────────────

function expandHome(value) {
    if (typeof value !== "string" || !value.startsWith("~")) return value;
    return path.join(HOME, value.slice(1));
}

function isFile(file) {
    try {
        return fs.statSync(file).isFile();
    } catch {
        return false;
    }
}

function isExecutable(file) {
    try {
        fs.accessSync(file, fs.constants.X_OK);
        return true;
    } catch {
        return false;
    }
}

function readJson(file) {
    try {
        return JSON.parse(fs.readFileSync(file, "utf8"));
    } catch {
        return null;
    }
}

function findAppImage() {
    const explicit = process.env.GRIDCRAFT_APPIMAGE;
    if (explicit) {
        const file = expandHome(explicit);
        if (isFile(file) && isExecutable(file)) return file;
        log(`GRIDCRAFT_APPIMAGE is not an executable file: ${file}`);
    }

    const preferred = path.join(HOME, "AppImages", "gridcraft.appimage");
    if (isFile(preferred) && isExecutable(preferred)) return preferred;

    const dir = path.join(HOME, "AppImages");
    let best = null;
    try {
        for (const name of fs.readdirSync(dir)) {
            if (!/gridcraft.*\.appimage$/i.test(name)) continue;
            const file = path.join(dir, name);
            if (!isFile(file) || !isExecutable(file)) continue;
            const mtimeMs = fs.statSync(file).mtimeMs;
            if (!best || mtimeMs > best.mtimeMs || (mtimeMs === best.mtimeMs && file < best.file)) {
                best = { file, mtimeMs };
            }
        }
    } catch {
        // ~/AppImages does not exist.
    }

    return best?.file ?? null;
}

// Find the desktop app (not this Node process or the extracted CLI) through
// /proc, so gridcraft_status also sees windows started outside this launcher.
function findAppProcesses() {
    const found = [];
    let entries;
    try {
        entries = fs.readdirSync("/proc");
    } catch {
        return found;
    }

    for (const entry of entries) {
        if (!/^\d+$/.test(entry)) continue;
        const pid = Number(entry);
        if (pid === process.pid) continue;
        try {
            const executable = fs.readlinkSync(`/proc/${entry}/exe`);
            if (path.basename(executable) !== "gridcraft") continue;
            found.push({ pid, executable });
        } catch {
            // The process vanished or belongs to another user.
        }
    }

    return found;
}

function controlTokenFile(port = PORT) {
    const runtime = process.env.XDG_RUNTIME_DIR || `/run/user/${process.getuid?.() ?? ""}`;
    return path.join(runtime, "gridcraft", `control-${port}.token`);
}

function tokenFileUsable(file) {
    try {
        return fs.readFileSync(file, "utf8").trim().length > 0;
    } catch {
        return false;
    }
}

function cacheIsFresh(cli, appImage) {
    if (!isFile(cli) || !isExecutable(cli)) return false;
    if (!appImage) return true;
    const meta = readJson(CLI_META);
    if (!meta || meta.appImage !== appImage) return false;
    try {
        const stat = fs.statSync(appImage);
        return meta.size === stat.size && meta.mtimeMs === stat.mtimeMs;
    } catch {
        return false;
    }
}

// Remove extraction temp dirs orphaned by a killed run (older than an hour,
// so a concurrent live extraction is never swept).
function sweepExtractDirs() {
    let entries;
    try {
        entries = fs.readdirSync(CACHE_DIR);
    } catch {
        return;
    }
    const cutoff = Date.now() - 3_600_000;
    for (const entry of entries) {
        if (!entry.startsWith("extract-")) continue;
        const dir = path.join(CACHE_DIR, entry);
        try {
            if (fs.statSync(dir).mtimeMs < cutoff) fs.rmSync(dir, { recursive: true, force: true });
        } catch {
            // Already gone.
        }
    }
}

function extractCli(appImage) {
    fs.mkdirSync(CACHE_DIR, { recursive: true });
    sweepExtractDirs();
    const temp = fs.mkdtempSync(path.join(CACHE_DIR, "extract-"));

    try {
        log(`extracting gridcraft-cli from ${appImage}`);
        const result = spawnSync(
            appImage,
            ["--appimage-extract", "usr/bin/gridcraft-cli"],
            { cwd: temp, encoding: "utf8" },
        );

        const extracted = path.join(temp, "squashfs-root", "usr", "bin", "gridcraft-cli");
        if (result.status !== 0 || !isFile(extracted)) {
            const detail = (result.stderr || result.stdout || "").trim();
            throw new Error(`AppImage extraction failed${detail ? `: ${detail}` : ""}`);
        }

        const staged = `${CLI_CACHE}.new-${process.pid}`;
        fs.copyFileSync(extracted, staged);
        fs.chmodSync(staged, 0o755);
        fs.renameSync(staged, CLI_CACHE);
        const stat = fs.statSync(appImage);
        fs.writeFileSync(
            CLI_META,
            `${JSON.stringify({ appImage, size: stat.size, mtimeMs: stat.mtimeMs })}\n`,
        );
        log(`cached gridcraft-cli at ${CLI_CACHE}`);
        return CLI_CACHE;
    } finally {
        fs.rmSync(temp, { recursive: true, force: true });
    }
}

function resolveCli() {
    const explicit = process.env.GRIDCRAFT_CLI;
    if (explicit) {
        const file = expandHome(explicit);
        if (isFile(file) && isExecutable(file)) return file;
        log(`GRIDCRAFT_CLI is not an executable file: ${file}`);
    }

    const appImage = findAppImage();
    if (cacheIsFresh(CLI_CACHE, appImage)) return CLI_CACHE;

    if (appImage) {
        try {
            return extractCli(appImage);
        } catch (error) {
            if (isFile(CLI_CACHE) && isExecutable(CLI_CACHE)) {
                log(`${error.message}; using the cached CLI`);
                return CLI_CACHE;
            }
            fail(error.message);
        }
    }

    for (const dir of (process.env.PATH ?? "").split(path.delimiter)) {
        if (!dir) continue;
        const candidate = path.join(dir, "gridcraft-cli");
        if (isFile(candidate) && isExecutable(candidate)) return candidate;
    }

    fail(
        "no gridcraft-cli found: install the GridCraft AppImage in ~/AppImages, " +
            "or set GRIDCRAFT_APPIMAGE or GRIDCRAFT_CLI",
    );
}

// Confirm the listener on PORT is really GridCraft, using the CLI's own
// authenticated `send` (the app verifies the token; a wrong-app listener or
// a missing token fails here instead of killing the MCP session later).
function probeGridCraft() {
    let result;
    try {
        result = spawnSync(state.cli, ["send", String(PORT), "document.inspect"], {
            encoding: "utf8",
            timeout: 4000,
        });
    } catch {
        return false;
    }
    if (result.status !== 0 || !result.stdout) return false;
    try {
        const parsed = JSON.parse(result.stdout);
        return Boolean(parsed && Array.isArray(parsed.sheets));
    } catch {
        return false;
    }
}

// ── Lifecycle tool added by this launcher ────────────────────────────────────

const LOCAL_TOOLS = [
    {
        name: "gridcraft_status",
        title: "App status",
        description:
            "Report the GridCraft desktop app: whether it is running, how this server is connected (direct to the live window or headless), the control port and whether a control token is available (env or the app's token file), the AppImage and CLI paths. Start here when a tool seems to act on nothing or the live workbook is not being controlled.",
        inputSchema: {
            type: "object",
            properties: {},
            additionalProperties: false,
        },
        annotations: {
            title: "App status",
            readOnlyHint: true,
            destructiveHint: false,
            idempotentHint: true,
            openWorldHint: false,
        },
    },
];

function appStatus() {
    const processes = findAppProcesses();
    const appImage = findAppImage();
    const tokenFile = controlTokenFile();
    return {
        app: {
            running: processes.length > 0,
            processes: processes.map(({ pid, executable }) => ({ pid, executable })),
            version: state.appVersion,
        },
        backend: {
            requested: MODE,
            active: state.backend,
            port: PORT,
            controlTokenEnvSet: Boolean(process.env.GRIDCRAFT_CONTROL_TOKEN),
            tokenFile,
            tokenFileUsable: tokenFileUsable(tokenFile),
        },
        appImage: appImage
            ? { path: appImage, modified: fs.statSync(appImage).mtime.toISOString() }
            : { path: null, modified: null },
        cli: state.cli,
    };
}

function directArgs() {
    return ["mcp", "--connect", String(PORT)];
}

function headlessArgs() {
    const args = ["mcp"];
    if (process.env.GRIDCRAFT_IN) args.push("--in", expandHome(process.env.GRIDCRAFT_IN));
    if (process.env.GRIDCRAFT_SAMPLE) args.push("--sample", process.env.GRIDCRAFT_SAMPLE);
    return args;
}

// ── MCP stdio proxy ──────────────────────────────────────────────────────────

function send(message) {
    if (!process.stdout.writable) return;
    process.stdout.write(`${JSON.stringify(message)}\n`);
}

function sendLocalResult(id, value) {
    send({
        jsonrpc: "2.0",
        id,
        result: {
            content: [{ type: "text", text: JSON.stringify(value ?? null, null, 2) }],
            isError: false,
        },
    });
}

function sendLocalError(id, error) {
    send({
        jsonrpc: "2.0",
        id,
        result: {
            content: [
                {
                    type: "text",
                    text: error instanceof Error ? error.message : String(error),
                },
            ],
            isError: true,
        },
    });
}

const LIST_COMMANDS_GUARD =
    "list_commands needs a `search` string: the full catalogue is 391 commands (~124 KB) and would flood the context. " +
    "Pass e.g. {\"search\": \"sort\"} or {\"search\": \"border\"} (case-insensitive substring of id, label or ribbon path). " +
    "Pass {\"search\": \"\"} only if you truly need the full list.";

function runProxy(child) {
    child.stdin.on("error", () => {
        // The child exited; its "exit" handler ends this process.
    });

    const forwardRaw = (line) => {
        if (child.stdin.destroyed || !child.stdin.writable) return;
        try {
            child.stdin.write(`${line}\n`);
        } catch {
            // The child exited; its "exit" handler ends this process.
        }
    };
    const forward = (message) => forwardRaw(JSON.stringify(message));

    const input = readline.createInterface({
        input: process.stdin,
        crlfDelay: Infinity,
    });

    input.on("line", (line) => {
        if (!line.trim()) return;

        let message;
        try {
            message = JSON.parse(line);
        } catch {
            forwardRaw(line);
            return;
        }

        if (message.method === "tools/call" && message.id !== undefined && message.id !== null) {
            const name = message.params?.name;
            const args = message.params?.arguments ?? {};

            if (name === "gridcraft_status") {
                // Local tools never block forwarding of other requests.
                Promise.resolve()
                    .then(() => sendLocalResult(message.id, appStatus()))
                    .catch((error) => sendLocalError(message.id, error));
                return;
            }

            if (name === "list_commands" && typeof args.search !== "string") {
                sendLocalError(message.id, new Error(LIST_COMMANDS_GUARD));
                return;
            }
        }

        forward(message);
    });

    input.on("close", () => {
        if (!child.stdin.destroyed) child.stdin.end();
    });

    const output = readline.createInterface({
        input: child.stdout,
        crlfDelay: Infinity,
    });

    output.on("line", (line) => {
        if (!line.trim()) return;

        let message;
        try {
            message = JSON.parse(line);
        } catch {
            process.stdout.write(`${line}\n`);
            return;
        }

        if (message.id !== undefined && message.result?.serverInfo?.name === "gridcraft") {
            state.appVersion = message.result.serverInfo.version ?? state.appVersion;
            const instructions = message.result.instructions;
            if (typeof instructions === "string" && !instructions.includes("gridcraft_status")) {
                message.result.instructions =
                    instructions +
                    "\n\nThis launcher adds gridcraft_status (app and connection state). " +
                    "Always pass `search` to list_commands; without it the full ~124 KB catalogue is returned.";
            }
        } else if (message.id !== undefined && message.result && Array.isArray(message.result.tools)) {
            const names = new Set(message.result.tools.map((tool) => tool.name));
            for (const tool of LOCAL_TOOLS) {
                if (!names.has(tool.name)) message.result.tools.push(tool);
            }
        }

        send(message);
    });

    return () => {
        input.close();
    };
}

async function main() {
    if (!["auto", "direct", "headless"].includes(MODE)) {
        fail(`unknown GRIDCRAFT_MODE: ${MODE} (use auto, direct or headless)`);
    }

    state.cli = resolveCli();

    let args;
    if (MODE === "headless") {
        args = headlessArgs();
        log("starting headless session");
    } else if (MODE === "direct") {
        if (!probeGridCraft()) {
            fail(
                `direct mode: no verified GridCraft control channel on port ${PORT}. ` +
                    `Start the app with \`gridcraft.appimage --control ${PORT}\` (it writes ${controlTokenFile()}) ` +
                    "or set GRIDCRAFT_CONTROL_TOKEN, or use GRIDCRAFT_MODE=headless.",
            );
        }
        state.backend = "direct";
        args = directArgs();
        log(`connecting to the GridCraft app at ${HOST}:${PORT}`);
    } else {
        if (probeGridCraft()) {
            state.backend = "direct";
            args = directArgs();
            log(`connecting to the GridCraft app at ${HOST}:${PORT}`);
        } else {
            args = headlessArgs();
            log("no verified GridCraft control channel; starting headless session");
        }
    }

    const child = spawn(state.cli, args, { stdio: ["pipe", "pipe", "inherit"] });
    const closeInput = runProxy(child);

    child.once("error", (error) => fail(`failed to start gridcraft-cli: ${error.message}`));
    child.once("exit", (code, signal) => {
        if (signal) log(`gridcraft-cli terminated by ${signal}`);
        process.exit(signal ? 1 : (code ?? 0));
    });

    for (const signal of ["SIGINT", "SIGTERM", "SIGHUP"]) {
        process.on(signal, () => {
            if (!child.killed) child.kill(signal);
        });
    }

    process.stdout.on("error", () => {
        if (!child.killed) child.kill("SIGTERM");
        closeInput();
        process.exit(0);
    });
}

main().catch((error) => fail(error instanceof Error ? error.message : String(error)));
