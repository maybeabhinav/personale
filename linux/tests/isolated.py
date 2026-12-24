"""Import this before the tracker. It cuts the test process off from the desktop, the services, the settings and the state of the user."""

import os
import tempfile
from pathlib import Path

FOLDER = tempfile.TemporaryDirectory(prefix="personale-test-")
ROOT = Path(FOLDER.name)
CALLS = ROOT / "calls"
PROGRAMS = ("notify-send", "personale-app", "xdg-open", "systemctl", "systemd-run", "wl-copy", "paplay", "canberra-gtk-play")
RECORDER = f"""#!/bin/sh
IFS=$(printf '\\037')
printf '%s\\n' "${{0##*/}}$IFS$*" >> '{CALLS}'
[ "${{0##*/}}" = notify-send ] || exit 0
printf '%s' "$TEST_CLICK"
exit "${{TEST_NOTIFY_EXIT:-0}}"
"""

for name in ("bin", "home", "run"):
    (ROOT / name).mkdir(mode=0o700)
for name in PROGRAMS:
    program = ROOT / "bin" / name
    program.write_text(RECORDER)
    program.chmod(0o700)

for name in ("DISPLAY", "WAYLAND_DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE", "PERSONALE_PORT", "PERSONALE_T3CODE_DB",
             "PERSONALE_IDLE_SECONDS", "PERSONALE_REMOTE_GAP_MINUTES"):
    os.environ.pop(name, None)
os.environ.update({
    "DBUS_SESSION_BUS_ADDRESS": "disabled:",
    "HOME": str(ROOT / "home"),
    "XDG_CONFIG_HOME": str(ROOT / "home/.config"),
    "XDG_STATE_HOME": str(ROOT / "home/.local/state"),
    "XDG_DATA_HOME": str(ROOT / "home/.local/share"),
    "XDG_CACHE_HOME": str(ROOT / "home/.cache"),
    "XDG_RUNTIME_DIR": str(ROOT / "run"),
    "PERSONALE_BASE_URL": "http://127.0.0.1:1",
    "PATH": f"{ROOT / 'bin'}{os.pathsep}{os.environ.get('PATH', os.defpath)}",
})


def calls():
    return [line.split("\x1f") for line in CALLS.read_text().splitlines()] if CALLS.exists() else []
