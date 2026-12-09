#!/usr/bin/env node
//
// Self-contained PhotoCraft MCP server.
//
// PhotoCraft ships a complete MCP server inside its AppImage
// (`photocraft-cli mcp`). This launcher finds the AppImage, extracts that CLI
// on first use, then hands the MCP protocol to it, so the tool surface always
// matches the installed app:
//
//   bridge   - PhotoCraft is listening on its control channel; the CLI operates
//              on the live GUI window (adds ui_* and control_call tools).
//   headless - no window; the bundled engine edits documents in-process.
//
// On top of the bundled surface the launcher advertises three small lifecycle
// tools (photocraft_status, photocraft_launch, photocraft_quit) and defaults
// command_list to its compact form, which keeps the ~1000-command catalogue
// from flooding the model with a 350 KB response.
//
// Environment: PHOTOCRAFT_APPIMAGE, PHOTOCRAFT_CLI, PHOTOCRAFT_MODE
// (auto|bridge|headless), PHOTOCRAFT_PORT, PHOTOCRAFT_CONTROL_TOKEN,
// PHOTOCRAFT_CONTROL_TOKEN_FILE, PHOTOCRAFT_READ_ROOT, PHOTOCRAFT_WRITE_ROOT,
// PHOTOCRAFT_WAIT_MS, PHOTOCRAFT_CONFIG_DIR.

import fs from "node:fs";
import crypto from "node:crypto";
import os from "node:os";
import path from "node:path";
import net from "node:net";
import readline from "node:readline";
import { spawn, spawnSync } from "node:child_process";

const HOME = os.homedir();
const HOST = "127.0.0.1";
const MODE = (process.env.PHOTOCRAFT_MODE ?? "auto").toLowerCase();
const DEFAULT_PORT = Number.parseInt(process.env.PHOTOCRAFT_PORT ?? "7982", 10) || 7982;
const CACHE_DIR = path.join(
    process.env.XDG_CACHE_HOME || path.join(HOME, ".cache"),
    "photocraft-mcp",
);
const CLI_CACHE = path.join(CACHE_DIR, "photocraft-cli");
const CONNECTION_FILE = path.join(CACHE_DIR, "connection.json");
const LAUNCH_LOG = path.join(CACHE_DIR, "app.log");
const DEFAULT_WAIT_MS = Number.parseInt(process.env.PHOTOCRAFT_WAIT_MS ?? "30000", 10) || 30000;

const state = {
    cli: null,
    backend: "headless",
    control: null,
    appVersion: null,
    compactNotice: false,
};

function log(message) {
    process.stderr.write(`[photocraft-mcp] ${message}\n`);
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

function configDir() {
    const dir = process.env.PHOTOCRAFT_CONFIG_DIR;
    return dir ? expandHome(dir) : path.join(HOME, ".config", "photocraft");
}

function findAppImage() {
    const explicit = process.env.PHOTOCRAFT_APPIMAGE;
    if (explicit) {
        const file = expandHome(explicit);
        if (isFile(file) && isExecutable(file)) return file;
        log(`PHOTOCRAFT_APPIMAGE is not an executable file: ${file}`);
    }

    const preferred = path.join(HOME, "AppImages", "photocraft.appimage");
    if (isFile(preferred) && isExecutable(preferred)) return preferred;

    const dir = path.join(HOME, "AppImages");
    try {
        const match = fs
            .readdirSync(dir)
            .filter((name) => /photocraft.*\.appimage$/i.test(name))
            .map((name) => path.join(dir, name))
            .find((file) => isFile(file) && isExecutable(file));
        if (match) return match;
    } catch {
        // ~/AppImages does not exist.
    }

    return null;
}

// Find the desktop app (not this Node process or the extracted CLI) through
// /proc, so photocraft_status also sees windows started outside this launcher.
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
            if (path.basename(executable) !== "photocraft") continue;
            const args = fs
                .readFileSync(`/proc/${entry}/cmdline`, "utf8")
                .split("\0")
                .filter(Boolean);
            found.push({ pid, executable, args: args.slice(1) });
        } catch {
            // The process vanished or belongs to another user.
        }
    }

    return found;
}

// Read the [integrations] table from the app's config.toml. A tiny parser is
// enough: keys are flat scalars and there is no TOML dependency to add.
function readIntegrations() {
    const file = path.join(configDir(), "config.toml");
    let text;
    try {
        text = fs.readFileSync(file, "utf8");
    } catch {
        return null;
    }

    const settings = {};
    let section = "";
    for (const raw of text.split("\n")) {
        const line = raw.trim();
        if (!line || line.startsWith("#")) continue;

        const header = /^\[([^\]]+)\]$/.exec(line);
        if (header) {
            section = header[1];
            continue;
        }
        if (section !== "integrations") continue;

        const match = /^([A-Za-z0-9_]+)\s*=\s*(.+)$/.exec(line);
        if (!match) continue;

        let value = match[2].trim();
        if (value.startsWith('"') && value.endsWith('"')) value = value.slice(1, -1);
        else if (value === "true" || value === "false") value = value === "true";
        else if (/^-?\d+$/.test(value)) value = Number(value);
        settings[match[1]] = value;
    }

    return { file, ...settings };
}

function readConnection() {
    const record = readJson(CONNECTION_FILE);
    return record && typeof record.port === "number" ? record : null;
}

function writeConnection(record) {
    fs.mkdirSync(CACHE_DIR, { recursive: true });
    fs.writeFileSync(CONNECTION_FILE, `${JSON.stringify(record, null, 2)}\n`, { mode: 0o600 });
}

function clearConnection() {
    try {
        fs.rmSync(CONNECTION_FILE, { force: true });
    } catch {
        // Nothing to clean up.
    }
}

// ── The bundled photocraft-cli ───────────────────────────────────────────────

function cacheIsFresh(cli, appImage) {
    if (!isFile(cli) || !isExecutable(cli)) return false;
    if (!appImage) return true;
    try {
        return fs.statSync(cli).mtimeMs >= fs.statSync(appImage).mtimeMs;
    } catch {
        return false;
    }
}

function extractCli(appImage) {
    fs.mkdirSync(CACHE_DIR, { recursive: true });
    const temporary = fs.mkdtempSync(path.join(CACHE_DIR, "extract-"));

    try {
        log(`extracting photocraft-cli from ${appImage}`);
        const result = spawnSync(
            appImage,
            ["--appimage-extract", "usr/bin/photocraft-cli"],
            { cwd: temporary, encoding: "utf8" },
        );

        const extracted = path.join(
            temporary,
            "squashfs-root",
            "usr",
            "bin",
            "photocraft-cli",
        );
        if (result.status !== 0 || !isFile(extracted)) {
            const detail = (result.stderr || result.stdout || "").trim();
            throw new Error(`AppImage extraction failed${detail ? `: ${detail}` : ""}`);
        }

        const staged = `${CLI_CACHE}.new-${process.pid}`;
        fs.copyFileSync(extracted, staged);
        fs.chmodSync(staged, 0o755);
        fs.renameSync(staged, CLI_CACHE);
        log(`cached photocraft-cli at ${CLI_CACHE}`);
        return CLI_CACHE;
    } finally {
        fs.rmSync(temporary, { recursive: true, force: true });
    }
}

function resolveCli() {
    const explicit = process.env.PHOTOCRAFT_CLI;
    if (explicit) {
        const file = expandHome(explicit);
        if (isFile(file) && isExecutable(file)) return file;
        log(`PHOTOCRAFT_CLI is not an executable file: ${file}`);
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
        const candidate = path.join(dir, "photocraft-cli");
        if (isFile(candidate) && isExecutable(candidate)) return candidate;
    }

    fail(
        "no photocraft-cli found: install the PhotoCraft AppImage in ~/AppImages, " +
            "or set PHOTOCRAFT_APPIMAGE or PHOTOCRAFT_CLI",
    );
}

// ── Control channel ──────────────────────────────────────────────────────────

function isPortOpen(port, timeout = 800) {
    return new Promise((resolve) => {
        const socket = net.createConnection({ host: HOST, port });
        let settled = false;
        const done = (open) => {
            if (settled) return;
            settled = true;
            socket.destroy();
            resolve(open);
        };

        socket.setTimeout(timeout);
        socket.once("connect", () => done(true));
        socket.once("timeout", () => done(false));
        socket.once("error", () => done(false));
    });
}

// Every PhotoCraft control server answers auth.challenge without a token, so
// this identifies the listener without guessing another app's port. WordCraft
// and GridCraft also default to 7979; they do not answer this shape.
function probeControl(port, timeout = 1500) {
    return new Promise((resolve) => {
        const socket = net.createConnection({ host: HOST, port });
        let buffer = "";
        let settled = false;
        const done = (ok) => {
            if (settled) return;
            settled = true;
            socket.destroy();
            resolve(ok);
        };

        socket.setTimeout(timeout, () => done(false));
        socket.once("error", () => done(false));
        socket.once("connect", () => {
            socket.write(
                `${JSON.stringify({
                    id: 1,
                    method: "auth.challenge",
                    params: { clientNonce: crypto.randomBytes(32).toString("hex") },
                })}\n`,
            );
        });
        socket.on("data", (chunk) => {
            buffer += chunk.toString("utf8");
            const newline = buffer.indexOf("\n");
            if (newline === -1) return;
            try {
                const message = JSON.parse(buffer.slice(0, newline));
                done(
                    Boolean(
                        message.ok &&
                            typeof message.result?.serverNonce === "string" &&
                            typeof message.result?.serverProof === "string",
                    ),
                );
            } catch {
                done(false);
            }
        });
    });
}

function tokenFileFor(port, record) {
    const explicit = process.env.PHOTOCRAFT_CONTROL_TOKEN_FILE;
    if (explicit) return expandHome(explicit);
    if (record?.tokenFile && record.port === port) return expandHome(record.tokenFile);

    const specific = path.join(CACHE_DIR, `control-token-${port}`);
    if (isFile(specific)) return specific;
    return path.join(CACHE_DIR, "control-token");
}

// Pick the first listener that is really PhotoCraft and has usable credentials.
async function resolveControl() {
    const record = readConnection();
    const ports = [];
    for (const candidate of [process.env.PHOTOCRAFT_PORT, record?.port, DEFAULT_PORT]) {
        const port = Number.parseInt(candidate, 10);
        if (!Number.isInteger(port) || port < 1 || port > 65535) continue;
        if (!ports.includes(port)) ports.push(port);
    }

    for (const port of ports) {
        if (!(await isPortOpen(port))) continue;
        if (!(await probeControl(port))) continue;

        const token = process.env.PHOTOCRAFT_CONTROL_TOKEN;
        const tokenFile = tokenFileFor(port, record);
        if (!token && !isFile(tokenFile)) continue;
        return { port, token, tokenFile: token ? null : tokenFile };
    }

    return null;
}

function bridgeArgs(control) {
    const args = ["mcp", "--bridge", `${HOST}:${control.port}`];
    if (control.token) args.push("--control-token", control.token);
    else args.push("--control-token-file", control.tokenFile);
    return args;
}

function rootList(value, fallback) {
    const raw = typeof value === "string" && value.trim() ? value : fallback;
    return raw
        .split(path.delimiter)
        .map((item) => item.trim())
        .filter(Boolean)
        .map(expandHome);
}

function headlessArgs() {
    const args = ["mcp", "--headless"];
    for (const root of rootList(process.env.PHOTOCRAFT_READ_ROOT, HOME)) {
        args.push("--automation-read-root", root);
    }
    for (const root of rootList(process.env.PHOTOCRAFT_WRITE_ROOT, HOME)) {
        args.push("--automation-write-root", root);
    }
    return args;
}

// Run one MCP tool call against the bundled CLI in a throwaway bridge session.
// Used by photocraft_quit, which needs the CLI's challenge-response authentication.
function runCliTool(toolName, toolArgs, timeoutMs = 20000) {
    return new Promise((resolve) => {
        const child = spawn(state.cli, bridgeArgs(state.control), {
            stdio: ["pipe", "pipe", "ignore"],
        });
        let buffer = "";
        let settled = false;
        const finish = (value) => {
            if (settled) return;
            settled = true;
            clearTimeout(timer);
            try {
                child.kill("SIGTERM");
            } catch {
                // Already gone.
            }
            resolve(value);
        };
        const timer = setTimeout(
            () => finish({ ok: false, error: `timed out after ${timeoutMs}ms` }),
            timeoutMs,
        );

        child.once("error", (error) => finish({ ok: false, error: error.message }));
        child.once("exit", (code) =>
            finish({ ok: false, error: `photocraft-cli exited (${code ?? "signal"})` }),
        );
        child.stdout.on("data", (chunk) => {
            buffer += chunk.toString("utf8");
            let newline;
            while ((newline = buffer.indexOf("\n")) !== -1) {
                const line = buffer.slice(0, newline).trim();
                buffer = buffer.slice(newline + 1);
                if (!line) continue;

                let message;
                try {
                    message = JSON.parse(line);
                } catch {
                    continue;
                }
                if (message.id === 2) {
                    finish({
                        ok: message.result?.isError !== true,
                        text: message.result?.content?.[0]?.text ?? "",
                        error: message.error?.message,
                    });
                }
            }
        });

        child.stdin.on("error", () => {});
        child.stdin.write(
            `${JSON.stringify({
                jsonrpc: "2.0",
                id: 1,
                method: "initialize",
                params: {
                    protocolVersion: "2024-11-05",
                    capabilities: {},
                    clientInfo: { name: "photocraft-mcp", version: "1" },
                },
            })}\n`,
        );
        child.stdin.write(
            `${JSON.stringify({
                jsonrpc: "2.0",
                id: 2,
                method: "tools/call",
                params: { name: toolName, arguments: toolArgs },
            })}\n`,
        );
    });
}

// ── Lifecycle tools added by this launcher ───────────────────────────────────

const LOCAL_TOOLS = [
    {
        name: "photocraft_status",
        title: "App status",
        description:
            "Report the PhotoCraft desktop app: whether it is running, how this server is connected (bridge to the live window or headless), the control port and token file, the folders agents may read and write, and the app settings that gate agents (Allow Agent Control, control port, when-closed policy). Start here when a file operation is refused or a tool seems to act on nothing.",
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
    {
        name: "photocraft_launch",
        title: "App launch",
        description:
            "Start the PhotoCraft desktop app (the AppImage in ~/AppImages) with a localhost control channel and the given agent folders, optionally opening files. Waits until the control server answers. A bridge session (PHOTOCRAFT_MODE=bridge, or auto with the app already running) is needed for later calls to reach this window: after a successful launch into a headless session, restart the MCP server to control the live window. Refused when PhotoCraft is already running without a control channel, to avoid a second window.",
        inputSchema: {
            type: "object",
            properties: {
                files: {
                    type: "array",
                    items: { type: "string" },
                    description: "Files to open, absolute or ~ paths",
                },
                port: {
                    type: "integer",
                    minimum: 1,
                    maximum: 65535,
                    description: "Control port (default PHOTOCRAFT_PORT or 7982; a busy port is skipped)",
                },
                read_root: {
                    type: "string",
                    description:
                        "Folder the app may let agents read (path-delimiter separated for several). Default: PHOTOCRAFT_READ_ROOT or $HOME",
                },
                write_root: {
                    type: "string",
                    description:
                        "Folder the app may let agents write to (path-delimiter separated for several). Default: PHOTOCRAFT_WRITE_ROOT or $HOME",
                },
                wait_ms: {
                    type: "integer",
                    minimum: 0,
                    maximum: 120000,
                    default: DEFAULT_WAIT_MS,
                    description: "How long to wait for the control server",
                },
            },
            additionalProperties: false,
        },
        annotations: {
            title: "App launch",
            readOnlyHint: false,
            destructiveHint: false,
            idempotentHint: false,
            openWorldHint: false,
        },
    },
    {
        name: "photocraft_quit",
        title: "App quit",
        description:
            "Ask the running PhotoCraft desktop app to quit through its control channel (the app's own quit path). Save documents first with doc_save: unsaved changes can be lost. Only works when a control channel is configured and reachable; a headless session has no window to close.",
        inputSchema: {
            type: "object",
            properties: {},
            additionalProperties: false,
        },
        annotations: {
            title: "App quit",
            readOnlyHint: false,
            destructiveHint: true,
            idempotentHint: false,
            openWorldHint: false,
        },
    },
];

async function appStatus() {
    const control = state.control ?? (await resolveControl());
    const processes = findAppProcesses();
    const settings = readIntegrations();
    const appImage = findAppImage();
    const record = readConnection();

    let listening = false;
    let verified = false;
    if (control) {
        listening = await isPortOpen(control.port);
        verified = listening && (await probeControl(control.port));
    }

    return {
        app: {
            running: processes.length > 0,
            processes: processes.map(({ pid, executable }) => ({ pid, executable })),
            version: state.appVersion,
        },
        backend: {
            requested: MODE,
            active: state.backend,
            port: control?.port ?? null,
            listening,
            verified,
        },
        control: control
            ? {
                  tokenFile: control.tokenFile,
                  tokenFileExists: control.tokenFile
                      ? isFile(control.tokenFile)
                      : Boolean(control.token),
              }
            : null,
        folders:
            state.backend === "bridge"
                ? {
                      source: "app",
                      read: null,
                      write: null,
                      hint: "bridge mode uses the app's own folders; call agent_folders for them",
                  }
                : {
                      source: "environment",
                      read: rootList(process.env.PHOTOCRAFT_READ_ROOT, HOME),
                      write: rootList(process.env.PHOTOCRAFT_WRITE_ROOT, HOME),
                  },
        appImage: appImage
            ? {
                  path: appImage,
                  modified: fs.statSync(appImage).mtime.toISOString(),
              }
            : { path: null, modified: null },
        cli: state.cli,
        lastLaunch: record,
        settings,
    };
}

function freePort() {
    return new Promise((resolve, reject) => {
        const server = net.createServer();
        server.once("error", reject);
        server.listen(0, HOST, () => {
            const { port } = server.address();
            server.close(() => resolve(port));
        });
    });
}

async function appLaunch(args = {}) {
    const existing = await resolveControl();
    if (existing) {
        return {
            started: false,
            alreadyRunning: true,
            port: existing.port,
            message: "PhotoCraft already answers on its control channel.",
        };
    }

    const running = findAppProcesses();
    if (running.length > 0) {
        const pids = running.map((process) => process.pid).join(", ");
        throw new Error(
            `PhotoCraft is already running without a control channel (pid ${pids}). ` +
                "Quit it and launch it through photocraft_launch (or with --control <port> " +
                "--control-token-file <path>) so agents can connect.",
        );
    }

    const appImage = findAppImage();
    if (!appImage) {
        throw new Error(
            "PhotoCraft AppImage not found. Set PHOTOCRAFT_APPIMAGE to its path " +
                "(for example ~/AppImages/photocraft.appimage).",
        );
    }

    let port = Number.parseInt(args.port ?? process.env.PHOTOCRAFT_PORT ?? DEFAULT_PORT, 10);
    if (!Number.isInteger(port) || port < 1 || port > 65535) {
        throw new Error(`invalid control port: ${args.port ?? process.env.PHOTOCRAFT_PORT}`);
    }
    if (await isPortOpen(port)) {
        port = await freePort();
        log(`requested control port is busy; using ${port}`);
    }

    const inputFiles = args.files ?? [];
    if (!Array.isArray(inputFiles)) throw new Error("files must be an array of paths");
    const files = inputFiles.map((file) => path.resolve(expandHome(String(file))));
    for (const file of files) {
        if (!isFile(file)) throw new Error(`file not found: ${file}`);
    }

    const readRoots = rootList(
        args.read_root ?? process.env.PHOTOCRAFT_READ_ROOT,
        HOME,
    );
    const writeRoots = rootList(
        args.write_root ?? process.env.PHOTOCRAFT_WRITE_ROOT,
        HOME,
    );

    fs.mkdirSync(CACHE_DIR, { recursive: true });
    try {
        if (fs.statSync(LAUNCH_LOG).size > 2_000_000) fs.truncateSync(LAUNCH_LOG, 0);
    } catch {
        // No log yet.
    }
    const tokenFile = path.join(CACHE_DIR, `control-token-${port}`);
    const cliArgs = ["--control", String(port), "--control-token-file", tokenFile];
    for (const root of readRoots) cliArgs.push("--automation-read-root", root);
    for (const root of writeRoots) cliArgs.push("--automation-write-root", root);
    cliArgs.push(...files);

    const fd = fs.openSync(LAUNCH_LOG, "a");
    let child;
    try {
        child = spawn(appImage, cliArgs, {
            cwd: HOME,
            detached: true,
            stdio: ["ignore", fd, fd],
            env: process.env,
        });
        child.unref();
    } finally {
        fs.closeSync(fd);
    }

    let exited = false;
    child.once("exit", () => {
        exited = true;
    });

    const waitMs = Math.min(Math.max(Number(args.wait_ms ?? DEFAULT_WAIT_MS) || 0, 0), 120000);
    const deadline = Date.now() + waitMs;
    let ready = false;
    while (!exited && Date.now() < deadline) {
        if (isFile(tokenFile) && (await isPortOpen(port))) {
            if (await probeControl(port)) {
                ready = true;
                break;
            }
        }
        await new Promise((resolve) => setTimeout(resolve, 300));
    }

    if (!exited) {
        writeConnection({
            port,
            tokenFile,
            pid: child.pid,
            appImage,
            startedAt: new Date().toISOString(),
        });
    }

    let message;
    if (ready) {
        message =
            state.backend === "bridge"
                ? "PhotoCraft is answering on its control channel."
                : "PhotoCraft is running with a control channel. Restart the MCP server to drive the live window; this session stays headless.";
    } else if (exited) {
        message = `PhotoCraft exited before opening its control channel. See ${LAUNCH_LOG} and ${path.join(configDir(), "logs", "photocraft.log")}.`;
    } else {
        message = `PhotoCraft was started but did not answer on port ${port} within ${waitMs}ms. See ${LAUNCH_LOG} and ${path.join(configDir(), "logs", "photocraft.log")}.`;
    }

    return {
        started: true,
        pid: child.pid,
        port,
        tokenFile,
        ready,
        backend: state.backend,
        log: LAUNCH_LOG,
        message,
    };
}

async function appQuit() {
    const control = state.control ?? (await resolveControl());
    if (!control) {
        throw new Error(
            "no verified PhotoCraft control channel; nothing to quit. Start the app " +
                "with photocraft_launch or `photocraft.appimage --control <port> " +
                "--control-token-file <path>`, then retry.",
        );
    }

    state.control = control;
    const result = await runCliTool("control_call", { method: "app.quit" });
    await new Promise((resolve) => setTimeout(resolve, 700));

    if (await isPortOpen(control.port)) {
        throw new Error(
            `PhotoCraft still answers on port ${control.port}: ${result.text || result.error || "quit was not accepted"}. ` +
                "It may be waiting for a save or quit prompt.",
        );
    }

    clearConnection();
    return { quit: true, port: control.port };
}

// ── MCP stdio server / proxy ─────────────────────────────────────────────────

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

function augmentToolsList(message) {
    const result = message.result;
    if (!result || !Array.isArray(result.tools) || result.nextCursor) return message;

    const names = new Set(result.tools.map((tool) => tool.name));
    for (const tool of LOCAL_TOOLS) {
        if (!names.has(tool.name)) result.tools.push(tool);
    }

    const commandList = result.tools.find((tool) => tool.name === "command_list");
    if (commandList && !commandList.description.includes("defaults to compact rows")) {
        commandList.description +=
            " This launcher defaults to compact rows when neither `id` nor `compact` is given.";
    }

    return message;
}

function augmentInitialize(message) {
    const result = message.result;
    if (!result?.serverInfo) return message;
    if (result.serverInfo.name === "photocraft") state.appVersion = result.serverInfo.version;
    if (typeof result.instructions === "string" && !result.instructions.includes("photocraft_status")) {
        result.instructions +=
            "\n\nThis launcher adds photocraft_status (app and connection state), photocraft_launch " +
            "(start the desktop app with a control channel) and photocraft_quit (ask it to quit).";
    }
    return message;
}

async function main() {
    state.cli = resolveCli();

    let args;
    if (MODE === "headless") {
        args = headlessArgs();
    } else if (MODE === "bridge") {
        const control = await resolveControl();
        if (!control) {
            fail(
                `bridge mode: no verified PhotoCraft control channel on port ${DEFAULT_PORT}. ` +
                    "Start the app with `photocraft.appimage --control <port> " +
                    "--control-token-file <path>` (or photocraft_launch) and set PHOTOCRAFT_PORT / " +
                    "PHOTOCRAFT_CONTROL_TOKEN_FILE, or use PHOTOCRAFT_MODE=headless.",
            );
        }
        state.backend = "bridge";
        state.control = control;
        args = bridgeArgs(control);
        log(`bridging to the PhotoCraft window at ${HOST}:${control.port}`);
    } else if (MODE === "auto") {
        const control = await resolveControl();
        if (control) {
            state.backend = "bridge";
            state.control = control;
            args = bridgeArgs(control);
            log(`bridging to the PhotoCraft window at ${HOST}:${control.port}`);
        } else {
            args = headlessArgs();
            log("no PhotoCraft control channel; running headless");
        }
    } else {
        fail(`unknown PHOTOCRAFT_MODE: ${MODE} (use auto, bridge or headless)`);
    }

    const child = spawn(state.cli, args, { stdio: ["pipe", "pipe", "inherit"] });
    let queue = Promise.resolve();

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

    const childInput = readline.createInterface({
        input: process.stdin,
        crlfDelay: Infinity,
    });

    childInput.on("line", (line) => {
        queue = queue
            .then(async () => {
                if (!line.trim()) return;

                let message;
                try {
                    message = JSON.parse(line);
                } catch {
                    forwardRaw(line);
                    return;
                }

                // Notifications (no id) are forwarded untouched.
                if (message.id === undefined || message.id === null) {
                    forward(message);
                    return;
                }

                if (message.method === "tools/call") {
                    const name = message.params?.name;
                    const args = message.params?.arguments ?? {};

                    if (name === "photocraft_status") {
                        try {
                            sendLocalResult(message.id, await appStatus());
                        } catch (error) {
                            sendLocalError(message.id, error);
                        }
                        return;
                    }

                    if (name === "photocraft_launch") {
                        try {
                            sendLocalResult(message.id, await appLaunch(args));
                        } catch (error) {
                            sendLocalError(message.id, error);
                        }
                        return;
                    }

                    if (name === "photocraft_quit") {
                        try {
                            sendLocalResult(message.id, await appQuit());
                        } catch (error) {
                            sendLocalError(message.id, error);
                        }
                        return;
                    }

                    if (name === "command_list") {
                        if (args.id === undefined && args.compact === undefined) {
                            message.params = {
                                ...message.params,
                                arguments: { ...args, compact: true },
                            };
                            if (!state.compactNotice) {
                                log(
                                    "defaulting command_list to compact rows; pass compact:false or an id for full rows",
                                );
                                state.compactNotice = true;
                            }
                        }
                    }
                }

                forward(message);
            })
            .catch((error) => {
                log(`request failed: ${error instanceof Error ? error.message : String(error)}`);
            });
    });

    childInput.on("close", () => {
        queue.finally(() => {
            if (!child.stdin.destroyed) child.stdin.end();
        });
    });

    const childOutput = readline.createInterface({
        input: child.stdout,
        crlfDelay: Infinity,
    });

    childOutput.on("line", (line) => {
        if (!line.trim()) return;

        let message;
        try {
            message = JSON.parse(line);
        } catch {
            process.stdout.write(`${line}\n`);
            return;
        }

        if (message.id !== undefined && message.result && message.result.tools) {
            message = augmentToolsList(message);
        } else if (message.id !== undefined && message.result?.serverInfo) {
            message = augmentInitialize(message);
        }

        send(message);
    });

    child.once("error", (error) => fail(`failed to start photocraft-cli: ${error.message}`));
    child.once("exit", (code, signal) => {
        if (signal) log(`photocraft-cli terminated by ${signal}`);
        process.exit(signal ? 1 : (code ?? 0));
    });

    for (const signal of ["SIGINT", "SIGTERM", "SIGHUP"]) {
        process.on(signal, () => {
            if (!child.killed) child.kill(signal);
        });
    }

    process.stdout.on("error", () => {
        if (!child.killed) child.kill("SIGTERM");
        process.exit(0);
    });
}

main().catch((error) => fail(error instanceof Error ? error.message : String(error)));
