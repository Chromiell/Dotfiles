#!/usr/bin/env node
// WordCraft MCP launcher.
//
// WordCraft ships a complete MCP server inside its AppImage
// (`wordcraft-cli mcp`). This launcher locates the AppImage, extracts that CLI
// on first use, then hands the MCP protocol to it, so the tool surface always
// matches the installed app.
//
// Since WordCraft 0.20 the CLI needs no backend selection from this launcher:
// plain `wordcraft-cli mcp` with read/write roots finds the open WordCraft
// window on every call while AI agents are on in the app, and otherwise runs
// a headless session confined to those roots. (The old `--connect` bridge
// mode is deprecated and ignored upstream; WORDCRAFT_PORT is kept only as a
// recognised-but-ignored legacy setting.) WORDCRAFT_MODE=headless forces the
// headless session with `--headless`.
//
// On top of the bundled surface the launcher adds one `wordcraft_status`
// tool (app/connection state, effective roots, CLI and AppImage paths).
//
// Environment: WORDCRAFT_APPIMAGE, WORDCRAFT_CLI, WORDCRAFT_MODE
// (auto|direct|headless; "direct" is a legacy alias for auto),
// WORDCRAFT_READ_ROOT, WORDCRAFT_WRITE_ROOT (exactly one root each — the
// CLI rejects repeated root flags), WORDCRAFT_WHEN_CLOSED
// (launch|headless|error), WORDCRAFT_AUTHOR.

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import readline from "node:readline";
import { spawn, spawnSync } from "node:child_process";

const HOME = os.homedir();
const MODE = (process.env.WORDCRAFT_MODE ?? "auto").toLowerCase();
const CACHE_DIR = path.join(
    process.env.XDG_CACHE_HOME || path.join(HOME, ".cache"),
    "wordcraft-mcp",
);
const CLI_CACHE = path.join(CACHE_DIR, "wordcraft-cli");
const CLI_META = `${CLI_CACHE}.meta.json`;

const state = {
    cli: null,
    appVersion: null,
    readRoot: null,
    writeRoot: null,
    whenClosed: null,
};

function log(message) {
    process.stderr.write(`[wordcraft-mcp] ${message}\n`);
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
    const explicit = process.env.WORDCRAFT_APPIMAGE;
    if (explicit) {
        const file = expandHome(explicit);
        if (isFile(file) && isExecutable(file)) return file;
        log(`WORDCRAFT_APPIMAGE is not an executable file: ${file}`);
    }

    const preferred = path.join(HOME, "AppImages", "wordcraft.appimage");
    if (isFile(preferred) && isExecutable(preferred)) return preferred;

    const dir = path.join(HOME, "AppImages");
    let best = null;
    try {
        for (const name of fs.readdirSync(dir)) {
            if (!/wordcraft.*\.appimage$/i.test(name)) continue;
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

function findOnPath(name) {
    for (const dir of (process.env.PATH ?? "").split(path.delimiter)) {
        if (!dir) continue;
        const candidate = path.join(dir, name);
        if (isFile(candidate) && isExecutable(candidate)) return candidate;
    }
    return null;
}

// Find the desktop app (not this Node process or the extracted CLI) through
// /proc, so wordcraft_status also sees windows started outside this launcher.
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
            if (path.basename(executable) !== "wordcraft") continue;
            found.push({ pid, executable });
        } catch {
            // The process vanished or belongs to another user.
        }
    }

    return found;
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
        log(`extracting wordcraft-cli from ${appImage}`);
        const result = spawnSync(
            appImage,
            ["--appimage-extract", "usr/bin/wordcraft-cli"],
            { cwd: temp, encoding: "utf8" },
        );

        const extracted = path.join(temp, "squashfs-root", "usr", "bin", "wordcraft-cli");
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
        log(`cached wordcraft-cli at ${CLI_CACHE}`);
        return CLI_CACHE;
    } finally {
        fs.rmSync(temp, { recursive: true, force: true });
    }
}

function resolveCli() {
    const explicit = process.env.WORDCRAFT_CLI;
    if (explicit) {
        const file = expandHome(explicit);
        if (isFile(file) && isExecutable(file)) return file;
        log(`WORDCRAFT_CLI is not an executable file: ${file}`);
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

    const onPath = findOnPath("wordcraft-cli");
    if (onPath) return onPath;

    fail(
        "no wordcraft-cli found: install the WordCraft AppImage in ~/AppImages, " +
            "or set WORDCRAFT_APPIMAGE or WORDCRAFT_CLI",
    );
}

// The CLI accepts exactly one read root and one write root (repeated flags
// are an error upstream), so a `:`-separated list is refused here with a
// clear message instead of being passed through as a bogus path.
function singleRoot(envName) {
    const raw = process.env[envName];
    if (typeof raw !== "string" || !raw.trim()) return HOME;
    const parts = raw.split(path.delimiter).map((part) => part.trim()).filter(Boolean);
    if (parts.length > 1) {
        fail(
            `${envName} names ${parts.length} roots, but wordcraft-cli accepts exactly one ` +
                `read root and one write root each. Point ${envName} at a single parent folder.`,
        );
    }
    return expandHome(parts[0] ?? HOME);
}

// ── Lifecycle tool added by this launcher ────────────────────────────────────

const LOCAL_TOOLS = [
    {
        name: "wordcraft_status",
        title: "App status",
        description:
            "Report the WordCraft desktop app: whether it is running, how this server routes calls (the CLI finds the open window per call while AI agents are on in the app, otherwise a headless session), the effective read/write roots, author and when-closed policy, and the AppImage and CLI paths. Start here when a file operation is refused or a tool seems to act on nothing.",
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
    return {
        app: {
            running: processes.length > 0,
            processes: processes.map(({ pid, executable }) => ({ pid, executable })),
            version: state.appVersion,
        },
        backend: {
            requested: MODE,
            effective:
                MODE === "headless"
                    ? "headless (forced by WORDCRAFT_MODE)"
                    : "auto (CLI routes per call: open window while AI agents are on, else headless)",
            legacyPortEnv: process.env.WORDCRAFT_PORT ?? null,
            legacyPortNote: process.env.WORDCRAFT_PORT
                ? "WORDCRAFT_PORT is ignored by wordcraft-cli >= 0.20"
                : null,
        },
        folders: {
            source: "environment",
            read: [state.readRoot],
            write: [state.writeRoot],
        },
        author: process.env.WORDCRAFT_AUTHOR ?? null,
        whenClosed: state.whenClosed ?? "app setting",
        appImage: appImage
            ? { path: appImage, modified: fs.statSync(appImage).mtime.toISOString() }
            : { path: null, modified: null },
        cli: state.cli,
    };
}

function serverArgs() {
    const args = ["mcp"];
    if (MODE === "headless") args.push("--headless");
    args.push("--automation-read-root", state.readRoot);
    args.push("--automation-write-root", state.writeRoot);
    if (state.whenClosed) args.push("--when-closed", state.whenClosed);
    if (process.env.WORDCRAFT_AUTHOR) args.push("--author", process.env.WORDCRAFT_AUTHOR);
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

// Forward MCP traffic between the client and wordcraft-cli. The CLI owns the
// protocol and routing; the only interception is the local status tool and
// the initialize/tools-list augmentation below.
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

        if (
            message.method === "tools/call" &&
            message.id !== undefined &&
            message.id !== null &&
            message.params?.name === "wordcraft_status"
        ) {
            // Local tools never block forwarding of other requests.
            Promise.resolve()
                .then(() => sendLocalResult(message.id, appStatus()))
                .catch((error) => sendLocalError(message.id, error));
            return;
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

        if (message.id !== undefined && message.result?.serverInfo?.name === "wordcraft") {
            state.appVersion = message.result.serverInfo.version ?? state.appVersion;
            const instructions = message.result.instructions;
            if (typeof instructions === "string" && !instructions.includes("wordcraft_status")) {
                message.result.instructions =
                    instructions +
                    "\n\nThis launcher adds wordcraft_status (app and routing state). " +
                    "Always pass `query` to list_commands; without it the full ~179 KB catalogue is returned.";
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
        fail(`unknown WORDCRAFT_MODE: ${MODE} (use auto, direct or headless)`);
    }
    if (process.env.WORDCRAFT_PORT) {
        log(`WORDCRAFT_PORT=${process.env.WORDCRAFT_PORT} is ignored: wordcraft-cli >= 0.20 finds the open window itself`);
    }

    const whenClosed = process.env.WORDCRAFT_WHEN_CLOSED;
    if (whenClosed && !["launch", "headless", "error"].includes(whenClosed)) {
        fail(`unknown WORDCRAFT_WHEN_CLOSED: ${whenClosed} (use launch, headless or error)`);
    }
    state.whenClosed = whenClosed ?? null;
    state.readRoot = singleRoot("WORDCRAFT_READ_ROOT");
    state.writeRoot = singleRoot("WORDCRAFT_WRITE_ROOT");
    state.cli = resolveCli();

    const args = serverArgs();
    log(
        MODE === "headless"
            ? "starting headless session"
            : "starting session (CLI routes per call to the open window when AI agents are on)",
    );

    const child = spawn(state.cli, args, { stdio: ["pipe", "pipe", "inherit"] });
    const closeInput = runProxy(child);

    child.once("error", (error) => fail(`failed to start wordcraft-cli: ${error.message}`));
    child.once("exit", (code, signal) => {
        if (signal) log(`wordcraft-cli terminated by ${signal}`);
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
