"""Finds what the user did in T3 Code, on any device that uses this machine's T3 Code server."""

import contextlib
import datetime
import os
import sqlite3
import urllib.parse
from contextlib import closing

APP = "T3 Code (remote)"
WINDOW_CLASS = "t3code-remote"
DEFAULT_DATABASE = "~/.t3/userdata/statev2.sqlite"

OPENED_THREADS = """
    SELECT json_extract(t.payload_json, '$.opens.openedAt') / 1000.0 AS at, p.title,
           json_extract(t.payload_json, '$.title')
    FROM orchestration_v2_projection_threads t
    LEFT JOIN projection_projects p ON p.project_id = json_extract(t.payload_json, '$.projectId')
    WHERE json_valid(t.payload_json) AND at > :since AND at > unixepoch(json_extract(t.payload_json, '$.createdAt'))
"""
SENT_PROMPTS = """
    SELECT unixepoch(m.created_at, 'subsec') AS at, p.title, json_extract(t.payload_json, '$.title')
    FROM orchestration_v2_projection_messages m
    JOIN orchestration_v2_projection_threads t USING (thread_id)
    LEFT JOIN projection_projects p ON p.project_id = json_extract(t.payload_json, '$.projectId')
    WHERE m.role = 'user' AND json_valid(m.payload_json) AND json_valid(t.payload_json) AND m.updated_at > :since_text AND at > :since
      AND json_extract(m.payload_json, '$.createdBy') = 'user'
      AND json_extract(m.payload_json, '$.creationSource') IN ('web', 'mobile')
"""


class T3Code:
    def __init__(self, path=None):
        self.path = os.path.expanduser(path or os.environ.get("PERSONALE_T3CODE_DB", DEFAULT_DATABASE))
        self.seen = None
        self.actions = []

    def state(self):
        found = []
        for path in (self.path, self.path + "-wal"):
            with contextlib.suppress(FileNotFoundError):
                info = os.stat(path)
                found.append((info.st_mtime_ns, info.st_size))
        return found

    def actions_since(self, since):
        if not os.path.exists(self.path):
            return []
        seen = (since, self.state())
        if seen == self.seen:
            return self.actions
        since_text = datetime.datetime.fromtimestamp(since, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S")
        values = {"since": since, "since_text": since_text}
        with closing(sqlite3.connect(f"file:{urllib.parse.quote(str(self.path))}?mode=ro", uri=True, timeout=1)) as database:
            rows = database.execute(OPENED_THREADS, values).fetchall() + database.execute(SENT_PROMPTS, values).fetchall()
        self.actions = sorted((at, " / ".join(filter(None, (project, thread)))) for at, project, thread in rows)
        self.seen = seen
        return self.actions
