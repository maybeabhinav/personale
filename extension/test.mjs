import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, test } from "node:test";
import { pathToFileURL } from "node:url";

const target = mkdtempSync(join(tmpdir(), "personale-extension-"));
execFileSync(process.execPath, [join(import.meta.dirname, "build.mjs"), target]);
writeFileSync(join(target, "package.json"), '{"type":"module"}');
after(() => rmSync(target, { recursive: true }));

const page = { url: "https://acme.example/plan?x=1", title: "Plan", active: true, windowId: 1 };
const rest = () => new Promise(done => setTimeout(done, 20));
let loads = 0;

function indexedDB(rows) {
  const later = (request, result) => {
    queueMicrotask(() => { request.result = result; request.onsuccess?.(); });
    return request;
  };
  const store = {
    add: row => rows.push({ ...row, id: rows.length + 1 }),
    put: () => {},
    get: id => later({}, rows.find(row => row.id === id)),
    index: () => ({ getAll: (_, limit) => later({}, rows.filter(row => row.synced === 0).slice(0, limit)) }),
    openCursor: () => later({}, null),
  };
  const transaction = () => {
    const work = { objectStore: () => store };
    setTimeout(() => work.oncomplete?.());
    return work;
  };
  return { open: () => later({}, { transaction }) };
}

async function worker({ stored = {}, delay = 0, brave, answer = () => 200, rows = [] } = {}) {
  const on = {}, sent = [];
  const event = name => ({ addListener: listener => { on[name] = listener; } });
  const tab = { ...page };
  Object.assign(globalThis, {
    chrome: {
      storage: { sync: { get: () => new Promise(done => setTimeout(() => done(stored), delay)) }, onChanged: event("settings") },
      windows: { onFocusChanged: event("focus"), WINDOW_ID_NONE: -1, get: async () => ({ focused: true }), getLastFocused: async () => ({ focused: true }) },
      tabs: { onActivated: event("activated"), onUpdated: event("updated"), get: async () => tab, query: async () => [tab] },
      alarms: { create() {}, onAlarm: event("alarm") },
    },
    IDBKeyRange: { only: value => value },
    indexedDB: indexedDB(rows),
    fetch: async (url, request) => {
      const body = JSON.parse(request.body);
      sent.push({ to: url, ...body });
      const status = answer(body);
      return { status, ok: status === 200 };
    },
  });
  Object.defineProperty(globalThis, "navigator", { configurable: true, value: { userAgent: "Chrome/140.0.0.0 Safari/537.36", brave } });
  await import(`${pathToFileURL(join(target, "dist/background.js"))}?${loads++}`);
  return { on, sent, tab, rows };
}

test("Brave has the user agent of Chrome and still says its own name", async () => {
  for (const [brave, name] of [[{ isBrave: async () => true }, "brave"], [undefined, "chrome"]]) {
    const { sent } = await worker({ brave });
    await rest();
    assert.deepEqual(sent.map(event => [event.browser, event.domain, event.url]), [[name, "acme.example", "https://acme.example/plan"]]);
  }
});

test("an event that wakes the worker waits for the settings", async () => {
  const queued = () => [{ id: 1, domain: "old.example", timestamp: "2026-03-07T10:00:00Z", synced: 0 }];
  const excluded = await worker({ delay: 40, stored: { excludedDomains: ["acme.example"], serverURL: "http://other.example" }, rows: queued() });
  excluded.on.updated(1, { url: page.url }, page);
  excluded.on.alarm({ name: "personale-flush" });
  await rest();
  assert.equal(excluded.sent.length + excluded.rows.length, 1);
  await rest(); await rest();
  assert.deepEqual(excluded.sent.map(event => [event.to, event.domain]), [["http://other.example/api/events/browser", "old.example"], ["http://other.example/api/events/browser", ""]]);
  const off = await worker({ delay: 40, stored: { enabled: false } });
  off.on.updated(1, { url: page.url }, page);
  await rest(); await rest(); await rest();
  assert.equal(off.rows.length, 0);
});

test("an event that the server refuses for ever does not hold the others", async () => {
  const rows = ["bad.example", "good.example"].map((domain, at) => ({ id: at + 1, domain, timestamp: "2026-03-07T10:00:00Z", synced: 0 }));
  const { sent } = await worker({ stored: { enabled: false }, rows, answer: event => event.domain === "bad.example" ? 400 : 200 });
  await rest(); await rest();
  assert.deepEqual(sent.map(event => event.domain), ["bad.example", "good.example"]);
  const down = await worker({ stored: { enabled: false }, rows: [{ ...rows[0], synced: 0 }], answer: () => 503 });
  await rest();
  assert.equal(down.rows[0].synced, 0);
});

