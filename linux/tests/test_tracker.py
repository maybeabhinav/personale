import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import personale_tracker as pt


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
        self.tracker.idled(1300)
        self.tracker.tick(1302, ("editor", "acme"))
        self.tracker.resumed(1310)
        self.tracker.tick(1312, ("editor", "acme"))
        self.assertEqual(self.kinds(), ["events", "close", "idle", "events"])
        self.assertEqual(self.sent[1][1]["timestamp"], pt.iso(1300 - pt.IDLE_SECONDS))

    def test_idle_shortly_after_a_switch_never_ends_before_the_start(self):
        self.tracker.tick(1000, ("editor", "acme"))
        self.tracker.idled(1010)
        self.assertEqual(self.sent[-1][1]["timestamp"], pt.iso(1000))

    def test_suspend_ends_the_session_at_the_last_tick(self):
        self.tracker.tick(1000, ("editor", "acme"))
        self.tracker.tick(5000, ("editor", "acme"))
        self.assertEqual(self.kinds(), ["events", "close", "events"])
        self.assertEqual(self.sent[1][1]["timestamp"], pt.iso(1000))

    def test_idle_reported_first_after_suspend_does_not_count_the_sleep(self):
        self.tracker.tick(1000, ("editor", "acme"))
        self.tracker.tick(1002, ("editor", "acme"))
        self.tracker.idled(9000)
        self.tracker.tick(9000, ("editor", "acme"))
        self.assertEqual(self.kinds(), ["events", "close"])
        self.assertEqual(self.sent[1][1]["timestamp"], pt.iso(1002))

    def test_names_and_titles(self):
        self.assertEqual(pt.app_name("org.telegram.desktop"), "telegram")
        self.assertEqual(pt.app_name("com.spotify.client"), "spotify")
        self.assertEqual(pt.app_name("com.example.Editor"), "Editor")
        self.assertEqual(pt.app_name("brave-app.slack.com__client-Default"), "app.slack.com")
        self.assertEqual(pt.app_name("foot"), "foot")
        self.assertEqual(pt.clean_title("⠋ building"), "building")
        self.assertEqual(pt.clean_title("(3) Inbox"), "Inbox")
        self.assertEqual(pt.clean_title("#general"), "#general")


if __name__ == "__main__":
    unittest.main()
