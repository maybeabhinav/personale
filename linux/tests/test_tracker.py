import datetime
import contextlib
import io
import json
import os
import socket
import sqlite3
import sys
import tempfile
import unittest
from contextlib import closing
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import personale_tracker as pt
import t3code


class SettingsTest(unittest.TestCase):
    def tearDown(self):
        pt.apply_settings({})

    def test_a_changed_file_applies_and_a_broken_one_keeps_the_old_values(self):
        idle = SimpleNamespace(connection=SimpleNamespace(close=lambda: None))
        presence = pt.Presence(None, idle, None)
        with tempfile.TemporaryDirectory() as folder, mock.patch.object(pt, "WaylandIdle", lambda seconds: seconds), \
                mock.patch.object(pt.read_settings, "__defaults__", (f"{folder}/settings.json",)):
            path = Path(folder, "settings.json")
            path.write_text('{"idleMinutes": 5, "ignoredApps": ["Secret"]}')
            presence.reload()
            self.assertEqual((pt.IDLE_SECONDS, presence.idle, pt.IGNORED_APPS), (300, 300, {"secret"}))
            path.write_text("{")
            with contextlib.redirect_stderr(io.StringIO()):
                presence.reload()
            self.assertEqual((pt.IDLE_SECONDS, pt.IGNORED_APPS), (300, {"secret"}))

    def test_wrong_value_types_fall_back_to_the_defaults(self):
        pt.apply_settings({"idleMinutes": None, "remoteGapMinutes": "x", "ignoredApps": None, "remoteWork": "no"})
        self.assertEqual((pt.IDLE_SECONDS, pt.REMOTE_GAP_SECONDS, pt.IGNORED_APPS, pt.REMOTE_WORK), (180, 600, frozenset(), True))
        pt.apply_settings({"idleMinutes": 900, "ignoredApps": ["Vault", 3]})
        self.assertEqual((pt.IDLE_SECONDS, pt.IGNORED_APPS), (3600, {"vault"}))


class OutboxTest(unittest.TestCase):
    def test_unsent_events_survive_a_restart_and_the_file_goes_when_they_are_sent(self):
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stdout(io.StringIO()):
            path = Path(folder, "state", "unsent.jsonl")
            outbox = pt.Outbox("http://127.0.0.1:1", str(path))
            outbox.add("/api/events", {"appName": "éditeur"})
            outbox.flush()
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
            later = pt.Outbox("http://127.0.0.1:1", str(path))
            self.assertEqual(list(later.pending), list(outbox.pending))
            sent = []
            later.http = SimpleNamespace(open=lambda request, timeout: sent.append(request.data) or io.BytesIO())
            later.flush()
            self.assertEqual(len(sent), 1)
            self.assertFalse(path.exists())


class DamagedOutboxTest(unittest.TestCase):
    def test_a_damaged_line_does_not_discard_the_others(self):
        with tempfile.TemporaryDirectory() as folder, contextlib.redirect_stderr(io.StringIO()):
            path = Path(folder, "unsent.jsonl")
            path.write_text('["/api/events", "{}"]\n["/api/ev', encoding="utf-8")
            self.assertEqual(list(pt.Outbox("http://127.0.0.1:1", str(path)).pending), [("/api/events", b"{}")])
            self.assertTrue(Path(folder, "unsent.jsonl.damaged").exists())


class EventSocketTest(unittest.TestCase):
    def test_events_a_lost_socket_and_a_reconnect(self):
        desktop = pt.Hyprland()
        with tempfile.TemporaryDirectory() as folder, socket.socket(socket.AF_UNIX) as server, \
                mock.patch.dict(os.environ, {"XDG_RUNTIME_DIR": folder}):
            os.makedirs(f"{folder}/hypr/one")
            server.bind(f"{folder}/hypr/one/.socket2.sock")
            server.listen()
            for _ in range(2):
                self.assertEqual(len(desktop.event_sockets()), 1)
                peer, _ = server.accept()
                peer.sendall(b"workspace>>2\n")
                self.assertFalse(desktop.window_changed())
                peer.sendall(b"workspace>>2\nactivewindow>>foot,notes\n")
                self.assertTrue(desktop.window_changed())
                peer.close()
                self.assertTrue(desktop.window_changed())
                self.assertIsNone(desktop.events)


class TrackerTest(unittest.TestCase):
    def setUp(self):
        self.sent = []
        self.tracker = pt.Tracker(lambda path, payload: self.sent.append((path.rsplit("/", 1)[-1], payload)))

    def kinds(self):
        return [kind for kind, _ in self.sent]

    def test_title_change_keeps_the_session(self):
        self.tracker.tick(1000, ("editor", "acme"))
        self.tracker.tick(1002, ("editor", "acme"))
        self.tracker.tick(1004, ("editor", "globex"))
        self.tracker.tick(1006, ("browser", "news"))
        self.assertEqual(self.kinds(), ["events", "title", "events"])

    def test_idle_closes_at_the_last_input_and_reopens_after(self):
        self.tracker.tick(1000, ("editor", "acme"))
        for now in range(1002, 1300, 2):
            self.tracker.tick(now, ("editor", "acme"))
        self.tracker.idled(1300 - pt.IDLE_SECONDS)
        self.tracker.tick(1302, ("editor", "acme"))
        self.tracker.resumed(1310)
        self.tracker.tick(1312, ("editor", "acme"))
        self.assertEqual(self.kinds(), ["events", "close", "idle", "events"])
        self.assertEqual(self.sent[1][1]["timestamp"], pt.iso(1300 - pt.IDLE_SECONDS))

    def test_idle_shortly_after_a_switch_never_ends_before_the_start(self):
        self.tracker.tick(1000, ("editor", "acme"))
        self.tracker.idled(1010 - pt.IDLE_SECONDS)
        self.assertEqual(self.sent[-1][1]["timestamp"], pt.iso(1000))

    def test_the_reminder_comes_once_and_only_for_open_time(self):
        shown = []
        evening = datetime.datetime(2026, 12, 1, 18, 5).timestamp()
        pt.apply_settings({"remindAtHour": 18})
        for seconds, expected in ((600, 0), (5400, 1), (1500, 2)):
            reminder = pt.Reminder(lambda date: seconds, lambda *parts: shown.append(parts))
            for moment in (evening - 3600, evening, evening + 600):
                reminder.check(moment)
            self.assertEqual(len(shown), expected)
        self.assertEqual([parts[0] for parts in shown], ["1h 30m need a client", "25m need a client"])
        pt.apply_settings({})

    def test_a_restart_does_not_remind_twice_a_day(self):
        shown = []
        evening = datetime.datetime(2026, 12, 1, 18, 5).timestamp()
        pt.apply_settings({"remindAtHour": 18})
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "personale", "reminded")
            for moment in (evening, evening + 600, evening + 86400):
                pt.Reminder(lambda date: 5400, lambda *parts: shown.append(parts), path).check(moment)
        self.assertEqual(len(shown), 2)
        pt.apply_settings({})

    def test_the_reminder_tries_again_after_a_failed_read(self):
        evening = datetime.datetime(2026, 12, 1, 18, 5).timestamp()
        pt.apply_settings({"remindAtHour": 18})
        load = mock.Mock(side_effect=[OSError("down"), 5400])
        shown = []
        reminder = pt.Reminder(load, lambda *parts: shown.append(parts))
        with contextlib.redirect_stderr(io.StringIO()):
            for wait in (0, 10, pt.RETRY_SECONDS, pt.RETRY_SECONDS + 10):
                reminder.check(evening + wait)
        self.assertEqual((load.call_count, len(shown)), (2, 1))
        pt.apply_settings({})

    def test_never_ask_about_breaks_stays_never(self):
        for value, seconds in ((0, 0), (15, 900)):
            pt.apply_settings({"askAfterMinutes": value})
            self.assertEqual(pt.ASK_SECONDS, seconds)
        pt.apply_settings({})
        self.assertEqual(pt.ASK_SECONDS, 0)

    def test_suspend_ends_the_session_at_the_last_tick(self):
        self.tracker.tick(1000, ("editor", "acme"))
        self.tracker.tick(5000, ("editor", "acme"))
        self.assertEqual(self.kinds(), ["events", "close", "idle", "events"])
        self.assertEqual(self.sent[1][1]["timestamp"], pt.iso(1000))
        self.assertEqual(self.sent[2][1], {"startedAt": pt.iso(1000), "endedAt": pt.iso(5000)})

    def test_idle_reported_first_after_suspend_does_not_count_the_sleep(self):
        self.tracker.tick(1000, ("editor", "acme"))
        self.tracker.tick(1002, ("editor", "acme"))
        self.tracker.idled(9000 - pt.IDLE_SECONDS)
        self.tracker.tick(9000, ("editor", "acme"))
        self.assertEqual(self.kinds(), ["events", "close", "close"])
        self.assertEqual(self.sent[1][1]["timestamp"], pt.iso(1002))
        self.assertEqual(self.sent[2][1], {"timestamp": pt.iso(9000)})

    def away_from(self, now):
        self.tracker.tick(now, ("editor", "acme"))
        self.tracker.idled(now)
        self.sent.clear()

    def times(self):
        return [(kind, p.get("startedAt") or p["timestamp"], p.get("endedAt")) for kind, p in self.sent]

    def test_remote_work_fills_the_away_time_without_overlap(self):
        self.away_from(1000)
        self.tracker.remote(2000, [(1500, "work / acme"), (1600, "work / globex"), (1900, "work / globex")])
        self.tracker.remote(2010, [(1500, "work / acme"), (1600, "work / globex"), (1900, "work / globex")])
        self.tracker.resumed(3000)
        self.assertEqual(self.times(), [
            ("idle", pt.iso(1000), pt.iso(1500)),
            ("events", pt.iso(1500), None),
            ("title", pt.iso(1600), None),
            ("close", pt.iso(1900), None),
            ("idle", pt.iso(1900), pt.iso(3000)),
        ])

    def test_a_long_gap_between_remote_actions_is_not_work(self):
        self.away_from(1000)
        later = 1500 + pt.REMOTE_GAP_SECONDS + 1
        self.tracker.remote(later, [(1500, "work / acme"), (later, "work / acme")])
        self.assertEqual(self.times()[1:4], [
            ("events", pt.iso(1500), None), ("close", pt.iso(1500), None), ("idle", pt.iso(1500), pt.iso(later))])

    def test_a_single_remote_action_adds_no_time(self):
        self.away_from(1000)
        self.tracker.remote(1500, [(1400, "work / acme")])
        self.tracker.remote(1401 + pt.REMOTE_GAP_SECONDS, [(1400, "work / acme")])
        self.assertEqual(self.times()[-1], ("close", pt.iso(1400), None))

    def test_actions_before_the_last_local_input_are_ignored(self):
        self.away_from(1000)
        self.tracker.remote(1100, [(990, "work / acme")])
        self.assertEqual(self.sent, [])

    def test_names_and_titles(self):
        self.assertEqual(pt.app_name("org.telegram.desktop"), "telegram")
        self.assertEqual(pt.app_name("com.spotify.Client"), "spotify")
        self.assertEqual(pt.app_name("com.example.Editor"), "Editor")
        self.assertEqual(pt.app_name("brave-app.slack.com__client-Default"), "app.slack.com")
        self.assertEqual(pt.app_name("foot"), "foot")
        self.assertEqual(pt.clean_title("⠋ building"), "building")
        self.assertEqual(pt.clean_title("(3) Inbox"), "Inbox")
        self.assertEqual(pt.clean_title("#general"), "#general")


class PresenceTest(unittest.TestCase):
    PRESENCE, INPUT = 1, 2

    def setUp(self):
        self.sent = []
        self.changes = []
        self.actions = []
        self.tracker = pt.Tracker(lambda path, payload: self.sent.append((path.rsplit("/", 1)[-1], payload)))
        idle = SimpleNamespace(PRESENCE=1, INPUT=2, has_input=True, changes=lambda: self.changes)
        self.remote = SimpleNamespace(actions_since=lambda since: [a for a in self.actions if a[0] > since])
        self.presence = pt.Presence(self.tracker, idle, self.remote)

    def watch(self, start, end):
        for now in range(start, end, 2):
            self.tracker.tick(now, ("player", "video"))
            if now == start + pt.IDLE_SECONDS:
                self.idle(now, self.INPUT, True)
            self.presence.check_remote(now)

    def idle(self, now, source, is_idle):
        self.changes = [(source, is_idle)]
        self.presence.update(now)

    def spans(self):
        spans, start = [], None
        for kind, p in self.sent:
            if kind == "idle":
                spans.append(("idle", p["startedAt"], p["endedAt"]))
            elif kind in ("events", "close"):
                if start:
                    spans.append((*start, p["timestamp"]))
                start = (p["bundleId"], p["timestamp"]) if kind == "events" else None
        spans = sorted((span for span in spans if span[1] != span[2]), key=lambda span: span[1:])
        for before, after in zip(spans, spans[1:]):
            self.assertLessEqual(before[2], after[1], spans)
        return spans

    def test_a_video_counts_until_it_ends(self):
        self.watch(1000, 1400)
        self.idle(1398 + pt.IDLE_SECONDS, self.PRESENCE, True)
        self.idle(2000, self.INPUT, False)
        self.assertEqual(self.spans(), [("player", pt.iso(1000), pt.iso(1398)), ("idle", pt.iso(1398), pt.iso(2000))])

    def test_remote_work_ends_a_short_video_at_the_last_local_input(self):
        self.watch(1000, 1390)
        self.actions = [(1391, "work / acme"), (1450, "work / acme")]
        self.presence.check_remote(1460)
        self.idle(1500, self.INPUT, False)
        self.assertEqual(self.spans(), [
            ("idle", pt.iso(1000), pt.iso(1391)), ("t3code-remote", pt.iso(1391), pt.iso(1450)), ("idle", pt.iso(1450), pt.iso(1500))])

    def test_remote_work_after_a_long_video_never_overlaps_it(self):
        self.watch(1000, 1000 + pt.HEARTBEAT_SECONDS + 50)
        self.actions = [(1500, "work / acme"), (1700, "work / acme"), (1800, "work / acme")]
        self.presence.check_remote(1810)
        self.idle(1900, self.INPUT, False)
        self.assertEqual(self.spans(), [
            ("player", pt.iso(1000), pt.iso(1602)), ("idle", pt.iso(1602), pt.iso(1700)),
            ("t3code-remote", pt.iso(1700), pt.iso(1800)), ("idle", pt.iso(1800), pt.iso(1900))])

    def test_remote_work_right_after_a_window_switch_never_overlaps_it(self):
        self.tracker.tick(1000, ("editor", "acme"))
        self.tracker.idled(830)
        self.tracker.remote(1100, [(900, "work / acme"), (1050, "work / acme"), (1090, "work / acme")])
        self.tracker.resumed(1100)
        self.assertEqual(self.spans()[1], ("t3code-remote", pt.iso(1050), pt.iso(1090)))

    def test_long_remote_work_stays_whole_and_stops_at_the_last_action(self):
        self.tracker.tick(1000, ("editor", "acme"))
        self.tracker.idled(1000)
        self.tracker.remote(4000, [(at, "work / acme") for at in range(1100, 3900, 300)])
        self.tracker.stop(4000)
        remote = [s for s in self.spans() if s[0] == "t3code-remote"]
        self.assertEqual((remote[0][1], remote[-1][2]), (pt.iso(1100), pt.iso(3800)))
        self.assertTrue(all(a[2] == b[1] for a, b in zip(remote, remote[1:])))

    def test_an_unreadable_database_still_ends_remote_work(self):
        self.watch(1000, 1200)
        self.actions = [(1200, "work / acme"), (1300, "work / acme")]
        self.presence.check_remote(1310)

        def fail(since):
            raise sqlite3.OperationalError("locked")
        self.remote.actions_since = fail
        with contextlib.redirect_stderr(io.StringIO()) as errors:
            self.presence.check_remote(1500)
            self.presence.check_remote(1301 + pt.REMOTE_GAP_SECONDS)
        self.assertEqual(errors.getvalue().count("locked"), 1)
        self.assertEqual(self.spans()[-1], ("t3code-remote", pt.iso(1200), pt.iso(1300)))


class T3CodeTest(unittest.TestCase):
    def test_uses_what_the_user_did_and_not_what_agents_did(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "state.sqlite"
            with closing(sqlite3.connect(path)) as db:
                db.executescript("""
                    CREATE TABLE projection_projects (project_id TEXT, title TEXT);
                    CREATE TABLE orchestration_v2_projection_threads (thread_id TEXT, payload_json TEXT);
                    CREATE TABLE orchestration_v2_projection_messages
                        (thread_id TEXT, role TEXT, created_at TEXT, updated_at TEXT, payload_json TEXT);
                    INSERT INTO projection_projects VALUES ('p', 'work');
                """)
                def thread(name, opened, created="1970-01-01T00:10:00Z"):
                    db.execute("INSERT INTO orchestration_v2_projection_threads VALUES (?, ?)", (name, json.dumps(
                        {"projectId": "p", "title": name, "createdAt": created, "lastVisitedAt": "1970-01-01T01:00:00Z",
                         "opens": opened and {"openedAt": opened * 1000}})))
                def message(name, at, by, source):
                    db.execute("INSERT INTO orchestration_v2_projection_messages VALUES (?, 'user', ?, ?, ?)",
                               (name, at, at, json.dumps({"createdBy": by, "creationSource": source})))
                thread("opened", 2000)
                thread("only agent activity", None)
                thread("child with copied open time", 2000, created="1970-01-01T00:40:00Z")
                message("opened", "1970-01-01T00:35:00.500Z", "user", "web")
                message("opened", "1970-01-01T00:36:00.000Z", "agent", "server")
                db.commit()
            self.assertEqual(t3code.T3Code(path).actions_since(1900), [(2000.0, "work / opened"), (2100.5, "work / opened")])
            self.assertEqual(t3code.T3Code(Path(folder) / "missing").actions_since(0), [])


if __name__ == "__main__":
    unittest.main()
