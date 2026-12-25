import contextlib
import datetime
import http.server
import io
import json
import os
import pty
import resource
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path[:0] = map(str, Path(__file__).resolve().parents[:2])

import isolated
import personale_tracker as pt


class CaptureTest(unittest.TestCase):
    def setUp(self):
        self.sent = []
        self.tracker = pt.Tracker(lambda path, payload: self.sent.append((path.rsplit("/", 1)[-1], payload)))

    def kinds(self):
        return [kind for kind, _ in self.sent]

    def test_a_private_window_of_the_same_browser_is_a_window_of_its_own(self):
        self.tracker.tick(1000, ("brave-origin", "Acme"))
        self.tracker.tick(1001, ("brave-origin", pt.PRIVATE, None))
        self.tracker.tick(1002, ("brave-origin", pt.PRIVATE, None))
        self.tracker.tick(1003, ("brave-origin", "Acme"))
        self.assertEqual(self.kinds(), ["events"] * 3)
        self.assertEqual([(p.get("windowTitle"), p.get("privateWindow")) for _, p in self.sent], [("Acme", None), (None, True), ("Acme", None)])

    def causes(self):
        return [p.get("cause") for kind, p in self.sent if kind == "idle"]

    def test_only_a_pause_without_lock_sleep_or_another_device_says_that_there_was_no_input(self):
        def away(during=lambda: None, end=lambda now: self.tracker.resumed(now)):
            self.sent.clear()
            self.tracker.tick(1000, ("editor", "acme"))
            self.tracker.idled(1000)
            for now in range(1010, 1200, 10):
                self.tracker.tick(now, None)
            during()
            end(1210)
            self.tracker = pt.Tracker(self.tracker.send)
            return self.causes()
        self.assertEqual(away(), ["input"])
        self.assertEqual(away(lambda: self.tracker.idled(1190, is_locked=True)), [None])
        self.assertEqual(away(lambda: self.tracker.tick(1300, None), lambda now: self.tracker.resumed(1310)), [None])
        self.assertEqual(away(lambda: self.tracker.remote(1200, [(1100, "work / acme")])), [None, None])
        self.assertEqual(away(end=lambda now: self.tracker.stop(now)), [None])
        self.tracker.tick(1000, ("editor", "acme"))
        self.tracker.idled(1100, is_locked=True)
        self.sent.clear()
        self.tracker.resumed(1300)
        self.assertEqual(self.causes(), [None])

    def test_a_clock_that_is_set_back_keeps_the_time_before(self):
        self.tracker.tick(10000, ("editor", "acme"))
        self.tracker.tick(10010, ("editor", "acme"))
        self.tracker.tick(6410, ("browser", "news"))
        self.assertEqual([(kind, p["timestamp"]) for kind, p in self.sent],
                         [("events", pt.iso(10000)), ("close", pt.iso(10010)), ("events", pt.iso(6410))])

    def test_a_clock_that_is_set_back_right_before_a_break_a_lock_or_a_stop_takes_nothing_away(self):
        idle = SimpleNamespace(PRESENCE=1, INPUT=2, has_input=True, changes=lambda: [(1, True)])
        presence = pt.Presence(self.tracker, idle, None)
        for end in (presence.update, lambda now: presence.lock(now, True), self.tracker.stop):
            self.sent.clear()
            self.tracker.__init__(self.tracker.send)
            for now in range(10000, 10100, 10):
                self.tracker.tick(now, ("editor", "acme"))
            end(6500)
            self.assertEqual([(kind, p["timestamp"]) for kind, p in self.sent if "timestamp" in p], [("events", pt.iso(10000)), ("close", pt.iso(10090))])

    def test_a_stop_right_after_a_sleep_does_not_count_the_sleep(self):
        self.tracker.tick(1000, ("editor", "acme"))
        self.tracker.tick(1010, ("editor", "acme"))
        self.tracker.stop(1200)
        self.assertEqual(self.sent[-1][1]["timestamp"], pt.iso(1010))

    def test_an_action_on_another_device_shortly_before_the_return_counts(self):
        actions = [(1500, "work / acme"), (1745, "work / acme")]
        idle = SimpleNamespace(PRESENCE=1, INPUT=2, has_input=True, changes=lambda: [(2, True), (1, True)])
        presence = pt.Presence(self.tracker, idle, SimpleNamespace(actions_since=lambda since: [a for a in actions if a[0] > since]))
        self.tracker.tick(1180, ("editor", "acme"))
        presence.update(1190)
        presence.check_remote(1740)
        idle.changes = lambda: [(2, False), (1, False)]
        presence.update(1748)
        self.assertEqual([(kind, p["timestamp"]) for kind, p in self.sent if p.get("bundleId") == "t3code-remote"][-1], ("close", pt.iso(1745)))

    def test_a_title_with_a_running_clock_is_one_title(self):
        for now in range(1000, 1060):
            self.tracker.tick(now, ("player", f"Demo {now // 60 % 60}:{now % 60:02} / 1:02:03 ({now % 100}%)"))
        self.tracker.tick(1060, ("player", "Ticket 124"))
        self.tracker.tick(1061, ("player", "Ticket 125"))
        self.assertEqual(self.kinds(), ["events", "title", "title"])

    def test_a_stop_while_away_keeps_the_away_time(self):
        self.tracker.tick(1000, ("editor", "acme"))
        self.tracker.idled(1000)
        self.tracker.stop(2000)
        self.assertEqual(self.sent[-1], ("idle", {"startedAt": pt.iso(1000), "endedAt": pt.iso(2000)}))

    def test_a_prompt_from_another_device_does_not_end_a_call(self):
        idle = SimpleNamespace(PRESENCE=1, INPUT=2, has_input=True, changes=lambda: [(2, True)])
        prompts = [(1000.05, "work / acme"), (3999, "work / acme")]
        presence = pt.Presence(self.tracker, idle, SimpleNamespace(actions_since=lambda since: [a for a in prompts if a[0] > since]))
        for now in range(1000, 8201, 10):
            self.tracker.tick(now, ("call", "Acme weekly"))
            if now == 1000 + pt.IDLE_SECONDS:
                presence.update(now)
            presence.check_remote(now)
        self.tracker.close(8200)
        self.assertEqual({p["bundleId"] for kind, p in self.sent if kind != "no-input"}, {"call"})
        self.assertEqual((self.kinds().count("close"), self.sent[-1][1]["timestamp"]), (1, pt.iso(8200)))

    def quiet(self):
        """The last report of each time without input. The server keeps the longest."""
        return {p["startedAt"]: p["endedAt"] for kind, p in self.sent if kind == "no-input"}

    def call(self, start, end, events):
        idle = SimpleNamespace(PRESENCE=1, INPUT=2, has_input=True)
        actions = [(end - 50, "work / acme"), (end - 40, "work / acme")]
        presence = pt.Presence(self.tracker, idle, SimpleNamespace(actions_since=lambda since: [a for a in actions if a[0] > since]))
        for now in range(start, end, 10):
            if now in events:
                idle.changes = lambda: [events[now]] if isinstance(events[now], tuple) else []
                presence.update(now)
                presence.lock(now, events[now] == "lock")
            self.tracker.tick(now, ("call", "Acme weekly") if self.tracker.idle_since is None else None)
            presence.check_remote(now)

    def test_a_call_without_input_is_reported_until_the_next_input(self):
        self.call(1000, 5000, {1180: (2, True), 4300: (2, False)})
        self.assertEqual(self.quiet(), {pt.iso(1000): pt.iso(4300)})
        self.assertNotIn("close", self.kinds())

    def test_the_time_without_input_ends_with_the_counted_time(self):
        for events, end in (({1180: (2, True), 3000: "lock"}, 2990), ({1180: (2, True), 3000: (1, True)}, 3000 - pt.IDLE_SECONDS)):
            self.setUp()
            self.call(1000, 5000, events)
            self.assertEqual(self.quiet(), {pt.iso(1000): pt.iso(end)})

    def test_time_away_is_not_time_without_input(self):
        self.call(1000, 5000, {1180: (2, True), 1190: (1, True), 4300: (2, False)})
        self.assertEqual(self.quiet(), {})

    def test_sleep_is_not_time_without_input(self):
        self.tracker.tick(1000, ("call", "Acme weekly"))
        self.tracker.untouched(1000)
        for now in range(1010, 2001, 10):
            self.tracker.tick(now, ("call", "Acme weekly"))
        self.tracker.touched(9000)
        self.assertEqual(self.quiet(), {pt.iso(1000): pt.iso(2000)})

    def test_input_after_a_sleep_and_before_the_first_look_is_one_away_time(self):
        for now in range(1000, 1200, 10):
            self.tracker.tick(now, ("editor", "acme"))
        self.tracker.idled(1000)
        for now in range(1200, 2800, 10):
            self.tracker.tick(now, None)
        self.tracker.resumed(8200)
        self.tracker.tick(8200, ("editor", "acme"))
        self.assertEqual([p for kind, p in self.sent if kind == "idle"], [{"startedAt": pt.iso(1000), "endedAt": pt.iso(8200)}])

    def test_no_time_counts_after_the_last_input_when_the_window_was_reported_again(self):
        """The repeated report comes 240 seconds after the start, at the first look after that."""
        for now in range(1000, 1791, 10):
            self.tracker.tick(now, ("editor", "acme"))
        self.tracker.idled(1790 - pt.IDLE_SECONDS)
        self.tracker.resumed(2500)
        self.assertEqual(self.sent[-2:], [
            ("close", {"timestamp": pt.iso(1610), "bundleId": "editor", "sessionStartedAt": pt.iso(1750)}),
            ("idle", {"startedAt": pt.iso(1610), "endedAt": pt.iso(2500)})])

    def test_a_live_tracker_is_never_silent_for_the_longest_time(self):
        for window in (None, ("editor", "acme")):
            self.sent.clear()
            for now in range(1000, 5000, pt.QUIET_POLL_SECONDS):
                self.tracker.tick(now, window)
            times = [datetime.datetime.fromisoformat(p["timestamp"]).timestamp() for _, p in self.sent]
            self.assertGreater(len(times), 10)
            self.assertLess(max(b - a for a, b in zip(times, times[1:])), pt.LONGEST_SILENCE_SECONDS - pt.SUSPEND_GAP_SECONDS)

    def test_the_folder_is_sent_with_the_window_and_when_it_changes(self):
        for now, folder in ((1000, "acme-shop: ~/code/acme-shop"), (1010, "acme-shop: ~/code/acme-shop"), (1020, "~/notes"), (1030, None)):
            self.tracker.tick(now, ("foot", "zsh", folder))
        self.assertEqual([(kind, p.get("enrichedContext")) for kind, p in self.sent],
                         [("events", "acme-shop: ~/code/acme-shop"), ("title", "~/notes"), ("title", None)])

    def test_a_locked_screen_is_no_work_from_the_lock_until_it_is_open_again(self):
        idle = SimpleNamespace(PRESENCE=1, INPUT=2, has_input=True, changes=lambda: [(2, False)])
        presence = pt.Presence(self.tracker, idle, None)
        for now in range(1000, 2001, 10):
            presence.lock(now, 1300 <= now < 1900)
            if now == 1890:
                presence.update(now)
            self.tracker.tick(now, ("player", "video"))
        self.assertEqual([(kind, p.get("endedAt") or p["timestamp"]) for kind, p in self.sent if kind != "close" or "bundleId" in p],
                         [("events", pt.iso(1000)), ("events", pt.iso(1250)), ("close", pt.iso(1290)), ("idle", pt.iso(1900)), ("events", pt.iso(1900))])

    def test_a_new_tracker_says_when_the_last_one_was_alive(self):
        self.tracker.tick(1000, ("editor", "acme"))
        self.tracker.tick(1010, ("editor", "acme"))
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(pt.last_alive(f"{folder}/alive"), {})
            pt.note_alive(self.tracker.worked_until(), f"{folder}/alive")
            self.assertEqual(pt.last_alive(f"{folder}/alive"), {"aliveAt": pt.iso(1010)})
            Path(folder, "alive").write_text("1970-01-")
            self.assertEqual(pt.last_alive(f"{folder}/alive"), {})
        self.tracker.idled(1010)
        self.tracker.remote(1200, [(1100, "work / acme"), (1150, "work / acme")])
        self.assertEqual(self.tracker.worked_until(), 1150)


class Answers:
    """A server for one kind of answer. None never answers."""

    def __init__(self, answer, refused=(), refusal=500):
        self.got = []
        test = self

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_POST(self):
                test.got.append(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
                if answer is None:
                    test.stopped.wait(5)
                elif isinstance(answer, bytes):
                    self.wfile.write(answer)
                else:
                    self.send_response(refusal if test.got[-1].get("number") in refused else answer)
                    self.end_headers()

            def do_GET(self):
                self.send_response(200)
                self.end_headers()

            def log_message(self, *_):
                pass

        self.stopped = threading.Event()
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.url = f"http://127.0.0.1:{self.server.server_port}"

    def __enter__(self):
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        return self

    def __exit__(self, *_):
        self.stopped.set()
        self.server.shutdown()
        self.server.server_close()


class SendingTest(unittest.TestCase):
    def outbox(self, folder, url):
        for quiet in (contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()),
                      mock.patch.object(pt.time, "monotonic", side_effect=lambda: self.now)):
            self.enterContext(quiet)
        return pt.Outbox(url, f"{folder}/unsent.jsonl")

    def left_after(self, answer):
        with Answers(answer) as server, contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            outbox = pt.Outbox(server.url)
            outbox.add("/api/events", {"appName": "editor"})
            outbox.flush()
            return len(outbox.pending)

    def test_no_event_is_dropped_while_the_server_takes_nothing(self):
        for answer, left in ((200, 0), (400, 1), (500, 1), (404, 1), (403, 1), (b"not http\r\n\r\n", 1)):
            with self.subTest(answer=answer):
                self.assertEqual(self.left_after(answer), left)


    def test_a_server_that_hangs_delays_nothing_and_loses_nothing(self):
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()):
            path = f"{folder}/unsent.jsonl"
            with Answers(None) as server:
                outbox = pt.Outbox(server.url, path)
                threading.Thread(target=pt.deliver, args=(outbox, None, lambda: False), daemon=True).start()
                started = time.monotonic()
                for number in range(50):
                    outbox.add("/api/events", {"number": number})
                self.assertLess(time.monotonic() - started, 0.5)
            with Answers(200) as server:
                outbox.base_url = server.url
                deadline = time.monotonic() + 10
                while outbox.pending and time.monotonic() < deadline:
                    time.sleep(0.05)
                self.assertEqual([event["number"] for event in server.got], list(range(50)))

    def test_an_event_that_a_healthy_server_refuses_for_minutes_is_set_aside_and_the_others_go_on(self):
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()), \
                Answers(200, refused={1}) as server, mock.patch.object(pt.time, "monotonic", side_effect=lambda: self.now):
            path = Path(folder, "unsent.jsonl")
            outbox = pt.Outbox(server.url, str(path))
            for number in range(3):
                outbox.add("/api/events", {"number": number})
            for self.now, left in ((5000, 2), (5599, 2), (5601, 0)):
                outbox.flush()
                self.assertEqual(len(outbox.pending), left)
            refused = Path(folder, "unsent.jsonl.refused")
            self.assertEqual([json.loads(line) for line in refused.read_text().splitlines()], [["/api/events", '{"number": 1}']])
            self.assertEqual(refused.stat().st_mode & 0o777, 0o600)
            self.assertEqual([event["number"] for event in server.got], [0, 1, 1, 1, 1, 2, 1])

    def test_two_hours_without_a_working_database_set_nothing_aside(self):
        everything = set(range(30))
        with tempfile.TemporaryDirectory() as folder, Answers(200, refused=everything) as server:
            outbox = self.outbox(folder, server.url)
            for number in range(30):
                self.now = 5000 + 240 * number
                outbox.add("/api/events", {"number": number})
                outbox.flush()
            self.assertEqual([len(outbox.pending), os.listdir(folder)], [30, ["unsent.jsonl"]])
            everything.clear()
            server.got.clear()
            outbox.flush()
            self.assertEqual([event["number"] for event in server.got], list(range(30)))
            self.assertEqual(os.listdir(folder), [])

    def test_a_sign_of_life_does_not_prove_that_the_server_stores_events(self):
        failing = {0, 1, 2}
        with tempfile.TemporaryDirectory() as folder, Answers(200, refused=failing) as server:
            self.now = 5000
            outbox = self.outbox(folder, server.url)
            for number in range(3):
                outbox.add("/api/events", {"number": number})
            outbox.add("/api/events/close", {"timestamp": "2026-01-05T09:00:00Z"})
            for self.now in (5000, 5601, 6202):
                outbox.flush()
            self.assertEqual([len(outbox.pending), os.listdir(folder)], [4, ["unsent.jsonl"]])
            failing.clear()
            server.got.clear()
            outbox.flush()
            self.assertEqual([event.get("number") for event in server.got], [0, 1, 2, None])

    def test_several_bad_events_in_a_row_are_kept_and_go_first_when_the_app_asks_again(self):
        bad = {1, 2}
        with tempfile.TemporaryDirectory() as folder, Answers(200, refused=bad, refusal=400) as server:
            self.now = 5000
            outbox = self.outbox(folder, server.url)
            for number in range(5):
                outbox.add("/api/events", {"number": number})
            outbox.flush()
            refused = Path(folder, "unsent.jsonl.refused")
            self.assertEqual([json.loads(json.loads(line)[1])["number"] for line in refused.read_text().splitlines()], [1, 2])
            self.assertEqual(len(outbox.pending), 0)
            bad.clear()
            server.got.clear()
            outbox.add("/api/events", {"number": 5})
            Path(folder, "unsent.jsonl.retry").touch()
            outbox.flush()
            self.assertEqual([event["number"] for event in server.got], [1, 2, 5])
            self.assertEqual(os.listdir(folder), [])

    def test_a_long_time_without_a_server_loses_nothing_and_writes_each_event_once(self):
        with tempfile.TemporaryDirectory() as folder:
            self.now = 5000
            outbox = self.outbox(folder, "http://127.0.0.1:1")
            path = Path(folder, "unsent.jsonl")
            for number in range(20_100):
                outbox.add("/api/events", {"number": number})
            outbox.flush()
            before = path.stat()
            outbox.add("/api/events", {"number": 20_100})
            outbox.flush()
            self.assertEqual(path.stat().st_ino, before.st_ino)
            self.assertLess(path.stat().st_size - before.st_size, 60)
            kept = [json.loads(body)["number"] for _, body in pt.Outbox("http://127.0.0.1:1", str(path)).pending]
            self.assertEqual(kept, list(range(20_101)))

    def test_a_line_that_is_no_event_or_only_a_half_stops_nothing(self):
        with tempfile.TemporaryDirectory() as folder, Answers(200) as server:
            self.now = 5000
            path = Path(folder, "unsent.jsonl")
            path.write_text('"ab"\n[1, "{}"]\n["", "{}"]\n["/api/events", "{\\"number\\": 0}"]\n["/api/ev')
            outbox = self.outbox(folder, "http://127.0.0.1:1")
            outbox.add("/api/events", {"number": 1})
            outbox.flush()
            outbox = pt.Outbox(server.url, str(path))
            outbox.flush()
            self.assertEqual([event["number"] for event in server.got], [0, 1])

    def test_a_full_disk_leaves_no_half_line(self):
        with tempfile.TemporaryDirectory() as folder:
            outbox = self.outbox(folder, "http://127.0.0.1:1")
            event = ("/api/events", b'{"number": 1}')
            self.assertTrue(outbox.set_aside(event, 400))
            refused = Path(folder, "unsent.jsonl.refused")
            soft, hard = resource.getrlimit(resource.RLIMIT_FSIZE)
            resource.setrlimit(resource.RLIMIT_FSIZE, (refused.stat().st_size + 10, hard))
            try:
                self.assertFalse(outbox.set_aside(event, 400))
            finally:
                resource.setrlimit(resource.RLIMIT_FSIZE, (soft, hard))
            self.assertTrue(outbox.set_aside(event, 400))
            self.assertEqual(outbox.load(refused), [event] * 2)

    def test_a_slow_server_does_not_keep_new_events_from_the_file(self):
        with tempfile.TemporaryDirectory() as folder, Answers(200) as server:
            self.now = 5000
            outbox = self.outbox(folder, server.url)
            post = outbox.post

            def slow(event):
                self.now += 1.9
                outbox.add("/api/events", {"number": len(server.got) + 100})
                return post(event)
            outbox.post = slow
            outbox.add("/api/events", {"number": 0})
            outbox.flush()
            self.assertLess(len(server.got), 5)
            self.assertEqual(outbox.load(f"{folder}/unsent.jsonl"), list(outbox.pending))

    def test_a_second_tracker_waits_for_the_first(self):
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()):
            first = pt.only_tracker(f"{folder}/lock")
            second = threading.Thread(target=lambda: pt.only_tracker(f"{folder}/lock").close(), daemon=True)
            second.start()
            second.join(0.2)
            self.assertTrue(second.is_alive())
            first.close()
            second.join(5)
            self.assertFalse(second.is_alive())


class FolderTest(unittest.TestCase):
    """The test process is the terminal. Its shells are real processes with a real terminal each."""

    def setUp(self):
        self.home = os.path.realpath(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(mock.patch.dict(os.environ, {"HOME": self.home}))
        own_name = pt.process_name(os.getpid())
        self.enterContext(mock.patch.object(pt, "TERMINALS", {own_name}))
        self.folders = pt.Folders()

    def shell(self, folder, command="exec sleep 60"):
        os.makedirs(f"{self.home}/{folder}", exist_ok=True)
        terminal, name = pty.openpty()
        self.addCleanup(os.close, terminal)
        shell = subprocess.Popen(["sh", "-c", f"exec <{os.ttyname(name)}; echo; {command}"], cwd=f"{self.home}/{folder}", start_new_session=True, stdout=subprocess.PIPE)
        os.close(name)
        self.addCleanup(shell.stdout.close)
        self.addCleanup(shell.wait)
        self.addCleanup(shell.kill)
        shell.stdout.readline()
        return shell.pid

    def folder(self, title):
        return self.folders.of({"pid": os.getpid()}, title)

    def test_the_repository_and_the_folder_of_the_one_shell(self):
        os.makedirs(f"{self.home}/code/acme-shop/.git")
        self.shell("code/acme-shop/api")
        self.assertEqual(self.folder("zsh"), "acme-shop: ~/code/acme-shop/api")

    def test_the_home_folder_says_nothing(self):
        self.shell("")
        self.assertIsNone(self.folder("zsh"))

    def test_of_several_shells_only_a_path_in_the_title_is_certain(self):
        self.shell("clients/acme/website")
        self.shell("clients/globex/site")
        self.assertEqual(self.folder("~/clients/acme/website"), "~/clients/acme/website")
        for title in ("Fix login", "zsh", "website", "~/clients/acme/website-old", "~/clients/acme/website/docs", "/mnt/~/clients/acme/website",
                      "diff ~/clients/acme/website ~/clients/globex/site"):
            self.assertIsNone(self.folder(title), title)
        self.assertEqual(self.folder("vim (~/clients/globex/site)"), "~/clients/globex/site")

    def test_a_new_folder_under_the_same_title_is_seen(self):
        os.makedirs(f"{self.home}/globex")
        self.shell("acme", f"sleep 0.3; cd {self.home}/globex; exec sleep 60")
        self.assertEqual(self.folder("zsh"), "~/acme")
        deadline = time.monotonic() + 5
        while self.folder("zsh") == "~/acme" and time.monotonic() < deadline:
            time.sleep(0.02)
        self.assertEqual(self.folder("zsh"), "~/globex")

    def test_a_drive_that_does_not_answer_delays_nothing(self):
        self.shell("code/acme-shop")
        answers = threading.Event()
        exists = os.path.exists
        with mock.patch.object(os.path, "exists", side_effect=lambda path: answers.wait(5) and exists(path)):
            started = time.monotonic()
            self.assertEqual([self.folder("zsh") for _ in range(5)], [None] * 5)
            self.assertLess(time.monotonic() - started, 2 * pt.FOLDER_SECONDS)
            answers.set()
            deadline = time.monotonic() + 5
            while self.folder("zsh") is None and time.monotonic() < deadline:
                time.sleep(0.01)
            self.assertEqual(self.folder("zsh"), "~/code/acme-shop")

    def test_one_thread_reads_all_folders_and_a_held_one_gets_a_successor(self):
        exists = os.path.exists
        held = threading.Event()
        self.addCleanup(held.set)
        with mock.patch.object(pt.threading, "Thread", wraps=threading.Thread) as threads, \
                mock.patch.object(os.path, "exists", side_effect=lambda path: ("dead" not in path or held.wait(5)) and exists(path)):
            looks = [self.folders.describe(f"{self.home}/{name}") for name in ("acme", "globex", "acme", "acme")]
            self.assertEqual((looks, threads.call_count), (["~/acme", "~/globex", "~/acme", "~/acme"], 1))
            looks = [self.folders.describe(f"{self.home}/{name}") for name in ("dead", "acme", "dead", "acme")]
            self.assertEqual((looks, threads.call_count), ([None, "~/acme", None, "~/acme"], 2))

    def test_a_folder_that_was_deleted_says_nothing(self):
        self.shell("code/gone")
        os.rmdir(f"{self.home}/code/gone")
        self.assertIsNone(self.folder("zsh"))

    def test_a_repository_inside_a_folder_of_the_same_name_is_sent_without_its_subfolder(self):
        os.makedirs(f"{self.home}/acme/x/acme/.git")
        self.shell("acme/x/acme/api")
        self.assertEqual(self.folder("zsh"), "acme: ~/acme/x/acme")

    def test_a_worktree_belongs_to_its_repository(self):
        git = f"{self.home}/code/acme-shop/.git"
        os.makedirs(f"{git}/worktrees/footer")
        Path(git, "worktrees/footer/commondir").write_text("../..\n")
        self.shell("worktrees/acme-shop-footer/api")
        Path(self.home, "worktrees/acme-shop-footer/.git").write_text(f"gitdir: {git}/worktrees/footer\n")
        self.assertEqual(self.folder("zsh"), "acme-shop: ~/code/acme-shop")
        Path(self.home, "worktrees/acme-shop-footer/.git").write_text("gitdir: ../../gone\n")
        self.assertEqual(self.folder("zsh"), "acme-shop-footer: ~/worktrees/acme-shop-footer/api")

    def test_tmux_has_the_folder_of_the_pane_that_this_client_shows(self):
        answer = mock.patch.object(pt.subprocess, "run", return_value=SimpleNamespace(stdout="70 /home/x/other\n71 /home/x/acme shop\n72 \n"))
        with answer:
            self.assertEqual([pt.tmux_folder(client) for client in (71, 72, 73)], ["/home/x/acme shop", None, None])
        with mock.patch.object(pt.subprocess, "run", side_effect=FileNotFoundError):
            self.assertIsNone(pt.tmux_folder(71))

    def test_other_programs_are_not_read(self):
        self.shell("code/acme-shop")
        with mock.patch.object(pt, "TERMINALS", {"foot"}), mock.patch.object(pt, "child_processes", side_effect=AssertionError):
            self.assertIsNone(self.folder("zsh"))


class WindowTest(unittest.TestCase):
    def window(self, reply, name=".socket.sock", ask=pt.Hyprland.active_window):
        with tempfile.TemporaryDirectory() as folder, mock.patch.dict(os.environ, {"XDG_RUNTIME_DIR": folder, "HYPRLAND_INSTANCE_SIGNATURE": "old"}):
            for instance in ("old", "new"):
                os.makedirs(f"{folder}/hypr/{instance}")
            with socket.socket(socket.AF_UNIX) as dead, socket.socket(socket.AF_UNIX) as server:
                dead.bind(f"{folder}/hypr/old/{name}")
                dead.close()
                server.bind(f"{folder}/hypr/new/{name}")
                server.listen()

                def answer():
                    peer, _ = server.accept()
                    with peer:
                        peer.recv(100)
                        peer.sendall(reply)

                threading.Thread(target=answer, daemon=True).start()
                return ask(pt.Hyprland())

    def test_a_crashed_compositor_leaves_a_dead_socket_behind(self):
        self.assertEqual(self.window(b'{"class": "foot", "title": "notes, a\\nb"}')[:2], ("foot", "notes, a\nb"))

    def test_no_window_has_no_time_and_a_window_without_a_class_has(self):
        self.assertIsNone(self.window(b"{}"))
        self.assertEqual(self.window(b'{"address": "0x1", "class": "", "initialClass": "", "title": "Setup"}')[:2], ("unknown", "Setup"))

    def test_the_lock_is_only_what_the_compositor_says(self):
        for reply, is_locked in ((b'{"locked": true}', True), (b'{"locked": false}', False), (b"unknown request", False)):
            self.assertEqual(self.window(reply, ask=pt.Hyprland.is_locked), is_locked)

    def seen(self, desktop, name, title, address="0xa1", **more):
        reply = {"class": name, "title": title, "address": address, **more}
        with mock.patch.object(desktop, "ask", return_value=reply):
            return desktop.active_window()

    def test_a_private_window_has_no_title(self):
        desktop = pt.Hyprland()
        private = [("firefox", "Acme — Mozilla Firefox Private Browsing"), ("firefox", "Mozilla Firefox Privater Modus"),
                   ("Mullvad Browser", "Acme — Mullvad Browser Private Browsing"), ("chromium", "New Incognito Tab - Chromium"),
                   ("brave-origin", "New Private Tab - Brave Origin"), ("microsoft-edge", "New InPrivate tab - Microsoft\u200b Edge"),
                   ("microsoft-edge", "Acme - [InPrivate] - Microsoft Edge")]
        for name, title in private:
            self.assertEqual(self.seen(desktop, name, title), (name, pt.PRIVATE, None), title)
        for name, title in (("firefox", "Mozilla Firefox Private Browsing explained — Mozilla Firefox"), ("Mullvad Browser", "Acme — Mullvad Browser"),
                            ("foot", "Acme — Mozilla Firefox Private Browsing"), ("chromium", "Acme - Chromium")):
            self.assertEqual(self.seen(desktop, name, title)[1], title)
        self.assertEqual(self.seen(desktop, "chromium", "Acme - Chromium", initialTitle="New Incognito Tab - Chromium")[1], pt.PRIVATE)

    def test_a_private_chromium_window_stays_private_until_it_closes(self):
        desktop = pt.Hyprland()
        ours, theirs = socket.socketpair()
        with ours, theirs:
            desktop.events = ours
            theirs.sendall(b"windowtitlev2>>a1,New Private Tab - Brave Origin\nwindowtitlev2>>a1,Acme, plan - Brave Origin\n")
            self.assertTrue(desktop.window_changed())
            self.assertEqual(self.seen(desktop, "brave-origin", "Acme, plan - Brave Origin")[1], pt.PRIVATE)
            self.assertEqual(self.seen(desktop, "brave-origin", "Acme, plan - Brave Origin", address="0xb2")[1], "Acme, plan - Brave Origin")
            pt.apply_settings({"privateWindows": "skip"})
            self.addCleanup(pt.apply_settings, {})
            self.assertIsNone(self.seen(desktop, "brave-origin", "Acme, plan - Brave Origin"))
            theirs.sendall(b"closewindow>>a1\n")
            desktop.window_changed()
            self.assertEqual(desktop.private, set())
            for part, is_change in ((b"workspace>>2\nwindowtitlev2>>c3,New Priv", False), (b"ate Tab - Brave Origin\nactivew", True), (b"indow>>,\n", True)):
                theirs.sendall(part)
                self.assertEqual(desktop.window_changed(), is_change)
            self.assertEqual(desktop.private, {"c3"})

    def test_a_title_that_is_not_valid_text_still_counts(self):
        self.assertEqual(self.window(b'{"class": "foot", "title": "caf\xe9"}')[0], "foot")


if __name__ == "__main__":
    unittest.main()
