#!/usr/bin/env node
// Headless smoke test for the PhotoCraft MCP launcher.
//
// Spawns server.mjs in forced headless mode (never touches the GUI), runs a
// minimal MCP handshake plus a few read-only calls, and exits non-zero on
// the first failed assertion. Needs the PhotoCraft AppImage (or a cached
// photocraft-cli); first run may extract the CLI. Not part of CI — run it by
// hand after upgrading the AppImage:
//
//   node ~/.config/opencode/photocraft-mcp/smoke.mjs

import { spawn } from "node:child_process";
import readline from "node:readline";
import path from "node:path";
import { fileURLToPath } from "node:url";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const TIMEOUT_MS = 180_000;

let failures = 0;
function check(label, condition, detail = "") {
    console.log(`${condition ? "PASS" : "FAIL"} ${label}${detail ? ` — ${detail}` : ""}`);
    if (!condition) failures += 1;
}

const child = spawn(process.execPath, [path.join(HERE, "server.mjs")], {
    stdio: ["pipe", "pipe", "inherit"],
    env: { ...process.env, PHOTOCRAFT_MODE: "headless" },
});

const pending = new Map();
readline.createInterface({ input: child.stdout, crlfDelay: Infinity }).on("line", (line) => {
    let message;
    try {
        message = JSON.parse(line);
    } catch {
        return;
    }
    const waiter = pending.get(message.id);
    if (waiter) {
        pending.delete(message.id);
        waiter(message);
    }
});

let nextId = 0;
function call(method, params = {}) {
    const id = ++nextId;
    return new Promise((resolve, reject) => {
        const timer = setTimeout(() => reject(new Error(`timeout waiting for ${method}`)), TIMEOUT_MS);
        pending.set(id, (message) => {
            clearTimeout(timer);
            resolve(message);
        });
        child.stdin.write(`${JSON.stringify({ jsonrpc: "2.0", id, method, params })}\n`);
    });
}

function toolText(message) {
    return message.result?.content?.[0]?.text ?? "";
}

try {
    const init = await call("initialize", {
        protocolVersion: "2024-11-05",
        capabilities: {},
        clientInfo: { name: "photocraft-smoke", version: "1" },
    });
    check("initialize names photocraft", init.result?.serverInfo?.name === "photocraft", JSON.stringify(init.result?.serverInfo));

    const list = await call("tools/list");
    const names = (list.result?.tools ?? []).map((tool) => tool.name);
    check("tools/list includes launcher photocraft_status", names.includes("photocraft_status"));
    check("tools/list includes launcher photocraft_launch", names.includes("photocraft_launch"));
    check("tools/list includes doc_new", names.includes("doc_new"));

    const resources = await call("resources/list");
    const uris = (resources.result?.resources ?? []).map((resource) => resource.uri);
    check("resources include photocraft://document", uris.includes("photocraft://document"), uris.join(", "));

    const status = await call("tools/call", { name: "photocraft_status", arguments: {} });
    const statusText = toolText(status);
    check(
        "photocraft_status reports headless backend",
        status.result?.isError !== true && statusText.includes('"active": "headless"'),
        statusText.slice(0, 200),
    );

    const catalog = await call("tools/call", { name: "command_list", arguments: {} });
    const catalogText = toolText(catalog);
    let entries = null;
    try {
        entries = JSON.parse(catalogText);
    } catch {
        entries = null;
    }
    check(
        "command_list defaults to compact rows (no params docs, bounded size)",
        Array.isArray(entries) && entries.length >= 100 && !("params" in (entries[0] ?? {})) && catalogText.length < 200_000,
        `entries=${entries?.length} bytes=${catalogText.length}`,
    );

    // Local launch errors must come back as a tool error, not hang or spawn.
    const launch = await call("tools/call", {
        name: "photocraft_launch",
        arguments: { files: ["/nonexistent-smoke-test-file.png"] },
    });
    check(
        "photocraft_launch rejects a missing file without spawning the app",
        launch.result?.isError === true && toolText(launch).includes("file not found"),
        toolText(launch).slice(0, 160),
    );
} catch (error) {
    check("smoke completed without error", false, error instanceof Error ? error.message : String(error));
} finally {
    try {
        child.stdin.end();
    } catch {
        // Already gone.
    }
    setTimeout(() => child.kill("SIGKILL"), 3000).unref();
}

console.log(failures === 0 ? "SMOKE PASS" : `SMOKE FAIL (${failures})`);
process.exit(failures === 0 ? 0 : 1);
