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
           json_extract(t.payload_json, '$.title'), t.thread_id
    FROM orchestration_v2_projection_threads t
    LEFT JOIN projection_projects p ON p.project_id = json_extract(t.payload_json, '$.projectId')
    WHERE json_valid(t.payload_json) AND at > :since AND at > unixepoch(json_extract(t.payload_json, '$.createdAt'))
"""
SENT_PROMPTS = """
    SELECT unixepoch(m.created_at, 'subsec') AS at, p.title, json_extract(t.payload_json, '$.title'), t.thread_id
    FROM orchestration_v2_projection_messages m
    JOIN orchestration_v2_projection_threads t USING (thread_id)
    LEFT JOIN projection_projects p ON p.project_id = json_extract(t.payload_json, '$.projectId')
    WHERE m.role = 'user' AND json_valid(m.payload_json) AND json_valid(t.payload_json) AND m.updated_at > :since_text AND at > :since
      AND json_extract(m.payload_json, '$.createdBy') = 'user'
      AND json_extract(m.payload_json, '$.creationSource') IN ('web', 'mobile')
"""
NAMED_THREADS = """
    SELECT t.thread_id
    FROM orchestration_v2_projection_threads t
    JOIN projection_projects p ON p.project_id = json_extract(t.payload_json, '$.projectId')
    WHERE json_valid(t.payload_json) AND p.title || ' / ' || json_extract(t.payload_json, '$.title') = ?
      AND json_extract(t.payload_json, '$.deletedAt') IS NULL
    LIMIT 2
"""
RETRY_SECONDS = 60


class T3Code:
    def __init__(self, path=None):
        self.path = os.path.expanduser(path or os.environ.get("PERSONALE_T3CODE_DB", DEFAULT_DATABASE))
        self.seen = None
        self.actions = []
        self.name = None
        self.thread = None
        self.asked_at = 0

    def connect(self):
        return closing(sqlite3.connect(f"file:{urllib.parse.quote(str(self.path))}?mode=ro", uri=True, timeout=1))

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
        with self.connect() as database:
            rows = database.execute(OPENED_THREADS, values).fetchall() + database.execute(SENT_PROMPTS, values).fetchall()
        self.actions = sorted((at, " / ".join(filter(None, (project, thread))), thread_id) for at, project, thread, thread_id in rows)
        self.seen = seen
        return self.actions

    def thread_of(self, name, now):
        """The id of the thread that a window shows as `project / thread`. Two threads with one name have none."""
        if name == self.name and (self.thread or now - self.asked_at < RETRY_SECONDS):
            return self.thread
        self.name, self.thread, self.asked_at = name, None, now
        if os.path.exists(self.path):
            with contextlib.suppress(sqlite3.Error), self.connect() as database:
                found = database.execute(NAMED_THREADS, (name,)).fetchall()
                self.thread = found[0][0] if len(found) == 1 else None
        return self.thread
