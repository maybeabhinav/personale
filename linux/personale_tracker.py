#!/usr/bin/env python3
"""Linux activity tracker for Personale. Supports Hyprland. Standard library only."""

import collections
import contextlib
import datetime
import fcntl
import functools
import glob
import http.client
import json
import os
import queue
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
LOCK_PATH = os.path.join(os.path.dirname(PENDING_PATH), "tracker.lock")
ALIVE_PATH = os.path.join(os.path.dirname(PENDING_PATH), "alive")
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
    global IDLE_SECONDS, REMOTE_GAP_SECONDS, IGNORED_APPS, REMOTE_WORK, ASK_SECONDS, REMIND_HOUR, DAY_START_HOUR, SKIP_PRIVATE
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
    SKIP_PRIVATE = settings.get("privateWindows") == "skip"


apply_settings(read_settings() or {})
POLL_SECONDS = 2
QUIET_POLL_SECONDS = 10
MIN_CHECK_SECONDS = 0.25
REMOTE_POLL_SECONDS = 10
SUSPEND_GAP_SECONDS = 30
MIN_OPEN_SECONDS = 15 * 60
RETRY_SECONDS = 5 * 60
HEARTBEAT_SECONDS = 4 * 60
LONGEST_SILENCE_SECONDS = 5 * 60
FOLDER_SECONDS = 0.5
LOCAL_ACTION_SECONDS = 5
ALIVE_SECONDS = 30
REFUSED_SECONDS = 10 * 60
MAX_EVENTS_PER_FLUSH = 200
MAX_FLUSH_SECONDS = 5
MAX_PROCESSES = 100
TERMINALS = frozenset(("foot", "kitty", "alacritty", "ghostty", "wezterm-gui", "konsole", "gnome-terminal-", "kgx", "ptyxis", "ptyxis-agent",
                       "xterm", "urxvt", "st", "tilix", "terminator", "xfce4-terminal", "rio", "warp", "contour"))
EDITORS = frozenset(("code", "code-oss", "codium", "cursor", "windsurf", "zed", "zed-editor", "sublime_text", "emacs", "gvim", "neovide"))
MULTIPLEXERS = ("zellij", "screen")
PRIVATE = "\0private"
PRIVATE_TABS = ("New Incognito Tab", "New Private Tab", "Neuer Inkognitotab", "Neuer privater Tab", "Nouvel onglet de navigation privée",
                "Nueva pestaña de incógnito", "Nueva pestaña privada", "Nieuw incognitotabblad", "New InPrivate tab", "Nowa karta incognito", "Nowa karta prywatna",
                "Novo separador anónimo", "Nova guia privada")

REVERSE_DNS = re.compile(r"^(?:com|org|net|io|dev|app)\.(?:[^.]+\.)*?([^.]+)(?:\.(?i:desktop|client|app))?$")
WEB_APP = re.compile(r"^(?:brave|chrome|chromium|msedge)-(.+?)__")
CHROMIUM = re.compile(r"^(?:brave|chromium|google-chrome|microsoft-edge)", re.IGNORECASE)
PRIVATE_TAB = re.compile(rf"^(?:{'|'.join(PRIVATE_TABS)})\s+- (?:Brave|Chromium|Google Chrome|Microsoft\W+Edge)|.*\[InPrivate\](?: - Microsoft\W+Edge)?$")
PRIVATE_FIREFOX = re.compile(r"(?:^|— )(?:Mozilla Firefox|Firefox Nightly|Firefox Developer Edition|LibreWolf|Zen Browser|Mullvad Browser)\s[^—]*\S$")
TITLE_COUNTER = re.compile(r"\d{1,2}(?::\d{2}){1,2}|\d{1,3}(?:[.,]\d+)?\s?%")
TITLE_NOISE = re.compile(r"^(?:[^\w#@\"'(\[]+|\(\d+\+?\)\s*)+")


def app_name(window_class):
    if window_class == t3code.WINDOW_CLASS:
        return t3code.APP
    match = WEB_APP.match(window_class) or REVERSE_DNS.match(window_class)
    return match.group(1) if match else window_class


def clean_title(title):
    return TITLE_NOISE.sub("", title).strip() or title.strip()


def is_private(window):
    return window[1] == PRIVATE


def steady(window):
    """A clock or a percentage that runs in a title does not make another title."""
    return TITLE_COUNTER.sub("", window[1]), *window[2:]


def iso(timestamp):
    moment = datetime.datetime.fromtimestamp(timestamp, datetime.timezone.utc)
    return moment.isoformat(timespec="milliseconds").replace("+00:00", "Z")


def duration(seconds):
    hours, rest = divmod(int(seconds) // 60, 60)
    return f"{hours}h {rest:02}m" if hours else f"{rest}m"


def ask_about(started_at, ended_at, seen_seconds):
    """Asks once what the user did while away. Sleep and a changed clock are not in the seen time, so they alone never ask."""
    if not ASK_SECONDS or seen_seconds < ASK_SECONDS:
        return
    start, end = (datetime.datetime.fromtimestamp(at).strftime("%H:%M") for at in (started_at, ended_at))
    notify(f"Away {start} – {end}", "Was it work, for example a call?", "Add work", f"break:{iso(started_at)}")


def notify(title, text, action, page):
    command = ["notify-send", "--app-name=Personale", "--icon=personale", "--urgency=normal", "--hint=string:desktop-entry:personale",
               "--hint=boolean:suppress-sound:true", f"--action=open={action}", title, text]

    def ask():
        try:
            if subprocess.run(command, capture_output=True, text=True, timeout=600).stdout.strip() == "open":
                subprocess.Popen(["personale-app", page], start_new_session=True).wait()
        except (OSError, subprocess.TimeoutExpired) as error:
            print(f"cannot show a notification: {error}", file=sys.stderr, flush=True)

    threading.Thread(target=ask, daemon=True).start()


class Reminder:
    """Once per Personale day, after the chosen hour, tells how much time has no client. The day starts at the day start hour."""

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
        moment = datetime.datetime.fromtimestamp(now) - datetime.timedelta(hours=DAY_START_HOUR)
        day = moment.date().isoformat()
        if not REMIND_HOUR or moment.hour < (REMIND_HOUR - DAY_START_HOUR) % 24 or self.done_on == day or now < self.next_try:
            return
        try:
            seconds = self.load(day)
        except (OSError, http.client.HTTPException, ValueError, KeyError) as error:
            print(f"cannot read the day: {error}", file=sys.stderr, flush=True)
            self.next_try = now + RETRY_SECONDS
            return
        self.finish(day)
        if seconds >= MIN_OPEN_SECONDS:
            self.show(f"{duration(seconds)} need a client", "Two minutes now save a guess at the end of the month.", "Review", f"review:{day}")


class Tracker:
    def __init__(self, send, returned=lambda started_at, ended_at, seen_seconds: None):
        self.send = send
        self.returned = returned
        self.window = None
        self.started_at = None
        self.idle_since = None
        self.is_pause = False
        self.unseen_seconds = 0
        self.last_tick = None
        self.remote_at = None
        self.point = None
        self.no_input_since = None
        self.closed_at = 0
        self.counts_from = None
        self.alive_at = 0

    def tick(self, now, window):
        self.follow_clock(now)
        if self.idle_since is None:
            self.follow(now, window)
        else:
            self.skip_jump(now)
        self.last_tick = now
        self.report_alive(now)

    def follow_clock(self, now):
        """A clock that was set back must not take away the time before."""
        if self.last_tick is not None and self.last_tick - now > SUSPEND_GAP_SECONDS:
            self.close(self.last_tick)
            self.closed_at, self.counts_from, self.last_tick = 0, now, now
            self.no_input_since = self.no_input_since and now

    def last_awake(self, now):
        """After a sleep nobody has looked yet, so the last look counts."""
        return now if self.last_tick is None or now - self.last_tick <= SUSPEND_GAP_SECONDS else self.last_tick

    def skip_jump(self, now):
        if self.last_tick is not None and now - self.last_tick > SUSPEND_GAP_SECONDS:
            self.is_pause = False
            self.unseen_seconds += now - self.last_tick

    def report_alive(self, now):
        if self.window is None and not 0 <= now - self.alive_at <= HEARTBEAT_SECONDS:
            self.send("/api/events/close", {"timestamp": iso(now)})
        elif self.window is None:
            return
        self.alive_at = now

    def follow(self, now, window):
        if self.counts_from is None:
            self.counts_from = now
        if self.last_tick is not None and now - self.last_tick > SUSPEND_GAP_SECONDS:
            self.close(self.last_tick)
            self.no_input_since = self.no_input_since and now
            if now - self.last_tick >= IDLE_SECONDS:
                self.idle_since = max(self.last_tick, self.closed_at)
                self.resumed(now)
        if window is None:
            self.close(now)
        elif self.window is None or window[0] != self.window[0] or is_private(window) != is_private(self.window) or now - self.started_at > HEARTBEAT_SECONDS:
            self.open(now, window)
        elif steady(window) != steady(self.window):
            self.retitle(now, window)

    def report_no_input(self, until):
        """Time that counts although nobody touches the computer, for example a call. Only the user knows if it was a break."""
        if self.window is not None and self.no_input_since is not None and until - self.no_input_since >= IDLE_SECONDS:
            self.send("/api/events/no-input", {"startedAt": iso(self.no_input_since), "endedAt": iso(until)})

    def untouched(self, since):
        if self.idle_since is None:
            self.no_input_since = since

    def touched(self, now):
        self.report_no_input(self.last_awake(now))
        self.no_input_since = None

    def retitle(self, now, window):
        self.window = window
        self.send("/api/events/title", self.describe(now))

    def open(self, now, window):
        if self.window is not None:
            self.closed_at = now
            self.report_no_input(now)
        self.window, self.started_at = window, now
        remote_gap = REMOTE_GAP_SECONDS if window[0] == t3code.WINDOW_CLASS else 0
        self.send("/api/events", {**self.describe(now), "maxSeconds": LONGEST_SILENCE_SECONDS + remote_gap})

    def describe(self, now):
        window_class, title, folder, thread, *_ = *self.window, None, None
        event = {"appName": app_name(window_class), "bundleId": window_class, "timestamp": iso(now)}
        event |= {"privateWindow": True} if is_private(self.window) else {"windowTitle": title}
        return event | ({"enrichedContext": folder} if folder else {}) | ({"threadId": thread} if thread else {})

    def close(self, at):
        if self.window is None:
            return
        self.report_no_input(at)
        self.closed_at = at
        self.send("/api/events/close", {"timestamp": iso(self.closed_at), "bundleId": self.window[0],
                                        "sessionStartedAt": iso(self.started_at)})
        self.window = None

    def idled(self, since, is_locked=False):
        """The window can have changed after the last input. The server ends every session at the time of the close."""
        if self.idle_since is None:
            at = max(min(since, self.last_tick or since), self.counts_from or 0)
            self.close(at)
            self.idle_since = max(at, self.closed_at)
            self.no_input_since = None
            self.is_pause = True
        self.is_pause = self.is_pause and not is_locked

    def resumed(self, now):
        if self.idle_since is None:
            return
        self.skip_jump(now)
        self.end_remote()
        away = self.idle_since, now, now - self.idle_since - self.unseen_seconds
        self.away_until(now)
        self.returned(*away)
        self.idle_since = None
        self.last_tick = now

    def away_until(self, now):
        """Only a pause without a lock, sleep, work on another device or a stop has a cause."""
        self.send("/api/events/idle", {"startedAt": iso(self.idle_since), "endedAt": iso(now)} | ({"cause": "input"} if self.is_pause else {}))
        self.is_pause = False
        self.idle_since = self.counts_from = now
        self.unseen_seconds = 0

    def remote(self, now, actions):
        """One action is a point without a length. The time since it counts when the next one comes soon enough."""
        for at, title, *thread in actions:
            if at <= max(self.idle_since, self.remote_at or 0) or at > now:
                continue
            self.end_remote_after_gap(at)
            window = (t3code.WINDOW_CLASS, title, None, *thread)
            if self.remote_at is None:
                self.is_pause = False
                self.away_until(at)
                self.open(at, window)
                self.close(at)
                self.point = at, window
                self.remote_at = at
                continue
            if self.window is None:
                self.open(*self.point)
            if at - self.started_at > HEARTBEAT_SECONDS:
                self.open(at, window)
            elif window != self.window:
                self.retitle(at, window)
            self.remote_at = at
            self.unseen_seconds = 0
        self.end_remote_after_gap(now)

    def end_remote_after_gap(self, now):
        if self.remote_at is not None and now - self.remote_at > REMOTE_GAP_SECONDS:
            self.end_remote()

    def end_remote(self):
        if self.window is not None and self.remote_at is not None:
            self.close(self.remote_at)
            self.idle_since = self.remote_at
        self.remote_at = None

    def worked_until(self):
        """Where the open session ends if nothing more comes from this tracker."""
        return None if self.window is None else self.remote_at or self.last_tick

    def stop(self, now):
        self.follow_clock(now)
        self.end_remote()
        self.close(self.last_awake(now))
        if self.idle_since is not None:
            self.is_pause = False
            self.away_until(now)


def is_sign_of_life(event):
    """A close without a window stores nothing, so its answer does not say that the server can store."""
    path, body = event
    return path == "/api/events/close" and "bundleId" not in json.loads(body)


class Outbox:
    def __init__(self, base_url, path=None):
        self.base_url = base_url
        self.path = path
        self.http = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        self.pending = collections.deque(self.load(path))
        self.in_file = None if self.pending else 0
        self.online = True
        self.failing = None
        self.next_try = 0
        self.flushing = threading.Lock()
        self.wake = threading.Event()

    @staticmethod
    def load(name):
        if name is None:
            return []
        events = []
        damaged = False
        try:
            with open(name, encoding="utf-8", errors="replace") as file:
                for line in file:
                    try:
                        path, body = json.loads(line)
                        if not path.startswith("/api/"):
                            raise ValueError(path)
                        events.append((path, body.encode()))
                    except (ValueError, TypeError, AttributeError):
                        damaged = True
            if damaged:
                print(f"some unsent events are damaged, see {name}.damaged", file=sys.stderr, flush=True)
                shutil.copy2(name, name + ".damaged")
        except FileNotFoundError:
            pass
        except OSError as error:
            print(f"cannot read unsent events: {error}", file=sys.stderr, flush=True)
        return events

    def save(self):
        """The file holds the first `in_file` pending events. Later ones go to its end. None says that it must be written anew."""
        unsent = list(self.pending)
        if self.path is None or self.in_file == len(unsent):
            return
        try:
            if not unsent:
                with contextlib.suppress(FileNotFoundError):
                    os.unlink(self.path)
            elif self.in_file:
                self.write(self.path, os.O_APPEND, unsent[self.in_file:])
            else:
                os.makedirs(os.path.dirname(self.path), exist_ok=True)
                self.write(self.path + ".new", os.O_TRUNC, unsent)
                os.replace(self.path + ".new", self.path)
            self.in_file = len(unsent)
        except OSError as error:
            self.in_file = None
            print(f"cannot keep unsent events: {error}", file=sys.stderr, flush=True)

    @staticmethod
    def write(name, how, events):
        """All of the events or none, so that a full disk leaves no half line before the next one."""
        lines = "".join(json.dumps([path, body.decode()]) + "\n" for path, body in events).encode()
        with open(os.open(name, os.O_WRONLY | os.O_CREAT | how, 0o600), "ab", buffering=0) as file:
            start = file.tell()
            if file.write(lines) < len(lines):
                os.ftruncate(file.fileno(), start)
                raise OSError("the disk is full")
            os.fsync(file.fileno())

    def add(self, path, payload):
        self.pending.append((path, json.dumps(payload).encode()))
        self.wake.set()

    def flush(self, limit=MAX_EVENTS_PER_FLUSH):
        with self.flushing:
            self.send(limit)
            self.save()

    def send(self, limit):
        self.take_refused_back()
        until = time.monotonic() + MAX_FLUSH_SECONDS
        for _ in range(limit):
            if not self.pending or time.monotonic() > until:
                return
            event = self.pending[0]
            status = self.post(event)
            if status == 200:
                self.drop(event)
            elif status is None or not self.may_pass(event, status) or not self.pass_refused():
                self.failing = self.failing if status else None
                return self.report(False)
            self.report(True)

    def post(self, event):
        """The status of the answer, or None when no answer came."""
        path, body = event
        request = urllib.request.Request(self.base_url + path, body, {"Content-Type": "application/json"})
        try:
            self.http.open(request, timeout=2).close()
            return 200
        except urllib.error.HTTPError as error:
            return error.code
        except (OSError, http.client.HTTPException):
            return None

    def drop(self, event):
        with contextlib.suppress(ValueError):
            self.pending.remove(event)
        self.in_file = None

    def may_pass(self, event, status):
        """A server that calls the event a bad request will not change its mind. Every other refusal can be the fault of the server for a while."""
        if self.failing is not event:
            self.failing, self.next_try = event, time.monotonic() + (0 if status == 400 else REFUSED_SECONDS)
        if time.monotonic() < self.next_try or len(self.pending) < 2:
            return False
        self.next_try = time.monotonic() + REFUSED_SECONDS
        return True

    def pass_refused(self):
        """An event is at fault only when a later one is stored while it still fails. Until then all of them wait in order."""
        refused = []
        for event in list(self.pending)[:MAX_EVENTS_PER_FLUSH]:
            if refused and is_sign_of_life(event):
                continue
            status = self.post(event)
            if status is None:
                return False
            if status == 200:
                break
            refused.append(event)
        else:
            return False
        self.drop(event)
        for event in refused:
            status = self.post(event)
            if status is None or status != 200 and not self.set_aside(event, status):
                return False
            self.drop(event)
        return True

    def set_aside(self, event, status):
        print(f"backend rejected {event[0]}: HTTP {status}", file=sys.stderr, flush=True)
        if self.path is None:
            return True
        try:
            self.write(f"{self.path}.refused", os.O_APPEND, [event])
        except OSError as error:
            print(f"cannot keep a refused event: {error}", file=sys.stderr, flush=True)
            return False
        return True

    def take_refused_back(self):
        """The app asks with an empty file. The refused events are older than all others, so they go first."""
        if self.path is None or not os.path.exists(f"{self.path}.retry"):
            return
        refused = self.load(f"{self.path}.refused")
        try:
            os.unlink(f"{self.path}.retry")
            self.pending.extendleft(reversed(refused))
            self.in_file = None
            self.save()
            if refused and self.in_file is not None:
                os.unlink(f"{self.path}.refused")
        except OSError as error:
            print(f"cannot take the refused events back: {error}", file=sys.stderr, flush=True)

    def open_seconds(self, date):
        path = f"/api/clients/report?from={date}&to={date}&dayStartHour={DAY_START_HOUR}&unmatchedLimit=0"
        with self.http.open(self.base_url + path, timeout=5) as answer:
            return json.load(answer)["unmatchedSeconds"]

    def report(self, online):
        if online != self.online:
            print("backend reachable" if online else "backend stores nothing, keeping events", flush=True)
        self.online = online


def process_name(pid):
    try:
        with open(f"/proc/{pid}/comm", encoding="utf-8", errors="replace") as file:
            return file.read().strip()
    except OSError:
        return ""


def child_processes(pid):
    children = []
    for path in glob.glob(f"/proc/{pid}/task/*/children"):
        with contextlib.suppress(OSError), open(path, encoding="ascii") as file:
            children += map(int, file.read().split())
    return children


def terminal_state(pid):
    """The session of a process, the number of its terminal and the process group that works in it."""
    try:
        with open(f"/proc/{pid}/stat", encoding="utf-8", errors="replace") as file:
            _, _, _, session, terminal, foreground = file.read().rpartition(")")[2].split()[:6]
        return int(session), int(terminal), int(foreground)
    except (OSError, ValueError):
        return 0, 0, 0


def working_folder(pid):
    try:
        folder = os.readlink(f"/proc/{pid}/cwd")
    except OSError:
        return None
    return folder if folder.startswith("/") and not folder.endswith(" (deleted)") else None


real_path = functools.cache(os.path.realpath)


def short_path(folder):
    home = real_path(os.path.expanduser("~"))
    return "~" + folder[len(home):] if (folder + "/").startswith(home + "/") else folder


def repository(folder):
    while short_path(folder) not in ("~", "/"):
        if os.path.exists(os.path.join(folder, ".git")):
            return folder
        folder = os.path.dirname(folder)
    return None


def main_repository(root):
    """The repository of a linked worktree. The .git file of a worktree names a folder that names the repository."""
    try:
        with open(os.path.join(root, ".git"), encoding="utf-8") as file:
            git = os.path.join(root, file.read().removeprefix("gitdir:").strip())
        with open(os.path.join(git, "commondir"), encoding="utf-8") as file:
            common = os.path.normpath(os.path.join(git, file.read().strip()))
    except (OSError, ValueError):
        return root
    return os.path.dirname(common) if os.path.basename(common) == ".git" else root


def describe_folder(folder):
    """The name of a repository is in its path once, so that the server knows where the repository starts."""
    root = repository(folder)
    if root is not None and main_repository(root) != root:
        folder = root = main_repository(root)
    if root is None:
        return None if short_path(folder) in ("~", "/") else short_path(folder)
    name = os.path.basename(root)
    return f"{name}: {short_path(root if folder.split('/').count(name) > 1 else folder)}"


def tmux_folder(client):
    """The folder of the pane that a tmux client shows. A tmux with its own socket does not answer, so its folder is not known."""
    try:
        clients = subprocess.run(["tmux", "list-clients", "-F", "#{client_pid} #{pane_current_path}"], capture_output=True, text=True,
                                 errors="replace", timeout=FOLDER_SECONDS).stdout.splitlines()
    except (OSError, subprocess.TimeoutExpired):
        return None
    folders = [folder for pid, _, folder in (line.partition(" ") for line in clients) if pid == str(client)]
    return folders[0] if len(folders) == 1 and folders[0].startswith("/") else None


class Folders:
    """The project folder of a terminal or editor window: where its shells work. It reads no arguments and no files of the user."""

    def __init__(self):
        self.answers = {}
        self.questions = None

    def of(self, window, title):
        folder = self.find(window.get("pid"), title)
        return self.describe(folder) if folder else None

    def describe(self, folder):
        """A drive that does not answer has no folder. The next look takes the late answer and does not wait again."""
        is_new = folder not in self.answers
        if is_new:
            self.answers[folder] = queue.SimpleQueue()
            self.ask(folder, self.answers[folder])
        try:
            found = self.answers[folder].get(timeout=FOLDER_SECONDS if is_new else 0)
        except queue.Empty:
            if is_new:
                self.questions.put(None)
                self.questions = None
            return None
        del self.answers[folder]
        return found

    def ask(self, folder, answer):
        """One thread reads all folders. When a drive holds it, the next question gets another one, and it ends after its late answer."""
        if self.questions is None:
            self.questions = queue.SimpleQueue()
            threading.Thread(target=self.read_folders, args=(self.questions,), daemon=True).start()
        self.questions.put((folder, answer))

    @staticmethod
    def read_folders(questions):
        for folder, answer in iter(questions.get, None):
            answer.put(describe_folder(folder))

    def find(self, pid, title):
        """The folder that all shells of a terminal share, or else the one whose path is in the title. Editors can have windows without a shell."""
        program = process_name(pid)
        if program not in TERMINALS and (program not in EDITORS or "/" not in title):
            return None
        folders = self.shell_folders(pid)
        if program in TERMINALS and len(folders) == 1:
            return next(iter(folders))
        named = [folder for folder in folders if folder and self.is_named(folder, title)]
        return named[0] if len(named) == 1 else None

    @staticmethod
    def is_named(folder, title):
        return re.search(rf"(?<![\w./~-]){re.escape(short_path(folder))}(?![\w./-])", title)

    @staticmethod
    def shell_folders(pid):
        """None stands for a shell whose folder is not known."""
        folders, waiting = set(), collections.deque([pid])
        for _ in range(MAX_PROCESSES):
            if not waiting:
                return folders
            for child in child_processes(waiting.popleft()):
                session, terminal, foreground = terminal_state(child)
                if session == child and terminal:
                    folders.add(Folders.shell_folder(child, foreground))
                else:
                    waiting.append(child)
        return set()


    @staticmethod
    def shell_folder(shell, foreground):
        program = process_name(foreground)
        if program.startswith("tmux"):
            return tmux_folder(foreground)
        return None if program.startswith(MULTIPLEXERS) else working_folder(foreground) or working_folder(shell)


class Hyprland:
    WINDOW_EVENTS = (b"activewindow", b"windowtitle", b"closewindow")

    def __init__(self):
        self.events = None
        self.unread = b""
        self.private = set()
        self.folders = Folders()

    @classmethod
    def connect(cls, name):
        """To the own instance first. A crashed one can leave its socket behind."""
        root = os.path.join(os.environ["XDG_RUNTIME_DIR"], "hypr")
        own = cls.connect_to(os.path.join(root, os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "-"), name))
        if own is not None:
            return own
        others = sorted(glob.glob(os.path.join(root, "*", name)), key=os.path.getmtime, reverse=True)
        return next(filter(None, map(cls.connect_to, others)), None)

    @staticmethod
    def connect_to(path):
        connection = socket.socket(socket.AF_UNIX)
        connection.settimeout(2)
        try:
            connection.connect(path)
            return connection
        except (FileNotFoundError, ConnectionRefusedError):
            connection.close()
            return None

    def event_sockets(self):
        if self.events is None:
            with contextlib.suppress(OSError):
                self.events = self.connect(".socket2.sock")
        return [self.events] if self.events else []

    def window_changed(self):
        try:
            data = self.events.recv(65536)
        except OSError:
            data = b""
        if not data:
            self.events.close()
            self.events = None
            self.unread = b""
            return True
        *lines, self.unread = (self.unread + data).split(b"\n")
        self.learn_private(lines)
        return any(line.startswith(self.WINDOW_EVENTS) for line in lines)

    def learn_private(self, lines):
        """A private window of Chromium has the title of a normal one, except for its first tab. It stays private until it closes."""
        for line in lines:
            event, _, data = line.decode(errors="replace").partition(">>")
            address, _, title = data.partition(",")
            if event == "windowtitlev2" and PRIVATE_TAB.match(title):
                self.private.add(address)
            elif event == "closewindow":
                self.private.discard(address)

    def ask(self, question):
        connection = self.connect(".socket.sock")
        if connection is None:
            return None
        with connection:
            connection.sendall(question)
            reply = b"".join(iter(lambda: connection.recv(65536), b""))
        return json.loads(reply.decode(errors="replace"), strict=False)

    def is_locked(self):
        """An old Hyprland does not know the question."""
        try:
            return (self.ask(b"j/locked") or {}).get("locked") is True
        except (OSError, ValueError, AttributeError):
            return False

    def active_window(self):
        window = self.ask(b"j/activewindow")
        if not window:
            return None
        name = window.get("class") or window.get("initialClass") or process_name(window.get("pid")) or "unknown"
        if name.casefold() in IGNORED_APPS:
            return None
        title = window.get("title", "")
        if self.is_private(name, window):
            return None if SKIP_PRIVATE else (name, PRIVATE, None)
        return name, clean_title(title), self.folders.of(window, title)


    def is_private(self, name, window):
        """Firefox adds words after its name in the title, in every language."""
        title = window.get("title", "")
        if CHROMIUM.match(name):
            return window.get("address", "").removeprefix("0x") in self.private or any(map(PRIVATE_TAB.match, (title, window.get("initialTitle", ""))))
        return PRIVATE_FIREFOX.search(title) is not None and any(word in name.casefold() for word in ("firefox", "librewolf", "zen", "mullvad"))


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
    """Combines local input, idle inhibitors and remote work into one timeline. Remote work counts only while this machine is idle, so no second
    counts twice and a prompt from a phone never ends a call."""

    def __init__(self, tracker, idle, remote):
        self.tracker = tracker
        self.idle = idle
        self.remote = remote
        self.no_input_since = None
        self.is_locked = False
        self.next_remote_check = 0
        self.last_error = None

    def update(self, now):
        self.tracker.follow_clock(now)
        for source, is_idle in self.idle.changes():
            if is_idle:
                if self.no_input_since is None:
                    self.no_input_since = now - IDLE_SECONDS
                    self.tracker.untouched(self.no_input_since)
                if source == self.idle.PRESENCE:
                    self.tracker.idled(now - IDLE_SECONDS)
            elif source == self.idle.INPUT or not self.idle.has_input:
                self.next_remote_check = 0
                self.check_remote(now)
                self.no_input_since = None
                self.tracker.touched(now)
                if not self.is_locked:
                    self.tracker.resumed(now)

    def lock(self, now, is_locked):
        """Nobody works on a locked screen, also when a video keeps it on. The password is no work."""
        self.tracker.follow_clock(now)
        was_locked, self.is_locked = self.is_locked, is_locked
        if is_locked:
            self.tracker.idled(now, is_locked=True)
        elif was_locked and self.no_input_since is None:
            self.tracker.resumed(now)

    def with_thread(self, now, window):
        if window is None or "t3code" not in window[0].casefold():
            return window
        return *window, self.remote.thread_of(window[1], now)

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
            actions = self.remote.actions_since(self.no_input_since + LOCAL_ACTION_SECONDS)
            self.last_error = None
            return actions
        except sqlite3.Error as error:
            if str(error) != self.last_error:
                print(f"cannot read T3 Code: {error}", file=sys.stderr, flush=True)
            self.last_error = str(error)
            return []

    def check_remote(self, now):
        if self.no_input_since is None or self.tracker.idle_since is None or now < self.next_remote_check:
            return
        self.next_remote_check = now + REMOTE_POLL_SECONDS
        self.tracker.remote(now, self.remote_actions())


def stop(*_):
    raise SystemExit(0)


def only_tracker(path=LOCK_PATH):
    """Two trackers would count away time twice and overwrite each other's unsent events, so the second one waits."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    lock = open(path, "w", encoding="utf-8")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        print("another tracker is running, waiting for its end", flush=True)
        fcntl.flock(lock, fcntl.LOCK_EX)
    return lock


def note_alive(moment, path=ALIVE_PATH):
    """After a crash the last session ends at this time."""
    try:
        with open(path + ".new", "w", encoding="utf-8") as file:
            file.write(iso(moment))
        os.replace(path + ".new", path)
    except OSError as error:
        print(f"cannot note the time: {error}", file=sys.stderr, flush=True)


def last_alive(path=ALIVE_PATH):
    try:
        with open(path, encoding="utf-8") as file:
            text = file.read()
        datetime.datetime.fromisoformat(text)
        return {"aliveAt": text}
    except (OSError, ValueError):
        return {}


def deliver(outbox, reminder, is_present):
    """Runs beside the main loop, so a slow server never delays what the tracker sees."""
    while True:
        outbox.flush()
        if outbox.online and is_present():
            reminder.check(time.time())
        if not (outbox.online and outbox.pending):
            outbox.wake.wait(None if outbox.online else POLL_SECONDS)
        outbox.wake.clear()


def main():
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    lock = only_tracker()
    outbox = Outbox(BASE_URL, PENDING_PATH)
    outbox.add("/api/events/close", {"timestamp": iso(time.time()), **last_alive()})
    tracker = Tracker(outbox.add, ask_about)
    reminder = Reminder(outbox.open_seconds, path=REMINDED_PATH)
    desktop = Hyprland()
    settings_seen = settings_version()
    presence = Presence(tracker, WaylandIdle(IDLE_SECONDS), remote_source())
    print(f"tracking to {BASE_URL}, idle after {IDLE_SECONDS}s", flush=True)
    sender = threading.Thread(target=deliver, args=(outbox, reminder, lambda: tracker.window is not None and tracker.idle_since is None), daemon=True)
    sender.start()
    try:
        checked_at = 0
        check_at = 0
        noted_at = 0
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
            presence.lock(time.time(), desktop.is_locked())
            presence.check_remote(time.time())
            try:
                window = presence.with_thread(time.time(), desktop.active_window()) if tracker.idle_since is None else None
            except (OSError, ValueError):
                window = tracker.window
            tracker.tick(time.time(), window)
            if tracker.window is not None and time.monotonic() - noted_at > ALIVE_SECONDS:
                note_alive(tracker.worked_until())
                noted_at = time.monotonic()
            outbox.wake.set()
            if not sender.is_alive():
                raise RuntimeError("sending has stopped")
            checked_at = time.monotonic()
            check_at = checked_at + (QUIET_POLL_SECONDS if events else POLL_SECONDS)
    finally:
        tracker.stop(time.time())
        outbox.flush(limit=0)
        outbox.flush()
        lock.close()


if __name__ == "__main__":
    main()
