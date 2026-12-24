#!/usr/bin/env python3
"""Linux activity tracker for Personale. Supports Hyprland. Standard library only."""

import collections
import datetime
import glob
import json
import os
import re
import select
import shutil
import signal
import socket
import sqlite3
import struct
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request

import t3code

BASE_URL = os.environ.get("PERSONALE_BASE_URL", f"http://localhost:{os.environ.get('PERSONALE_PORT', '8696')}")
PENDING_PATH = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "personale/unsent.jsonl")
REMINDED_PATH = os.path.join(os.path.dirname(PENDING_PATH), "reminded")
SETTINGS_PATH = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "personale/settings.json")


def read_settings(path=SETTINGS_PATH):
    try:
        with open(path, encoding="utf-8") as file:
            settings = json.load(file)
        return settings if isinstance(settings, dict) else None
    except FileNotFoundError:
        return {}
    except (OSError, ValueError) as error:
        print(f"cannot read {path}: {error}", file=sys.stderr, flush=True)
        return None


def settings_version(path=SETTINGS_PATH):
    try:
        return os.stat(path).st_mtime_ns
    except OSError:
        return None


def minutes(settings, key, low=1):
    value = settings.get(key)
    return min(60, max(low, int(value))) if type(value) in (int, float) else None


def hour(settings, key, fallback):
    value = settings.get(key)
    return value if type(value) is int and 0 <= value <= 23 else fallback


def apply_settings(settings):
    global IDLE_SECONDS, REMOTE_GAP_SECONDS, IGNORED_APPS, REMOTE_WORK, ASK_SECONDS, REMIND_HOUR, DAY_START_HOUR
    idle_minutes = minutes(settings, "idleMinutes")
    remote_gap_minutes = minutes(settings, "remoteGapMinutes")
    ignored = settings.get("ignoredApps")
    remote_work = settings.get("remoteWork")
    IDLE_SECONDS = 60 * idle_minutes if idle_minutes else int(os.environ.get("PERSONALE_IDLE_SECONDS", "180"))
    REMOTE_GAP_SECONDS = 60 * (remote_gap_minutes or int(os.environ.get("PERSONALE_REMOTE_GAP_MINUTES", "10")))
    IGNORED_APPS = frozenset(app.casefold() for app in ignored if isinstance(app, str)) if isinstance(ignored, list) else frozenset()
    REMIND_HOUR = hour(settings, "remindAtHour", 0)
    DAY_START_HOUR = hour(settings, "dayStartHour", 4)
    ASK_SECONDS = 60 * (minutes(settings, "askAfterMinutes", low=0) or 0)
    REMOTE_WORK = remote_work if isinstance(remote_work, bool) else True


apply_settings(read_settings() or {})
POLL_SECONDS = 2
QUIET_POLL_SECONDS = 10
MIN_CHECK_SECONDS = 1
REMOTE_POLL_SECONDS = 10
SUSPEND_GAP_SECONDS = 30
MIN_OPEN_SECONDS = 15 * 60
RETRY_SECONDS = 5 * 60
HEARTBEAT_SECONDS = 10 * 60
MAX_PENDING_EVENTS = 20_000
MAX_EVENTS_PER_FLUSH = 200

REVERSE_DNS = re.compile(r"^(?:com|org|net|io|dev|app)\.(?:[^.]+\.)*?([^.]+)(?:\.(?i:desktop|client|app))?$")
WEB_APP = re.compile(r"^(?:brave|chrome|chromium|msedge)-(.+?)__")
TITLE_NOISE = re.compile(r"^(?:[^\w#@\"'(\[]+|\(\d+\+?\)\s*)+")


def app_name(window_class):
    if window_class == t3code.WINDOW_CLASS:
        return t3code.APP
    match = WEB_APP.match(window_class) or REVERSE_DNS.match(window_class)
    return match.group(1) if match else window_class


def clean_title(title):
    return TITLE_NOISE.sub("", title).strip() or title.strip()


def iso(timestamp):
    moment = datetime.datetime.fromtimestamp(timestamp, datetime.timezone.utc)
    return moment.isoformat(timespec="milliseconds").replace("+00:00", "Z")


def duration(seconds):
    hours, rest = divmod(int(seconds) // 60, 60)
    return f"{hours}h {rest:02}m" if hours else f"{rest}m"


def ask_about(started_at, ended_at):
    """Asks once what the user did while away. A click opens the day review."""
    if not ASK_SECONDS or ended_at - started_at < ASK_SECONDS:
        return
    start, end = (datetime.datetime.fromtimestamp(at).strftime("%H:%M") for at in (started_at, ended_at))
    notify(f"Away {start} – {end}", "Was it work, for example a call?", "Add work", f"break:{iso(started_at)}")


def notify(title, text, action, page):
    command = ["notify-send", "--app-name=Personale", "--icon=personale", "--expire-time=30000", f"--action=open={action}", title, text]

    def ask():
        try:
            if subprocess.run(command, capture_output=True, text=True, timeout=600).stdout.strip() == "open":
                subprocess.Popen(["personale-app", page], start_new_session=True)
        except (OSError, subprocess.TimeoutExpired) as error:
            print(f"cannot show a notification: {error}", file=sys.stderr, flush=True)

    threading.Thread(target=ask, daemon=True).start()


class Reminder:
    """Once a day, after the chosen hour, tells how much time has no client."""

    def __init__(self, load, show=notify, path=None):
        self.load = load
        self.show = show
        self.path = path
        self.done_on = self.read()
        self.next_try = 0

    def read(self):
        try:
            with open(self.path or os.devnull, encoding="utf-8", errors="replace") as file:
                return file.read().strip()
        except OSError:
            return ""

    def finish(self, day):
        self.done_on = day
        if self.path is None:
            return
        try:
            os.makedirs(os.path.dirname(self.path), exist_ok=True)
            with open(self.path, "w", encoding="utf-8") as file:
                file.write(day)
        except OSError as error:
            print(f"cannot keep the day of the reminder: {error}", file=sys.stderr, flush=True)

    def check(self, now):
        moment = datetime.datetime.fromtimestamp(now)
        if not REMIND_HOUR or moment.hour < REMIND_HOUR or self.done_on == moment.date().isoformat() or now < self.next_try:
            return
        try:
            seconds = self.load((moment - datetime.timedelta(hours=DAY_START_HOUR)).date())
        except (OSError, ValueError, KeyError) as error:
            print(f"cannot read the day: {error}", file=sys.stderr, flush=True)
            self.next_try = now + RETRY_SECONDS
            return
        self.finish(moment.date().isoformat())
        if seconds >= MIN_OPEN_SECONDS:
            self.show(f"{duration(seconds)} need a client", "Two minutes now save a guess at the end of the month.", "Review", "review")


class Tracker:
    def __init__(self, send, returned=lambda started_at, ended_at: None):
        self.send = send
        self.returned = returned
        self.window = None
        self.started_at = None
        self.idle_since = None
        self.last_tick = None
        self.remote_at = None
        self.closed_at = 0

    def tick(self, now, window):
        if self.idle_since is not None:
            self.last_tick = now
            return
        if self.last_tick is not None and now - self.last_tick > SUSPEND_GAP_SECONDS:
            self.close(self.last_tick)
            if now - self.last_tick >= IDLE_SECONDS:
                self.idle_since = max(self.last_tick, self.closed_at)
                self.resumed(now)
        self.last_tick = now
        if window is None:
            self.close(now)
        elif self.window is None or window[0] != self.window[0] or now - self.started_at > HEARTBEAT_SECONDS:
            self.open(now, window)
        elif window[1] != self.window[1]:
            self.retitle(now, window)

    def retitle(self, now, window):
        self.window = window
        self.send("/api/events/title", self.describe(now))

    def open(self, now, window):
        if self.window is not None:
            self.closed_at = now
        self.window, self.started_at = window, now
        self.send("/api/events", self.describe(now))

    def describe(self, now):
        window_class, title = self.window
        return {"appName": app_name(window_class), "bundleId": window_class, "windowTitle": title, "timestamp": iso(now)}

    def close(self, at):
        if self.window is None:
            return
        self.closed_at = max(at, self.started_at)
        self.send("/api/events/close", {"timestamp": iso(self.closed_at), "bundleId": self.window[0],
                                        "sessionStartedAt": iso(self.started_at)})
        self.window = None

    def idled(self, since):
        if self.idle_since is None:
            at = min(since, self.last_tick or since)
            self.close(at)
            self.idle_since = max(at, self.closed_at)

    def resumed(self, now):
        if self.idle_since is None:
            return
        self.end_remote()
        self.returned(self.idle_since, now)
        self.away_until(now)
        self.idle_since = None

    def away_until(self, now):
        self.send("/api/events/idle", {"startedAt": iso(self.idle_since), "endedAt": iso(now)})
        self.idle_since = now

    def remote(self, now, actions):
        for at, title in actions:
            if at <= max(self.idle_since, self.remote_at or 0) or at > now:
                continue
            self.end_remote_after_gap(at)
            window = (t3code.WINDOW_CLASS, title)
            if self.window is None:
                self.away_until(at)
                self.open(at, window)
            elif at - self.started_at > HEARTBEAT_SECONDS:
                self.open(at, window)
            elif title != self.window[1]:
                self.retitle(at, window)
            self.remote_at = at
        self.end_remote_after_gap(now)

    def end_remote_after_gap(self, now):
        if self.remote_at is not None and now - self.remote_at > REMOTE_GAP_SECONDS:
            self.end_remote()

    def end_remote(self):
        if self.window is not None and self.remote_at is not None:
            self.close(self.remote_at)
            self.idle_since = self.remote_at
        self.remote_at = None

    def stop(self, now):
        self.end_remote()
        self.close(now)


class Outbox:
    def __init__(self, base_url, path=None):
        self.base_url = base_url
        self.path = path
        self.http = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        self.pending = collections.deque(self.load(), maxlen=MAX_PENDING_EVENTS)
        self.on_disk = bool(self.pending)
        self.changed = False
        self.online = True

    def load(self):
        if self.path is None:
            return []
        events = []
        damaged = False
        try:
            with open(self.path, encoding="utf-8", errors="replace") as file:
                for line in file:
                    try:
                        path, body = json.loads(line)
                        events.append((path, body.encode()))
                    except (ValueError, TypeError, AttributeError):
                        damaged = True
            if damaged:
                print(f"some unsent events are damaged, see {self.path}.damaged", file=sys.stderr, flush=True)
                shutil.copy2(self.path, self.path + ".damaged")
        except FileNotFoundError:
            pass
        except OSError as error:
            print(f"cannot read unsent events: {error}", file=sys.stderr, flush=True)
        return events

    def save(self):
        if self.path is None or not self.changed or not (self.pending or self.on_disk):
            return
        try:
            if self.pending:
                os.makedirs(os.path.dirname(self.path), exist_ok=True)
                new = os.open(self.path + ".new", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
                with open(new, "w", encoding="utf-8") as file:
                    file.writelines(json.dumps([path, body.decode()]) + "\n" for path, body in self.pending)
                    file.flush()
                    os.fsync(file.fileno())
                os.replace(self.path + ".new", self.path)
            else:
                os.unlink(self.path)
            self.on_disk = bool(self.pending)
            self.changed = False
        except OSError as error:
            print(f"cannot keep unsent events: {error}", file=sys.stderr, flush=True)

    def add(self, path, payload):
        self.pending.append((path, json.dumps(payload).encode()))
        self.changed = True

    def flush(self, limit=MAX_EVENTS_PER_FLUSH):
        self.send(limit)
        self.save()

    def send(self, limit):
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
            self.changed = True
            self.report(True)

    def open_seconds(self, date):
        path = f"/api/clients/report?from={date}&to={date}&dayStartHour={DAY_START_HOUR}&unmatchedLimit=0"
        with self.http.open(self.base_url + path, timeout=5) as answer:
            return json.load(answer)["unmatchedSeconds"]

    def report(self, online):
        if online != self.online:
            print("backend reachable" if online else "backend unreachable, keeping events", flush=True)
        self.online = online


class Hyprland:
    WINDOW_EVENTS = (b"activewindow", b"windowtitle", b"closewindow")

    def __init__(self):
        self.events = None

    def socket_path(self, name=".socket.sock"):
        root = os.path.join(os.environ["XDG_RUNTIME_DIR"], "hypr")
        own = os.path.join(root, os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "-"), name)
        if os.path.exists(own):
            return own
        return max(glob.glob(os.path.join(root, "*", name)), key=os.path.getmtime, default=None)

    def event_sockets(self):
        if self.events is None and (path := self.socket_path(".socket2.sock")):
            connection = socket.socket(socket.AF_UNIX)
            try:
                connection.connect(path)
                self.events = connection
            except OSError:
                connection.close()
        return [self.events] if self.events else []

    def window_changed(self):
        try:
            data = self.events.recv(65536)
        except OSError:
            data = b""
        if not data:
            self.events.close()
            self.events = None
            return True
        return any(line.startswith(self.WINDOW_EVENTS) for line in data.split(b"\n"))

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
        if not window.get("class") or window["class"].casefold() in IGNORED_APPS:
            return None
        return window["class"], clean_title(window.get("title", ""))


class WaylandIdle:
    """Minimal client for the ext-idle-notify-v1 protocol."""

    DISPLAY, REGISTRY, SYNC, SEAT, NOTIFIER, PRESENCE, INPUT = range(1, 8)

    def __init__(self, seconds):
        self.connection = socket.socket(socket.AF_UNIX)
        self.connection.connect(self.socket_path())
        self.buffer = b""
        self.request(self.DISPLAY, 1, struct.pack("=I", self.REGISTRY))
        self.request(self.DISPLAY, 0, struct.pack("=I", self.SYNC))
        found = self.read_globals()
        for interface, wanted, object_id in (("wl_seat", 1, self.SEAT), ("ext_idle_notifier_v1", 2, self.NOTIFIER)):
            if interface not in found:
                raise RuntimeError(f"the compositor does not offer {interface}")
            name, version = found[interface]
            version = min(version, wanted)
            self.request(self.REGISTRY, 0, struct.pack("=I", name) + self.string(interface)
                         + struct.pack("=II", version, object_id))
        self.has_input = version == 2
        for opcode, notification in ((1, self.PRESENCE), (2, self.INPUT))[:version]:
            self.request(self.NOTIFIER, opcode, struct.pack("=III", notification, seconds * 1000, self.SEAT))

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
                    version, = struct.unpack_from("=I", body, len(body) - 4)
                    found.setdefault(body[8:8 + length - 1].decode(), (name, version))

    def changes(self):
        for object_id, opcode, _ in self.messages():
            if object_id in (self.PRESENCE, self.INPUT):
                yield object_id, opcode == 0


def remote_source():
    return t3code.T3Code(None if REMOTE_WORK else os.devnull + "/off")


class Presence:
    """Combines local input, idle inhibitors and remote work into one timeline."""

    def __init__(self, tracker, idle, remote):
        self.tracker = tracker
        self.idle = idle
        self.remote = remote
        self.no_input_since = None
        self.next_remote_check = 0
        self.last_error = None

    def update(self, now):
        for source, is_idle in self.idle.changes():
            if is_idle:
                if self.no_input_since is None:
                    self.no_input_since = now - IDLE_SECONDS
                if source == self.idle.PRESENCE:
                    self.tracker.idled(now - IDLE_SECONDS)
            elif source == self.idle.INPUT or not self.idle.has_input:
                self.no_input_since = None
                self.tracker.resumed(now)

    def reload(self):
        idle_seconds = IDLE_SECONDS
        settings = read_settings()
        if settings is None:
            return
        apply_settings(settings)
        self.remote = remote_source()
        if IDLE_SECONDS != idle_seconds:
            self.idle.connection.close()
            self.idle = WaylandIdle(IDLE_SECONDS)

    def remote_actions(self):
        try:
            actions = self.remote.actions_since(self.no_input_since)
            self.last_error = None
            return actions
        except sqlite3.Error as error:
            if str(error) != self.last_error:
                print(f"cannot read T3 Code: {error}", file=sys.stderr, flush=True)
            self.last_error = str(error)
            return []

    def check_remote(self, now):
        if self.no_input_since is None or now < self.next_remote_check:
            return
        self.next_remote_check = now + REMOTE_POLL_SECONDS
        actions = self.remote_actions()
        if actions:
            self.tracker.idled(self.no_input_since)
        if self.tracker.idle_since is not None:
            self.tracker.remote(now, actions)


def stop(*_):
    raise SystemExit(0)


def main():
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    outbox = Outbox(BASE_URL, PENDING_PATH)
    tracker = Tracker(outbox.add, ask_about)
    reminder = Reminder(outbox.open_seconds, path=REMINDED_PATH)
    desktop = Hyprland()
    settings_seen = settings_version()
    presence = Presence(tracker, WaylandIdle(IDLE_SECONDS), remote_source())
    print(f"tracking to {BASE_URL}, idle after {IDLE_SECONDS}s", flush=True)
    try:
        checked_at = 0
        check_at = 0
        while True:
            if presence.no_input_since is None and settings_version() != settings_seen:
                settings_seen = settings_version()
                presence.reload()
                check_at = 0
            events = desktop.event_sockets()
            ready = select.select([presence.idle, *events], [], [], max(0, check_at - time.monotonic()))[0]
            if presence.idle in ready:
                presence.update(time.time())
                check_at = 0
            elif ready and desktop.window_changed():
                check_at = min(check_at, checked_at + MIN_CHECK_SECONDS)
            if time.monotonic() < check_at:
                continue
            presence.check_remote(time.time())
            try:
                window = desktop.active_window() if tracker.idle_since is None else None
            except (OSError, ValueError):
                window = None
            tracker.tick(time.time(), window)
            outbox.flush()
            if window and outbox.online:
                reminder.check(time.time())
            checked_at = time.monotonic()
            check_at = checked_at + (QUIET_POLL_SECONDS if events and outbox.online else POLL_SECONDS)
    finally:
        tracker.stop(time.time())
        outbox.flush(limit=MAX_PENDING_EVENTS)


if __name__ == "__main__":
    main()
