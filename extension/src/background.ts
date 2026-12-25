import { type PendingBrowserEvent, type ExtensionSettings, DEFAULT_SETTINGS } from "./types.js";

// ── Settings ──

let settings: ExtensionSettings = { ...DEFAULT_SETTINGS };

async function loadSettings(): Promise<void> {
  const stored = await chrome.storage.sync.get(["serverURL", "enabled", "excludedDomains"]);
  settings = {
    serverURL: stored.serverURL ?? DEFAULT_SETTINGS.serverURL,
    enabled: stored.enabled ?? DEFAULT_SETTINGS.enabled,
    excludedDomains: stored.excludedDomains ?? DEFAULT_SETTINGS.excludedDomains,
  };
}

/** An event can wake the worker, so nothing is recorded or sent before this. */
const settingsLoaded = loadSettings();

// ── Privacy ──

function extractDomain(url: string): string | null {
  try {
    const u = new URL(url);
    if (u.protocol !== "http:" && u.protocol !== "https:") return null;
    return u.hostname;
  } catch {
    return null;
  }
}

function truncateUrl(url: string): string {
  try {
    const u = new URL(url);
    return u.origin + u.pathname;
  } catch {
    return url;
  }
}

function isExcluded(domain: string): boolean {
  return settings.excludedDomains.some(
    (excluded) => domain === excluded || domain.endsWith("." + excluded)
  );
}

/** The user agent of Brave is the one of Chrome. */
async function detectBrowser(): Promise<string> {
  const { brave } = navigator as { brave?: { isBrave(): Promise<boolean> } };
  if (await brave?.isBrave()) return "brave";
  const ua = navigator.userAgent;
  if (ua.includes("Edg/")) return "edge";
  if (ua.includes("Chrome")) return "chrome";
  return "unknown";
}

/** A random name for this browser profile, so that one profile never ends the page of another. */
const profile = chrome.storage.local.get("profile").then(async stored => {
  const name = stored.profile ?? crypto.randomUUID();
  if (!stored.profile) await chrome.storage.local.set({ profile: name });
  return name as string;
});

// ── IndexedDB ──

const DB_NAME = "personale_browser_events";
const DB_VERSION = 1;
const STORE_NAME = "events";

function openDB(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const req = indexedDB.open(DB_NAME, DB_VERSION);
    req.onupgradeneeded = () => {
      const db = req.result;
      if (!db.objectStoreNames.contains(STORE_NAME)) {
        const store = db.createObjectStore(STORE_NAME, { keyPath: "id", autoIncrement: true });
        store.createIndex("synced", "synced", { unique: false });
      }
    };
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

async function insertEvent(event: Omit<PendingBrowserEvent, "id">): Promise<void> {
  const db = await openDB();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_NAME, "readwrite");
    tx.objectStore(STORE_NAME).add(event);
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
  });
}

async function getUnsynced(limit = 50): Promise<PendingBrowserEvent[]> {
  const db = await openDB();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_NAME, "readonly");
    const index = tx.objectStore(STORE_NAME).index("synced");
    const req = index.getAll(IDBKeyRange.only(0), limit);
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

async function markSynced(id: number): Promise<void> {
  const db = await openDB();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_NAME, "readwrite");
    const store = tx.objectStore(STORE_NAME);
    const req = store.get(id);
    req.onsuccess = () => {
      const record = req.result;
      if (record) {
        record.synced = 1;
        store.put(record);
      }
      tx.oncomplete = () => resolve();
    };
    tx.onerror = () => reject(tx.error);
  });
}

async function cleanupOldSynced(days = 7): Promise<void> {
  const db = await openDB();
  const cutoff = new Date(Date.now() - days * 24 * 60 * 60 * 1000).toISOString();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_NAME, "readwrite");
    const store = tx.objectStore(STORE_NAME);
    const req = store.openCursor();
    req.onsuccess = () => {
      const cursor = req.result;
      if (cursor) {
        const record = cursor.value as PendingBrowserEvent;
        if (record.synced === 1 && record.timestamp < cutoff) {
          cursor.delete();
        }
        cursor.continue();
      }
    };
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
  });
}

// ── Single-flight Flush ──

let isFlushing = false;
let retryTimeout: ReturnType<typeof setTimeout> | null = null;

async function triggerFlush(): Promise<void> {
  if (isFlushing) return;
  isFlushing = true;
  try {
    await settingsLoaded;
    await flushNext();
  } finally {
    isFlushing = false;
  }
}

async function flushNext(): Promise<void> {
  const events = await getUnsynced(1);
  if (events.length === 0) return;

  const event = events[0];
  try {
    const response = await fetch(`${settings.serverURL}/api/events/browser`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        domain: event.domain,
        title: event.title,
        url: event.url,
        browser: event.browser,
        timestamp: event.timestamp,
        version: event.version,
        profile: event.profile,
        ended: event.ended,
      }),
    });

    if (response.ok || response.status === 400) {
      await markSynced(event.id!);
      await flushNext();
    } else {
      scheduleRetry();
    }
  } catch {
    scheduleRetry();
  }
}

function scheduleRetry(): void {
  if (retryTimeout) clearTimeout(retryTimeout);
  retryTimeout = setTimeout(() => triggerFlush(), 30_000);
}

// ── Tab Tracking ──

let lastPage: string | null = null;

/**
 * Tracks whether the *browser app itself* currently has macOS focus.
 * `chrome.windows.get(id).focused` only indicates which window is topmost
 * within Chromium — it still reports true when the user has Cmd-Tabbed away
 * to another macOS app. `chrome.windows.onFocusChanged` with WINDOW_ID_NONE
 * is the signal that Chromium lost OS focus entirely; flip the gate then so
 * background tab updates don't bleed into the next app's tracked session.
 */
let browserHasOSFocus = true;

chrome.windows.onFocusChanged.addListener((windowId) => {
  browserHasOSFocus = windowId !== chrome.windows.WINDOW_ID_NONE;
  lastPage = null;
  if (browserHasOSFocus) captureActiveTab(windowId);
  else endPage(new Date().toISOString());
});

async function endPage(timestamp: string): Promise<void> {
  await settingsLoaded;
  if (settings.enabled) await record({ domain: "", title: "", url: "" }, timestamp, true);
}

async function record(page: { domain: string; title: string; url: string }, timestamp: string, ended: boolean): Promise<void> {
  const version = chrome.runtime.getManifest().version;
  await insertEvent({ ...page, timestamp, browser: await detectBrowser(), version, profile: await profile, ended, synced: 0 });
  triggerFlush();
}

async function captureActiveTab(windowId: number): Promise<void> {
  try {
    const [tab] = await chrome.tabs.query({ active: true, windowId });
    if (tab) await handleTabChange(tab);
  } catch { return; }
}

/** A page that is not reported ends the time of the page before, and names nothing. */
function pageOf(tab: chrome.tabs.Tab): { domain: string; title: string; url: string } {
  const domain = extractDomain(tab.url ?? "");
  if (!domain || isExcluded(domain)) return { domain: "", title: "", url: "" };
  return { domain, title: tab.title ?? "", url: truncateUrl(tab.url ?? "") };
}

async function handleTabChange(tab: chrome.tabs.Tab): Promise<void> {
  await settingsLoaded;
  if (!settings.enabled) return;
  if (!tab.url) return;

  // Gate 1: browser app must have macOS focus.
  if (!browserHasOSFocus) return;

  // Gate 2: this specific window must be the topmost within the browser.
  try {
    const win = await chrome.windows.get(tab.windowId);
    if (!win.focused) return;
  } catch { return; }

  const page = pageOf(tab);
  if (JSON.stringify(page) === lastPage) return;
  lastPage = JSON.stringify(page);

  await record(page, new Date().toISOString(), false);
}

// ── Event Listeners ──

chrome.tabs.onActivated.addListener(async (activeInfo) => {
  try {
    const tab = await chrome.tabs.get(activeInfo.tabId);
    handleTabChange(tab);
  } catch {
    // Tab may have been closed before we could query it
  }
});

chrome.tabs.onUpdated.addListener((_tabId, changeInfo, tab) => {
  // Only track if this is the active tab (ignore background tab updates)
  if ((changeInfo.url || changeInfo.title) && tab.active) {
    handleTabChange(tab);
  }
});

// ── Alarms (survives service worker suspension) ──

chrome.alarms.create("personale-flush", { periodInMinutes: 1 });
chrome.alarms.create("personale-cleanup", { periodInMinutes: 60 * 24 });

chrome.alarms.onAlarm.addListener((alarm) => {
  if (alarm.name === "personale-flush") {
    triggerFlush();
  } else if (alarm.name === "personale-cleanup") {
    cleanupOldSynced();
  }
});

// Also flush + capture on service worker startup (fires every time worker wakes)
settingsLoaded.then(async () => {
  triggerFlush();
  cleanupOldSynced();
  // Seed browser-focus state from the current window system rather than
  // assuming true — prevents a spurious event on wake if the user is in
  // another app when the service worker boots.
  try {
    const focused = await chrome.windows.getLastFocused();
    browserHasOSFocus = focused.focused ?? false;
  } catch { browserHasOSFocus = false; }

  // Capture current tab on wake — catches what happened while worker was
  // suspended. handleTabChange now gates on browserHasOSFocus so this is
  // safe to call; it's a no-op if the browser isn't frontmost.
  try {
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    if (tab) handleTabChange(tab);
  } catch { /* no active tab */ }
});

chrome.storage.onChanged.addListener((changes) => {
  if (changes.serverURL) settings.serverURL = changes.serverURL.newValue;
  if (changes.enabled) settings.enabled = changes.enabled.newValue;
  if (changes.excludedDomains) settings.excludedDomains = changes.excludedDomains.newValue;
});
