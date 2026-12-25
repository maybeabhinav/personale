"""Drives the built app against a real server and a throwaway database, and checks each correction and its undo."""

import concurrent.futures
import datetime
import json
import os
import pathlib
import re
import resource
import signal
import subprocess
import sys
import tempfile
import time
import unittest
import urllib.request

APP = pathlib.Path(__file__).resolve().parent.parent
SERVER = APP.parent.parent / "server"
JAR = SERVER / "build/libs/server-0.0.1-SNAPSHOT.jar"
START_SECONDS = 60
TODAY = datetime.date.today()
resource.setrlimit(resource.RLIMIT_CORE, (1, 1))
GROUPS = [
    ["test_a_month_is_invoiced_paid_and_opened_again", "test_an_invoice_with_the_terms_of_its_client_has_one_total_everywhere",
     "test_work_for_a_client_gives_its_open_time_and_is_undone", "test_a_category"],
    ["test_excluded_time_counts_nowhere_until_it_is_restored", "test_one_block_of_time", "test_part_of_a_break", "test_added_time", "test_a_rule_edit"],
]


def wait_for(check):
    end = time.monotonic() + START_SECONDS
    while time.monotonic() < end:
        try:
            if check():
                return
        except OSError:
            pass
        time.sleep(0.3)
    raise TimeoutError("the test server did not start")


class RealServerTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.container = f"personale-test-{os.getpid()}"
        cls.folder = tempfile.TemporaryDirectory(prefix="personale-test-")
        cls.addClassCleanup(cls.folder.cleanup)
        cls.addClassCleanup(subprocess.run, ["docker", "rm", "-f", "-v", cls.container], capture_output=True)
        subprocess.run(["docker", "run", "-d", "--name", cls.container, "--tmpfs", "/var/lib/postgresql/data",
                        "-e", "POSTGRES_DB=personale", "-e", "POSTGRES_USER=personale", "-e", "POSTGRES_PASSWORD=personale",
                        "-e", "PGOPTIONS=--client-min-messages=warning", "-p", "127.0.0.1::5432", "postgres:17"], check=True, stdout=subprocess.DEVNULL)
        address = subprocess.run(["docker", "port", cls.container, "5432"], check=True, capture_output=True, text=True).stdout
        ready = ["docker", "exec", cls.container, "psql", "-h", "127.0.0.1", "-U", "personale", "-c", "select 1", "personale"]
        wait_for(lambda: subprocess.run(ready, capture_output=True).returncode == 0)
        cls.start_server(address.strip().rpartition(":")[2])

    @classmethod
    def start_server(cls, database_port):
        environment = {key: value for key, value in os.environ.items() if key != "ANTHROPIC_API_KEY"}
        environment |= {"PERSONALE_DB_PORT": database_port, "PERSONALE_PORT": "0"}
        log = pathlib.Path(cls.folder.name, "server.log")
        with log.open("w") as output:
            server = subprocess.Popen(["java", "-Xms32m", "-Xmx256m", "-XX:+UseSerialGC", "-XX:TieredStopAtLevel=1", f"-Duser.home={cls.folder.name}",
                                       f"-Djava.io.tmpdir={cls.folder.name}", "-jar", JAR], env=environment, stdout=output, stderr=subprocess.STDOUT)
        cls.addClassCleanup(server.wait)
        cls.addClassCleanup(server.terminate)

        def healthy():
            if server.poll() is not None:
                raise RuntimeError(f"the test server stopped\n{log.read_text()}")
            port = re.search(r"Tomcat started on port (\d+)", log.read_text())
            cls.url = port and f"http://127.0.0.1:{port[1]}"
            return port and cls.get("/api/health")

        wait_for(healthy)

    def setUp(self):
        tables = "app_sessions, title_events, client_rules, client_blocks, billed_periods, exclusions, pomodoro_sessions, client_work, client_work_ended"
        subprocess.run(["docker", "exec", self.container, "psql", "-q", "-U", "personale", "-c", f"TRUNCATE {tables} CASCADE"], check=True)
        self.record_a_day()

    @classmethod
    def request(cls, method, path, body):
        request = urllib.request.Request(cls.url + path, json.dumps(body).encode(), {"Content-Type": "application/json"}, method=method)
        with urllib.request.urlopen(request, timeout=10) as answer:
            return answer.read()

    @classmethod
    def get(cls, path):
        with urllib.request.urlopen(cls.url + path, timeout=10) as answer:
            return json.load(answer)

    @classmethod
    def record_a_day(cls):
        start = datetime.datetime.combine(TODAY, datetime.time()).astimezone()
        moment = lambda minutes: (start + datetime.timedelta(minutes=minutes)).astimezone(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        for minutes, app, title in ((0, "editor", "acme cart"), (4, "editor", "holiday plan"), (12, "reader", "globex contract")):
            cls.request("POST", "/api/events", {"appName": app, "bundleId": app, "windowTitle": title, "timestamp": moment(minutes)})
        cls.request("POST", "/api/events/close", {"timestamp": moment(18)})
        cls.request("POST", "/api/events/idle", {"startedAt": moment(18), "endedAt": moment(28)})
        cls.request("POST", "/api/clients/rules", [{"client": "Acme", "keyword": "acme"}, {"client": "Globex", "keyword": "globex"}])

    def state(self):
        report = self.get(f"/api/clients/report?from={TODAY}&to={TODAY}")
        rules = sorted((rule["client"], rule["keyword"], rule["app"] or "") for rule in self.get("/api/clients/rules"))
        log = [(row["time"], row["away"], row["client"], row["category"], row["detail"]) for row in self.get(f"/api/clients/log?date={TODAY}")]
        return {entry["client"]: entry["seconds"] for entry in report["clients"]}, report["unmatchedSeconds"], rules, log

    def press(self, page, keys):
        config = pathlib.Path(self.folder.name, "personale")
        config.mkdir(exist_ok=True)
        settings = {"dayStartHour": 0, "clientOrder": ["Acme", "Globex"], "billing": page == "billing"}
        (config / "settings.json").write_text(json.dumps(settings), encoding="utf-8")
        for name in ("systemctl", "systemd-run", "xdg-open", "notify-send", "wl-copy"):
            blocked = pathlib.Path(self.folder.name, name)
            blocked.write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
            blocked.chmod(0o755)
        environment = {key: value for key, value in os.environ.items() if key != "HYPRLAND_INSTANCE_SIGNATURE"}
        environment |= {"HOME": self.folder.name, "DBUS_SESSION_BUS_ADDRESS": "disabled:", "XDG_CONFIG_HOME": self.folder.name,
                        "XDG_CACHE_HOME": f"{self.folder.name}/.cache", "PERSONALE_BASE_URL": self.url, "QT_QPA_PLATFORM": "offscreen", "QT_FORCE_STDERR_LOGGING": "1",
                        "PATH": f"{self.folder.name}:{os.environ['PATH']}", "OMARCHY_LOOK_KEYS": keys,
                        "OMARCHY_LOOK_SCREENSHOT": str(pathlib.Path(self.folder.name, "page.png"))}
        log = pathlib.Path(self.folder.name, "app.log")
        try:
            with log.open("w") as output:
                subprocess.run([APP / "build/personale-app", page], env=environment, stdout=output, stderr=subprocess.STDOUT, check=True, timeout=40)
        finally:
            print(log.read_text())

    def check(self, page, keys, changed):
        before = self.state()
        self.press(page, keys)
        after = self.state()
        self.assertTrue(changed(before, after), f"{before}\n{after}")
        return before

    def undo(self, page, keys):
        before = self.state()
        seen = []
        with concurrent.futures.ThreadPoolExecutor() as pool:
            run = pool.submit(self.press, page, keys + " F5 F5 F5 Ctrl+Z F5")
            while not run.done():
                seen.append(self.state())
                time.sleep(0.2)
            run.result()
        self.assertTrue(any(state != before for state in seen), "the keys changed nothing")
        self.assertEqual(self.state(), before)

    def test_a_number_key(self):
        self.undo("today", "J 1")
        self.check("today", "J 1", lambda before, after: after[0]["Acme"] == before[0]["Acme"] + 480 and after[1] == 0)

    def test_part_of_a_break(self):
        self.undo("activity", "/ a w a y Return Return c a l l Tab g l o b e x Return")

    def test_a_category(self):
        self.undo("today", "J G Down Return")

    def test_a_rule_edit(self):
        self.undo("clients", "/ Tab Tab Tab Return x F5 F5 Return")

    def test_the_rule_of_a_log_row_is_deleted_and_comes_back(self):
        delete = "/ c o n t r a c t Return M " + "Down " * 5 + "Return"
        self.undo("activity", delete)
        self.check("activity", delete + " F5", lambda before, after: "Globex" not in after[0] and after[2] == [("Acme", "acme", "")])

    def test_an_app_is_never_client_work(self):
        never = "/ c o n t r a c t Return M Down Down Return F5 F5 Return"
        app = next(row["app"] for row in self.get(f"/api/clients/log?date={TODAY}") if "contract" in (row["detail"] or "").lower())
        self.undo("activity", never)
        self.check("activity", never + " F5", lambda before, after: "Globex" not in after[0] and ("Internal", app, app) in after[2])
        self.assertEqual([rule["scope"] for rule in self.get("/api/clients/rules") if rule["client"] == "Internal"], ["never"])

    def test_the_parts_of_an_item_have_one_undo(self):
        self.in_t3_code(30, "website / Fix cart", "thread-1", length=9)
        self.in_t3_code(45, "website / Fix cart", "thread-1", length=7)
        self.undo("review", "P 1 2")
        self.check("review", "P 1 2 F5", lambda before, after: after[0]["Acme"] == before[0]["Acme"] + 540 and after[0]["Globex"] == before[0]["Globex"] + 420 and after[2] == before[2])

    def test_a_rule_is_offered_on_the_third_day_until_it_is_refused(self):
        def work(day):
            stamp = lambda at: (datetime.datetime.combine(day, datetime.time(0, at)).astimezone(datetime.timezone.utc)).strftime("%Y-%m-%dT%H:%M:%SZ")
            self.request("POST", "/api/events", {"appName": "foot", "bundleId": "foot", "windowTitle": "zsh", "enrichedContext": "website: ~/website", "timestamp": stamp(30)})
            self.request("POST", "/api/events/close", {"timestamp": stamp(50)})
            return [{"from": stamp(30), "to": stamp(50), "client": "Acme"}]

        for back in (1, 2):
            self.request("PUT", "/api/clients/blocks", work(TODAY - datetime.timedelta(days=back)))
        blocks = work(TODAY)
        rules = lambda: [(rule["client"], rule["keyword"], rule["scope"]) for rule in self.get("/api/clients/rules") if rule.get("scope")]
        self.press("review", "1 F5 F5 Ctrl+A F5 Return F5")
        self.assertEqual(rules(), [("Acme", "website", "project")])
        saved = next(rule["id"] for rule in self.get("/api/clients/rules") if rule.get("scope"))
        self.request("DELETE", f"/api/clients/rules/{saved}", None)
        refusal = {"client": "Acme", "keyword": "website", "scope": "project", "refused": True}
        self.request("PUT", "/api/clients/rules/offer/refused", refusal)
        self.addCleanup(self.request, "PUT", "/api/clients/rules/offer/refused", refusal | {"refused": False})
        self.request("PUT", "/api/clients/blocks", [block | {"client": None} for block in blocks])
        self.press("review", "1 F5 F5 Ctrl+A F5 Return F5")
        self.assertEqual(rules(), [])

    def test_a_client_name(self):
        self.undo("clients", "1 " + "Tab " * 9 + "Return n e w Return")

    def test_not_client_work(self):
        self.undo("today", "J 0")

    def test_several_rows(self):
        self.undo("activity", "J X J Shift+J 2")

    def test_added_time(self):
        self.undo("activity", "N c a l l Tab g l o b e x Return")

    def test_added_time_is_changed_and_deleted_after_a_restart(self):
        entry = lambda: next(((row["detail"], row["client"], row["seconds"]) for row in self.get(f"/api/clients/log?date={TODAY}") if row.get("entryId")), None)
        before = self.state()
        self.press("activity", "N c a l l Tab g l o b e x Return F5")
        seconds = entry()[2]
        self.assertEqual(entry()[:2], ("call", "Globex"))
        edit = "J M " + "Down " * 4 + "Return F5 Ctrl+A v i s i t Return"
        self.undo("activity", edit)
        self.press("activity", edit + " F5")
        self.assertEqual(entry(), ("visit", "Globex", seconds))
        delete = "J M " + "Down " * 5 + "Return"
        self.undo("activity", delete)
        self.press("activity", delete + " F5")
        self.assertEqual(self.state(), before)

    def test_excluded_time_counts_nowhere_until_it_is_restored(self):
        total = lambda: self.get(f"/api/clients/report?from={TODAY}&to={TODAY}")["totalSeconds"]
        exclude = "/ c o n t r a c t Return M " + "Down " * 6 + "Return F5 p r i v a t e Return"
        restore = "/ e x c l u d e d Return Return"
        before, recorded = self.state(), total()
        self.undo("activity", exclude)
        self.press("activity", exclude + " F5")
        self.assertEqual(total(), recorded - 360)
        self.undo("activity", restore)
        self.press("activity", restore + " F5")
        self.assertEqual((self.state(), total()), (before, recorded))

    def test_only_this_day_in_the_review(self):
        self.undo("review", "1")
        self.check("review", "1", lambda before, after: after[0]["Acme"] == before[0]["Acme"] + 480 and after[2] == before[2])

    def test_all_suggestions_of_the_review_are_one_step(self):
        def work(day, minute, folder):
            stamp = lambda at: (datetime.datetime.combine(day, datetime.time(0, at)).astimezone(datetime.timezone.utc)).strftime("%Y-%m-%dT%H:%M:%SZ")
            self.request("POST", "/api/events", {"appName": "foot", "bundleId": "foot", "windowTitle": "zsh", "enrichedContext": f"{folder}: ~/{folder}", "timestamp": stamp(minute)})
            self.request("POST", "/api/events/close", {"timestamp": stamp(minute + 3 if day == TODAY else minute + 20)})
            return stamp(minute), stamp(minute + 20)

        for minute, folder, client in ((0, "website", "Acme"), (20, "invoicer", "Globex")):
            start, end = work(TODAY - datetime.timedelta(days=1), minute, folder)
            self.request("PUT", "/api/clients/blocks", [{"from": start, "to": end, "client": client}])
        work(TODAY, 30, "website")
        work(TODAY, 34, "invoicer")
        self.undo("review", "Shift+Return")
        self.check("review", "Shift+Return", lambda before, after: after[0]["Acme"] == before[0]["Acme"] + 180 and after[0]["Globex"] == before[0]["Globex"] + 180 and after[2] == before[2])

    def test_short_pauses_count_only_by_a_key(self):
        stamp = lambda at: (datetime.datetime.combine(TODAY, datetime.time(0, at)).astimezone(datetime.timezone.utc)).strftime("%Y-%m-%dT%H:%M:%SZ")
        for start, end, title in ((30, 34, "acme cart"), (39, 42, "acme checkout"), (46, 48, "globex api")):
            self.request("POST", "/api/events", {"appName": "editor", "bundleId": "editor", "windowTitle": title, "timestamp": stamp(start)})
            self.request("POST", "/api/events/close", {"timestamp": stamp(end)})
        for start, end in ((34, 39), (42, 46)):
            self.request("POST", "/api/events/idle", {"startedAt": stamp(start), "endedAt": stamp(end), "cause": "input"})
        pauses = lambda: [day["count"] for day in self.get(f"/api/clients/pauses?from={TODAY}&to={TODAY}")]
        self.assertEqual(pauses(), [2])
        for keys in ("S S Return", "S S P Return 2"):
            self.undo("review", keys)
            self.assertEqual(pauses(), [2])
        before = self.state()
        self.press("review", "S S 0 F5 Ctrl+Z F5")
        self.assertEqual((self.state(), pauses()), (before, [2]))
        self.check("review", "S S Return", lambda before, after: after[0]["Acme"] == before[0]["Acme"] + 300 and after[0]["Globex"] == before[0]["Globex"])
        self.assertEqual(pauses(), [1])
        self.check("review", "S S P 0 F5", lambda before, after: after == before)
        self.assertEqual(pauses(), [])

    def test_a_rule_in_the_review(self):
        self.undo("review", "A 1")
        self.check("review", "A 1", lambda before, after: after[0]["Acme"] == before[0]["Acme"] + 480 and len(after[2]) == len(before[2]) + 1)

    def in_t3_code(self, minute, title, thread, app="t3code", length=0):
        stamp = lambda at: (datetime.datetime.combine(TODAY, datetime.time(0, at)).astimezone(datetime.timezone.utc)).strftime("%Y-%m-%dT%H:%M:%SZ")
        self.request("POST", "/api/events", {"appName": "T3 Code", "bundleId": app, "windowTitle": title, "threadId": thread, "timestamp": stamp(minute)})
        self.request("POST", "/api/events/close", {"timestamp": stamp(minute + length)})

    def test_a_project_of_t3_code_counts_for_a_client(self):
        self.in_t3_code(30, "website / Fix cart", "thread-1", length=9)
        self.in_t3_code(41, "website / Reply", "thread-2", length=3)
        project = lambda: [(rule["client"], rule["keyword"], rule["scope"]) for rule in self.get("/api/clients/rules") if rule.get("scope")]
        self.undo("review", "A 2")
        self.check("review", "A 2", lambda before, after: after[0]["Globex"] == before[0]["Globex"] + 720)
        self.assertEqual(project(), [("Globex", "website", "project")])

    def test_one_action_becomes_a_range_and_a_point_again(self):
        self.in_t3_code(40, "website / Reply", "thread-2", app="t3code-remote")
        points = lambda: [row["detail"] for row in self.get(f"/api/clients/log?date={TODAY}") if row.get("point")]
        self.assertEqual(points(), ["website / Reply"])
        keys = "/ r e p l y Return Return 5 m Return"
        self.undo("activity", keys)
        self.assertEqual(points(), ["website / Reply"])
        self.check("activity", keys + " F5", lambda before, after: after[1] == before[1] + 300)
        self.assertEqual(points(), [])

    def test_a_focus_session_gives_its_open_time(self):
        stamp = lambda: datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")
        self.request("POST", "/api/events", {"appName": "paint", "bundleId": "paint", "windowTitle": "sketch", "timestamp": stamp()})
        self.request("POST", "/api/pomodoro/start", {"goal": "Draw", "targetSeconds": 1500, "client": "Globex"})
        time.sleep(2)
        self.press("focus", "Ctrl+Return F5 F5")
        self.request("POST", "/api/events/close", {"timestamp": stamp()})
        rows = [row for row in self.get(f"/api/clients/log?date={TODAY}") if row["app"] == "paint"]
        self.assertIn("Globex", [row["client"] for row in rows])

    def test_a_focus_session_that_ended_without_the_app_is_undone(self):
        stamp = lambda: datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")
        clients = lambda: {row["client"] for row in self.get(f"/api/clients/log?date={TODAY}") if row["app"] == "paint"}
        self.request("POST", "/api/events", {"appName": "paint", "bundleId": "paint", "windowTitle": "sketch", "timestamp": stamp()})
        self.request("POST", "/api/pomodoro/start", {"goal": "Draw", "targetSeconds": 2, "client": "Globex"})
        time.sleep(3)
        self.request("POST", "/api/events/close", {"timestamp": stamp()})
        self.assertIsNone(self.get("/api/pomodoro/active"))
        self.assertIn("Globex", clients())
        self.press("today", "F5 Ctrl+Z F5")
        self.assertEqual(clients(), {None})

    def test_work_for_a_client_gives_its_open_time_and_is_undone(self):
        stamp = lambda: datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")
        window = lambda title: self.request("POST", "/api/events", {"appName": "paint", "bundleId": "paint", "windowTitle": title, "timestamp": stamp()})
        clients = lambda title: {row["client"] for row in self.get(f"/api/clients/log?date={TODAY}") if row["detail"] == title}

        def work():
            window("sketch")
            self.press("today", "Ctrl+Shift+Return g l o b e x Return F5")
            self.assertEqual(self.get("/api/clients/work")["client"], "Globex")
            time.sleep(1)
            window("acme logo")
            time.sleep(1)
            self.request("POST", "/api/events/close", {"timestamp": stamp()})
            self.assertEqual((clients("sketch"), clients("acme logo")), ({None}, {"Acme"}))

        work()
        self.undo("today", "Ctrl+Shift+Return")
        self.assertIsNone(self.get("/api/clients/work"))
        work()
        self.press("today", "Ctrl+Shift+Return F5")
        self.assertIn("Globex", clients("sketch"))
        self.assertEqual(clients("acme logo"), {"Acme"})

        self.request("POST", "/api/clients/work", {"client": "Globex", "project": None, "dayStartHour": 0})
        running = self.get("/api/clients/work")
        change = "Ctrl+K e n d s Return F5"
        self.press("today", change + " Ctrl+Z F5 F5")
        self.assertEqual(self.get("/api/clients/work"), running)
        self.press("today", change)
        self.assertEqual(self.get("/api/clients/work")["client"], "Acme")

    def test_a_month_is_invoiced_paid_and_opened_again(self):
        last = TODAY.replace(day=1) - datetime.timedelta(days=1)
        start = datetime.datetime.combine(last.replace(day=10), datetime.time(9)).astimezone(datetime.timezone.utc)
        for minutes, title in ((0, "acme cart"), (4, "acme checkout"), (8, "acme cart")):
            stamp = (start + datetime.timedelta(minutes=minutes)).strftime("%Y-%m-%dT%H:%M:%SZ")
            self.request("POST", "/api/events", {"appName": "editor", "bundleId": "editor", "windowTitle": title, "timestamp": stamp})
        self.request("POST", "/api/events/close", {"timestamp": (start + datetime.timedelta(minutes=11)).strftime("%Y-%m-%dT%H:%M:%SZ")})
        profile = {"client": "Acme", "rate": 90, "archived": False, "projectRates": {}}
        self.request("PUT", "/api/clients/profiles", profile)
        self.addCleanup(self.request, "PUT", "/api/clients/profiles", profile | {"rate": None})
        row = lambda: self.get(f"/api/clients/billing?from={last.replace(day=1)}&to={last}&dayStartHour=0")["rows"][0]
        amount = row()["amount"]
        self.assertGreater(amount, 0)

        self.press("billing", "M Down Return J a n e " + "Tab " * 11 + "Return F5 F5")
        invoice = row()["invoice"]
        self.assertEqual((invoice["net"], invoice["paidOn"]), (amount, None))
        self.assertTrue(pathlib.Path(self.folder.name, "Documents", f"Invoice {invoice['number']} Acme.pdf").exists())
        self.press("billing", "M Down Down Return F5 Return F5")
        self.assertEqual(row()["invoice"]["paidOn"], str(TODAY))
        self.press("billing", "M Down Down Down Return F5")
        self.assertEqual((row()["billed"], row()["invoice"]), (None, None))
        self.press("billing", "M Down Down Return F5")
        self.assertIsNotNone(row()["billed"])
        self.assertIsNone(row()["invoice"])

    def test_an_invoice_with_the_terms_of_its_client_has_one_total_everywhere(self):
        last = TODAY.replace(day=1) - datetime.timedelta(days=1)
        start = datetime.datetime.combine(last.replace(day=10), datetime.time(9)).astimezone(datetime.timezone.utc)
        for minutes, title in ((0, "acme cart"), (47, "acme checkout"), (100, "acme cart")):
            stamp = (start + datetime.timedelta(minutes=minutes)).strftime("%Y-%m-%dT%H:%M:%SZ")
            self.request("POST", "/api/events", {"appName": "editor", "bundleId": "editor", "windowTitle": title, "timestamp": stamp})
        self.request("POST", "/api/events/close", {"timestamp": (start + datetime.timedelta(minutes=131)).strftime("%Y-%m-%dT%H:%M:%SZ")})
        self.request("POST", "/api/clients/rules", [{"client": "Acme", "project": "Shop", "keyword": "acme checkout"}])
        profile = {"client": "Acme", "rate": 90, "archived": False, "projectRates": {"Shop": 120}, "taxPercent": 7, "dueDays": 10,
                   "invoiceNote": "Pay to IBAN 12", "invoiceLayout": "project"}
        self.request("PUT", "/api/clients/profiles", profile)
        self.addCleanup(self.request, "PUT", "/api/clients/profiles", {"client": "Acme", "archived": False, "projectRates": {}})
        issued, paid = TODAY - datetime.timedelta(days=6), TODAY - datetime.timedelta(days=2)
        spelled = lambda text: " ".join(str(text)) + " "
        self.press("billing", "M Down Return " + spelled("jane") + "Tab Tab " + spelled(issued) + "Tab " * 6 + "Return " + spelled("hosting") + "Tab Tab 4 9 Tab Tab Return "
                   + spelled("rebate") + "Tab Tab - 2 0 " + "Tab " * 5 + "Return F5 F5")
        invoice = max(self.get(f"/api/invoices?today={TODAY}"), key=lambda known: known["id"])
        self.addCleanup(self.request, "DELETE", f"/api/invoices/{invoice['id']}", None)
        self.assertEqual((invoice["taxPercent"], invoice["itemsNet"], invoice["issuedOn"], invoice["dueOn"]), (7, 29, str(issued), str(issued + datetime.timedelta(days=10))))
        self.assertEqual([item["amount"] for item in invoice["items"]], [49, -20])
        pdf = pathlib.Path(self.folder.name, "Documents", f"Invoice {invoice['number']} Acme.pdf")
        text = subprocess.run(["pdftotext", "-layout", pdf, "-"], check=True, capture_output=True, text=True).stdout.replace("\u00a0", " ")
        for shown in ("jane", "Shop", "hosting", "rebate", "Tax 7%", "Pay to IBAN 12"):
            self.assertIn(shown, text)
        self.assertRegex(text, rf"To pay +€ {invoice['gross']:,.2f}")
        row = lambda: self.get(f"/api/clients/billing?from={last.replace(day=1)}&to={last}&dayStartHour=0")["rows"][0]["invoice"]
        self.assertEqual((row()["net"], row()["tax"], row()["gross"]), (invoice["net"], invoice["tax"], invoice["gross"]))
        self.press("billing", "M Down Down Return " + spelled(paid) + "Return F5")
        self.assertEqual(row()["paidOn"], str(paid))

    def test_one_block_of_time(self):
        row = next(row for row in self.get(f"/api/clients/log?date={TODAY}") if row["client"] == "Globex")
        self.request("PUT", "/api/clients/blocks", [{"from": row["from"], "to": row["to"], "client": "Acme"}])
        self.undo("activity", "/ c o n t r a c t Return 2")
        self.check("activity", "/ c o n t r a c t Return 2",
                   lambda before, after: after[0]["Globex"] == before[0].get("Globex", 0) + 360 and after[2] == before[2])


def stop(*_):
    for number in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(number, signal.SIG_IGN)
    raise KeyboardInterrupt


def run_cases(names):
    try:
        unittest.main(argv=[sys.argv[0], "-v", "-b", *(f"RealServerTest.{name}" for name in names)])
    finally:
        RealServerTest.doClassCleanups()


def run_all():
    """A case that is in no group runs in the last worker."""
    names = unittest.defaultTestLoader.getTestCaseNames(RealServerTest)
    rest = [name for name in names if name not in sum(GROUPS, [])]
    workers, output = [], ""
    try:
        for group in filter(None, [*GROUPS, rest]):
            workers.append(subprocess.Popen([sys.executable, __file__, *group], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, start_new_session=True))
        for worker in workers:
            text = worker.communicate()[0]
            print(text, flush=True)
            output += text
    finally:
        for worker in workers:
            worker.terminate()
        for worker in workers:
            worker.wait()
    failed = [name for name in names if f"{name} (__main__.RealServerTest.{name}) ... ok\n" not in output]
    print(f"{len(names) - len(failed)} of {len(names)} cases passed")
    if failed:
        print("Failed or did not run:", *failed, sep="\n  ")
    sys.exit(bool(failed) or any(worker.returncode for worker in workers))


if __name__ == "__main__":
    for number in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(number, stop)
    if sys.argv[1:]:
        run_cases(sys.argv[1:])
    run_all()
