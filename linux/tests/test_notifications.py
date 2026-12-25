import datetime
import os
import shutil
import sys
import threading
import unittest
from pathlib import Path
from unittest import mock

sys.path[:0] = map(str, Path(__file__).resolve().parents[:2])

import isolated
import personale_tracker as pt

WINDOW = ("editor", "Secret client https://secret.example")
MINUTE, HOUR = 60, 3600


def at(day, hour, minute=0):
    return int(datetime.datetime(2026, 12, day, hour, minute).timestamp())


class NotificationTest(unittest.TestCase):
    def setUp(self):
        isolated.CALLS.unlink(missing_ok=True)
        Path(pt.REMINDED_PATH).unlink(missing_ok=True)
        self.addCleanup(pt.apply_settings, {})
        self.threads = set(threading.enumerate())
        self.sent = []
        self.restart()

    def restart(self):
        self.tracker = pt.Tracker(lambda path, payload: self.sent.append((path, payload)), pt.ask_about)
        self.reminder = pt.Reminder(lambda day: 5400, path=pt.REMINDED_PATH)

    def work(self, start, end):
        for now in range(start, end, 10):
            self.tracker.tick(now, WINDOW)
            self.reminder.check(now)

    def idle(self, start, end):
        for now in range(start, end, 10):
            if now == start + pt.IDLE_SECONDS:
                self.tracker.idled(start)
            self.tracker.tick(now, WINDOW)

    def away(self, start, end):
        self.idle(start, end)
        self.tracker.resumed(end)

    def day(self):
        self.work(at(1, 9), at(1, 12))
        self.away(at(1, 12), at(1, 12, 40))
        self.work(at(1, 12, 40), at(1, 15))
        self.work(at(1, 16), at(1, 23))

    def calls(self, program="notify-send"):
        for thread in set(threading.enumerate()) - self.threads:
            thread.join(10)
            self.assertFalse(thread.is_alive())
        return [arguments for name, *arguments in isolated.calls() if name == program]

    def test_the_tests_cannot_reach_the_desktop(self):
        self.assertEqual(os.environ["DBUS_SESSION_BUS_ADDRESS"], "disabled:")
        for path in (*map(shutil.which, isolated.PROGRAMS), pt.SETTINGS_PATH, pt.REMINDED_PATH, os.path.expanduser("~")):
            self.assertTrue(path.startswith(f"{isolated.ROOT}/"), path)

    def test_a_day_without_an_opt_in_is_silent(self):
        self.day()
        self.assertEqual(len(self.calls()), 0)
        self.assertEqual(isolated.calls(), [])

    def test_the_same_day_with_both_opt_ins_has_two_notifications(self):
        pt.apply_settings({"askAfterMinutes": 15, "remindAtHour": 18})
        self.day()
        options = ["--app-name=Personale", "--icon=personale", "--urgency=normal", "--hint=string:desktop-entry:personale",
                   "--hint=boolean:suppress-sound:true"]
        self.assertCountEqual(self.calls(), [
            [*options, "--action=open=Add work", "Away 12:00 – 12:40", "Was it work, for example a call?"],
            [*options, "--action=open=Review", "1h 30m need a client", "Two minutes now save a guess at the end of the month."]])

    def test_a_break_asks_once_from_the_chosen_length_and_opens_that_break(self):
        pt.apply_settings({"askAfterMinutes": 15})
        for minutes, expected in ((14, 0), (15, 1)):
            start = at(minutes, 12)
            end = start + minutes * MINUTE
            self.restart()
            self.work(start - HOUR, start)
            with mock.patch.dict(os.environ, {"TEST_CLICK": "open"}):
                self.away(start, end)
                self.tracker.resumed(end + 1)
                self.work(end + 10, start + HOUR)
                self.assertEqual(len(self.calls()), expected)
        self.assertEqual(self.calls("personale-app"), [[f"break:{pt.iso(start)}"]])
        self.assertIn(("/api/events/idle", {"startedAt": pt.iso(start), "endedAt": pt.iso(end), "cause": "input"}), self.sent)

    def test_sleep_or_a_clock_jump_alone_asks_nothing(self):
        start = at(1, 12)

        def jump(seconds):
            self.work(start + seconds, start + seconds + HOUR)

        def sleep_after_a_short_time_away():
            self.idle(start, start + 5 * MINUTE)
            self.tracker.resumed(start + 2 * HOUR)

        def sleep_that_ends_with_an_idle_report():
            self.tracker.idled(start + 2 * HOUR - pt.IDLE_SECONDS)
            self.tracker.tick(start + 2 * HOUR, WINDOW)
            self.tracker.resumed(start + 2 * HOUR + 10)

        def sleep_right_after_remote_work():
            self.idle(start, start + HOUR)
            self.tracker.remote(start + HOUR, [(start + HOUR - 5, "work / acme")])
            self.tracker.tick(start + HOUR, WINDOW)
            self.tracker.resumed(start + 3 * HOUR)

        pt.apply_settings({"askAfterMinutes": 15})
        for name, happen in (("sleep or clock forward", lambda: jump(2 * HOUR)), ("clock back", lambda: jump(-2 * HOUR)),
                             ("short time away", sleep_after_a_short_time_away), ("idle report", sleep_that_ends_with_an_idle_report),
                             ("remote work", sleep_right_after_remote_work)):
            with self.subTest(name):
                self.restart()
                self.work(start - HOUR, start)
                self.sent.clear()
                happen()
                self.assertEqual(len(self.calls()), 0)
                self.assertEqual(any(path == "/api/events/idle" for path, _ in self.sent), name != "clock back")

    def test_a_real_break_that_ends_in_sleep_asks_once(self):
        pt.apply_settings({"askAfterMinutes": 15})
        start = at(1, 12)
        self.work(start - HOUR, start)
        self.idle(start, start + 20 * MINUTE)
        self.tracker.resumed(start + HOUR)
        self.assertEqual([call[-2] for call in self.calls()], ["Away 12:00 – 13:00"])

    def test_the_reminder_comes_once_per_personale_day_also_after_a_restart(self):
        pt.apply_settings({"remindAtHour": 18})
        for now, expected in ((at(1, 17, 59), 0), (at(1, 18), 1), (at(1, 23), 1), (at(2, 1), 1), (at(2, 17), 1), (at(2, 18), 2)):
            self.restart()
            self.reminder.check(now)
            self.reminder.check(now + 10)
            self.assertEqual(len(self.calls()), expected, datetime.datetime.fromtimestamp(now))

    def test_the_reminder_opens_the_day_it_was_made_for(self):
        with mock.patch.dict(os.environ, {"TEST_CLICK": "open"}):
            for remind_at, now in ((18, at(1, 18)), (18, at(3, 1)), (2, at(5, 2))):
                pt.apply_settings({"remindAtHour": remind_at})
                self.reminder.check(now)
                self.assertEqual(self.calls()[-1][-3], "--action=open=Review")
        self.assertEqual(self.calls("personale-app"), [["review:2026-12-01"], ["review:2026-12-02"], ["review:2026-12-04"]])
        self.assertEqual(len(self.calls()), 3)

    def test_without_a_notification_daemon_nothing_is_tried_again(self):
        pt.apply_settings({"remindAtHour": 18})
        with mock.patch.dict(os.environ, {"TEST_NOTIFY_EXIT": "1"}):
            self.work(at(1, 18), at(1, 20))
            self.assertEqual((len(self.calls()), len(self.calls("personale-app"))), (1, 0))


if __name__ == "__main__":
    unittest.main()
