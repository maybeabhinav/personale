#!/usr/bin/env python3
"""Linux activity tracker for Personale. Supports Hyprland. Standard library only."""

import collections
import datetime
import glob
import json
import os
import re
import select
import signal
import socket
import struct
import sys
import time
import urllib.error
import urllib.request

BASE_URL = os.environ.get("PERSONALE_BASE_URL", f"http://localhost:{os.environ.get('PERSONALE_PORT', '8696')}")
IDLE_SECONDS = int(os.environ.get("PERSONALE_IDLE_SECONDS", "180"))
POLL_SECONDS = 2
SUSPEND_GAP_SECONDS = 30
HEARTBEAT_SECONDS = 10 * 60
MAX_PENDING_EVENTS = 20_000
MAX_EVENTS_PER_FLUSH = 200

REVERSE_DNS = re.compile(r"^(?:com|org|net|io|dev|app)\.(?:[^.]+\.)*?([^.]+)(?:\.(?i:desktop|client|app))?$")
WEB_APP = re.compile(r"^(?:brave|chrome|chromium|msedge)-(.+?)__")
TITLE_NOISE = re.compile(r"^(?:[^\w#@\"'(\[]+|\(\d+\+?\)\s*)+")


def app_name(window_class):
    match = WEB_APP.match(window_class) or REVERSE_DNS.match(window_class)
    return match.group(1) if match else window_class


def clean_title(title):
    return TITLE_NOISE.sub("", title).strip() or title.strip()


def iso(timestamp):
    moment = datetime.datetime.fromtimestamp(timestamp, datetime.timezone.utc)
    return moment.isoformat(timespec="milliseconds").replace("+00:00", "Z")


class Tracker:
    def __init__(self, send):
        self.send = send
        self.window = None
        self.started_at = None
        self.idle_since = None
        self.last_tick = None

    def tick(self, now, window):
        if self.last_tick is not None and now - self.last_tick > SUSPEND_GAP_SECONDS:
            self.close(self.last_tick)
        self.last_tick = now
        if self.idle_since is not None:
            return
        if window is None:
            self.close(now)
        elif self.window is None or window[0] != self.window[0] or now - self.started_at > HEARTBEAT_SECONDS:
            self.open(now, window)
        elif window[1] != self.window[1]:
            self.window = window
            self.send("/api/events/title", self.describe(now))

    def open(self, now, window):
        self.window, self.started_at = window, now
        self.send("/api/events", self.describe(now))

    def describe(self, now):
        window_class, title = self.window
        return {"appName": app_name(window_class), "bundleId": window_class, "windowTitle": title, "timestamp": iso(now)}

    def close(self, at):
        if self.window is None:
            return
        self.send("/api/events/close", {"timestamp": iso(max(at, self.started_at)), "bundleId": self.window[0],
                                        "sessionStartedAt": iso(self.started_at)})
        self.window = None

    def idled(self, now):
        self.idle_since = min(now - IDLE_SECONDS, self.last_tick or now)
        self.close(self.idle_since)

    def resumed(self, now):
        if self.idle_since is None:
            return
        self.send("/api/events/idle", {"startedAt": iso(self.idle_since), "endedAt": iso(now)})
        self.idle_since = None


class Outbox:
    def __init__(self, base_url):
        self.base_url = base_url
        self.http = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        self.pending = collections.deque(maxlen=MAX_PENDING_EVENTS)
        self.online = True

    def add(self, path, payload):
        self.pending.append((path, json.dumps(payload).encode()))

    def flush(self, limit=MAX_EVENTS_PER_FLUSH):
        for _ in range(min(limit, len(self.pending))):
            path, body = self.pending[0]
            request = urllib.request.Request(self.base_url + path, body, {"Content-Type": "application/json"})
            try:
                self.http.open(request, timeout=2).close()
            except urllib.error.HTTPError as error:
                if error.code >= 500:
                    return self.report(False)
                print(f"backend rejected {path}: HTTP {error.code}", file=sys.stderr, flush=True)
            except OSError:
                return self.report(False)
            self.pending.popleft()
            self.report(True)

    def report(self, online):
        if online != self.online:
            print("backend reachable" if online else "backend unreachable, keeping events", flush=True)
        self.online = online


class Hyprland:
    def socket_path(self):
        root = os.path.join(os.environ["XDG_RUNTIME_DIR"], "hypr")
        own = os.path.join(root, os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "-"), ".socket.sock")
        if os.path.exists(own):
            return own
        return max(glob.glob(os.path.join(root, "*", ".socket.sock")), key=os.path.getmtime, default=None)

    def active_window(self):
        path = self.socket_path()
        if path is None:
            return None
        with socket.socket(socket.AF_UNIX) as connection:
            connection.settimeout(2)
            connection.connect(path)
            connection.sendall(b"j/activewindow")
            reply = b"".join(iter(lambda: connection.recv(65536), b""))
        window = json.loads(reply)
        if not window.get("class"):
            return None
        return window["class"], clean_title(window.get("title", ""))


class WaylandIdle:
    """Minimal client for the ext-idle-notify-v1 protocol."""

    DISPLAY, REGISTRY, SYNC, SEAT, NOTIFIER, NOTIFICATION = range(1, 7)

    def __init__(self, seconds):
        self.connection = socket.socket(socket.AF_UNIX)
        self.connection.connect(self.socket_path())
        self.buffer = b""
        self.request(self.DISPLAY, 1, struct.pack("=I", self.REGISTRY))
        self.request(self.DISPLAY, 0, struct.pack("=I", self.SYNC))
        found = self.read_globals()
        for interface, object_id in (("wl_seat", self.SEAT), ("ext_idle_notifier_v1", self.NOTIFIER)):
            if interface not in found:
                raise RuntimeError(f"the compositor does not offer {interface}")
            self.request(self.REGISTRY, 0, struct.pack("=I", found[interface]) + self.string(interface)
                         + struct.pack("=II", 1, object_id))
        self.request(self.NOTIFIER, 1, struct.pack("=III", self.NOTIFICATION, seconds * 1000, self.SEAT))

    @staticmethod
    def socket_path():
        root = os.environ["XDG_RUNTIME_DIR"]
        if "WAYLAND_DISPLAY" in os.environ:
            return os.path.join(root, os.environ["WAYLAND_DISPLAY"])
        sockets = [path for path in glob.glob(os.path.join(root, "wayland-*")) if not path.endswith(".lock")]
        if not sockets:
            raise RuntimeError("no Wayland display found")
        return max(sockets, key=os.path.getmtime)

    def fileno(self):
        return self.connection.fileno()

    @staticmethod
    def string(value):
        raw = value.encode() + b"\0"
        return struct.pack("=I", len(raw)) + raw.ljust((len(raw) + 3) // 4 * 4, b"\0")

    def request(self, object_id, opcode, body):
        self.connection.sendall(struct.pack("=II", object_id, (len(body) + 8) << 16 | opcode) + body)

    def messages(self):
        data = self.connection.recv(65536)
        if not data:
            raise ConnectionError("the compositor closed the connection")
        self.buffer += data
        while len(self.buffer) >= 8:
            object_id, header = struct.unpack_from("=II", self.buffer)
            size = header >> 16
            if len(self.buffer) < size:
                return
            body, self.buffer = self.buffer[8:size], self.buffer[size:]
            if (object_id, header & 0xFFFF) == (self.DISPLAY, 0):
                raise ConnectionError(f"Wayland protocol error: {body[12:].decode(errors='replace')}")
            yield object_id, header & 0xFFFF, body

    def read_globals(self):
        found = {}
        while True:
            for object_id, opcode, body in self.messages():
                if object_id == self.SYNC:
                    return found
                if (object_id, opcode) == (self.REGISTRY, 0):
                    name, length = struct.unpack_from("=II", body)
                    found.setdefault(body[8:8 + length - 1].decode(), name)

    def changes(self):
        for object_id, opcode, _ in self.messages():
            if object_id == self.NOTIFICATION:
                yield "idled" if opcode == 0 else "resumed"


def stop(*_):
    raise SystemExit(0)


def main():
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    outbox = Outbox(BASE_URL)
    tracker = Tracker(outbox.add)
    desktop = Hyprland()
    idle = WaylandIdle(IDLE_SECONDS)
    print(f"tracking to {BASE_URL}, idle after {IDLE_SECONDS}s", flush=True)
    try:
        while True:
            if select.select([idle], [], [], POLL_SECONDS)[0]:
                for change in idle.changes():
                    getattr(tracker, change)(time.time())
            try:
                window = desktop.active_window()
            except (OSError, ValueError):
                window = None
            tracker.tick(time.time(), window)
            outbox.flush()
    finally:
        tracker.close(time.time())
        outbox.flush(limit=MAX_PENDING_EVENTS)


if __name__ == "__main__":
    main()
