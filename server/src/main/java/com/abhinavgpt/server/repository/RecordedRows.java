package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.entity.BrowserEvent;
import com.abhinavgpt.server.entity.TitleEvent;
import org.springframework.jdbc.core.RowMapper;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Timestamp;
import java.time.Instant;

/** Reads recorded rows directly. The entity conversion of Spring Data takes most of the time when a range has thousands of rows. */
final class RecordedRows {

    private RecordedRows() {}

    static final class Sessions implements RowMapper<AppSession> {
        @Override
        public AppSession mapRow(ResultSet row, int number) throws SQLException {
            AppSession session = new AppSession(row.getString("app_name"), row.getString("bundle_id"), row.getString("window_title"),
                instant(row, "started_at"));
            session.setId(row.getLong("id"));
            session.setEnrichedContext(row.getString("enriched_context"));
            session.setThreadId(row.getString("thread_id"));
            session.setPrivateWindow(row.getBoolean("private_window"));
            session.setPause(row.getString("pause"));
            session.setKind(row.getString("kind"));
            session.setEndedAt(instant(row, "ended_at"));
            session.setMaxSeconds(row.getObject("max_seconds", Integer.class));
            return session;
        }
    }

    static final class Pages implements RowMapper<BrowserEvent> {
        @Override
        public BrowserEvent mapRow(ResultSet row, int number) throws SQLException {
            BrowserEvent page = new BrowserEvent(row.getString("domain"), row.getString("title"), row.getString("url"),
                row.getString("browser"), instant(row, "timestamp"));
            page.setId(row.getLong("id"));
            page.setVersion(row.getString("version"));
            page.setProfile(row.getString("profile"));
            page.setEnded(row.getBoolean("ended"));
            return page;
        }
    }

    static final class Titles implements RowMapper<TitleEvent> {
        @Override
        public TitleEvent mapRow(ResultSet row, int number) throws SQLException {
            return new TitleEvent(row.getLong("id"), row.getString("bundle_id"), row.getString("title"),
                row.getString("enriched_context"), row.getString("thread_id"), instant(row, "timestamp"));
        }
    }

    private static Instant instant(ResultSet row, String column) throws SQLException {
        Timestamp time = row.getTimestamp(column);
        return time == null ? null : time.toInstant();
    }
}
