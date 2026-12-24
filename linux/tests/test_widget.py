import os
import shutil
import subprocess
import unittest
from pathlib import Path

RUNNER = shutil.which("qmltestrunner", path=os.pathsep.join([os.environ.get("PATH", ""), "/usr/lib/qt6/bin"]))


class WidgetTest(unittest.TestCase):
    @unittest.skipUnless(RUNNER, "qmltestrunner of Qt 6 is not installed")
    def test_the_logic_of_the_bar_widget(self):
        result = subprocess.run([RUNNER, "-input", Path(__file__).with_name("tst_widget.qml")], capture_output=True, text=True, timeout=60,
                                env={**os.environ, "QT_QPA_PLATFORM": "offscreen", "DBUS_SESSION_BUS_ADDRESS": "disabled:"})
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
