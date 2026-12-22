import json
import sqlite3
import sys
import tempfile
import unittest
from contextlib import closing
from pathlib import Path
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import personale_tracker as pt
import t3code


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

    def test_suspend_ends_the_session_at_the_last_tick(self):
        self.tracker.tick(1000, ("editor", "acme"))
        self.tracker.tick(5000, ("editor", "acme"))
        self.assertEqual(self.kinds(), ["events", "close", "events"])
        self.assertEqual(self.sent[1][1]["timestamp"], pt.iso(1000))

    def test_idle_reported_first_after_suspend_does_not_count_the_sleep(self):
        self.tracker.tick(1000, ("editor", "acme"))
        self.tracker.tick(1002, ("editor", "acme"))
        self.tracker.idled(9000 - pt.IDLE_SECONDS)
        self.tracker.tick(9000, ("editor", "acme"))
        self.assertEqual(self.kinds(), ["events", "close"])
        self.assertEqual(self.sent[1][1]["timestamp"], pt.iso(1002))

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
    def test_remote_work_counts_while_a_video_keeps_this_machine_awake(self):
        sent = []
        tracker = pt.Tracker(lambda path, payload: sent.append((path.rsplit("/", 1)[-1], payload["timestamp"] if "timestamp" in payload else None)))
        idle = SimpleNamespace(PRESENCE=1, INPUT=2, has_input=True, changes=lambda: [(2, True)])
        actions = []
        presence = pt.Presence(tracker, idle, SimpleNamespace(actions_since=lambda since: [a for a in actions if a[0] > since]))
        tracker.tick(1000, ("player", "video"))
        for now in range(1002, 1402, 2):
            tracker.tick(now, ("player", "video"))
        presence.update(1000 + pt.IDLE_SECONDS)
        presence.check_remote(1300)
        self.assertEqual([kind for kind, _ in sent], ["events"])
        actions.append((1390, "work / acme"))
        presence.check_remote(1400)
        self.assertEqual(sent[1:], [("close", pt.iso(1000)), ("idle", None), ("events", pt.iso(1390))])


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
