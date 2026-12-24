import json
import os
import resource
import shutil
import subprocess
import tempfile
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

RUNNER = shutil.which("qmltestrunner", path=os.pathsep.join([os.environ.get("PATH", ""), "/usr/lib/qt6/bin"]))
WIDGET = Path(__file__).resolve().parent.parent / "omarchy/abhinav.personale"
resource.setrlimit(resource.RLIMIT_CORE, (1, 1))
REQUESTS = """
import QtQuick
import QtTest
import "file://%s"
TestCase {
  name: "Requests"
  property var answers: []
  Request { id: request; interval: 400; onAnswered: (status, body) => answers.push([status, body]) }
  function ask(url, path, method, body) { answers = []; request.baseUrl = url; request.send(method ?? "GET", path, body) }
  function test_answers() {
    const url = "%s"
    ask(url, "/ok"); tryVerify(() => answers.length === 1); compare(answers[0], [200, '{"body":""}'])
    ask(url, "/ok", "POST", '{"client":"Acme"}'); tryVerify(() => answers.length === 1); compare(JSON.parse(answers[0][1]).body, '{"client":"Acme"}')
    ask(url, "/error"); tryVerify(() => answers.length === 1); compare(answers[0], [500, ""])
    ask(url, "/huge"); tryVerify(() => answers.length === 1); compare(answers[0], [200, ""])
    ask("http://127.0.0.1:1", "/ok"); tryVerify(() => answers.length === 1); compare(answers[0], [0, ""])
    ask("file:///etc", "/hostname"); compare(answers, [[0, ""]])
    ask(url, "/slow"); verify(request.isBusy); wait(200); compare(answers, [])
    request.send("GET", "/ok"); wait(700); compare(answers, [[200, '{"body":""}']])
    ask(url, "/slow"); tryVerify(() => answers.length === 1, 700); compare(answers[0], [0, ""]); verify(!request.isBusy)
    wait(600); compare(answers.length, 1)
  }
}
"""


class Answers(BaseHTTPRequestHandler):
    def do_GET(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode()
        if self.path == "/slow":
            time.sleep(0.8)
        answer = b" " * 1_000_001 if self.path == "/huge" else json.dumps({"body": body}, separators=(",", ":")).encode()
        self.send_response(500 if self.path == "/error" else 200)
        self.send_header("Content-Length", str(len(answer)))
        self.end_headers()
        try:
            self.wfile.write(answer)
        except OSError:
            pass

    do_POST = do_GET

    def log_message(self, *_):
        pass


@unittest.skipUnless(RUNNER, "qmltestrunner of Qt 6 is not installed")
class WidgetTest(unittest.TestCase):
    def run_qml(self, path):
        result = subprocess.run([RUNNER, "-input", path], capture_output=True, text=True, timeout=60,
                                env={**os.environ, "QT_QPA_PLATFORM": "offscreen", "DBUS_SESSION_BUS_ADDRESS": "disabled:", "TZ": "Europe/Berlin"})
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_the_logic_of_the_bar_widget(self):
        self.run_qml(Path(__file__).with_name("tst_widget.qml"))

    def test_the_requests_of_the_bar_widget(self):
        server = ThreadingHTTPServer(("127.0.0.1", 0), Answers)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        with tempfile.TemporaryDirectory() as folder:
            test = Path(folder, "tst_requests.qml")
            test.write_text(REQUESTS % (WIDGET, f"http://127.0.0.1:{server.server_port}"), encoding="utf-8")
            self.run_qml(test)


if __name__ == "__main__":
    unittest.main()
