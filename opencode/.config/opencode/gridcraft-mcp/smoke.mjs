#!/usr/bin/env node
// Headless smoke test for the GridCraft MCP launcher.
//
// Spawns server.mjs in forced headless mode (never touches the GUI), runs a
// minimal MCP handshake plus a few read-only calls, and exits non-zero on
// the first failed assertion. Needs the GridCraft AppImage (or a cached
// gridcraft-cli); first run may extract the CLI. Not part of CI — run it by
// hand after upgrading the AppImage:
//
//   node ~/.config/opencode/gridcraft-mcp/smoke.mjs

import { spawn } from "node:child_process";
import readline from "node:readline";
import path from "node:path";
import { fileURLToPath } from "node:url";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const TIMEOUT_MS = 120_000;

let failures = 0;
function check(label, condition, detail = "") {
    console.log(`${condition ? "PASS" : "FAIL"} ${label}${detail ? ` — ${detail}` : ""}`);
    if (!condition) failures += 1;
}

const child = spawn(process.execPath, [path.join(HERE, "server.mjs")], {
    stdio: ["pipe", "pipe", "inherit"],
    env: { ...process.env, GRIDCRAFT_MODE: "headless" },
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
        clientInfo: { name: "gridcraft-smoke", version: "1" },
    });
    check("initialize names gridcraft", init.result?.serverInfo?.name === "gridcraft", JSON.stringify(init.result?.serverInfo));

    const list = await call("tools/list");
    const names = (list.result?.tools ?? []).map((tool) => tool.name);
    check("tools/list includes list_windows", names.includes("list_windows"));
    check("tools/list includes launcher gridcraft_status", names.includes("gridcraft_status"));
    check("tools/list includes execute_command", names.includes("execute_command"));

    const resources = await call("resources/list");
    const uris = (resources.result?.resources ?? []).map((resource) => resource.uri);
    check("resources include gridcraft://workbook", uris.includes("gridcraft://workbook"), uris.join(", "));

    const status = await call("tools/call", { name: "gridcraft_status", arguments: {} });
    const statusText = toolText(status);
    check("gridcraft_status reports headless backend", status.result?.isError !== true && statusText.includes('"active": "headless"'), statusText.slice(0, 160));

    const unfiltered = await call("tools/call", { name: "list_commands", arguments: {} });
    check(
        "list_commands without search is guarded (no 124 KB flood)",
        unfiltered.result?.isError === true && toolText(unfiltered).includes("search"),
        toolText(unfiltered).slice(0, 160),
    );

    const filtered = await call("tools/call", { name: "list_commands", arguments: { search: "sort" } });
    const filteredText = toolText(filtered);
    let entries = null;
    try {
        entries = JSON.parse(filteredText);
    } catch {
        entries = null;
    }
    check(
        "list_commands search=sort returns a small list",
        Array.isArray(entries) && entries.length >= 1 && filteredText.length < 20_000,
        `entries=${entries?.length} bytes=${filteredText.length}`,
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
