package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.dto.ClientBlockRequest;
import com.abhinavgpt.server.dto.TimeRange;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.sql.Timestamp;
import java.util.List;

/** The open time that the client got when a focus session ended. */
@Repository
public class PomodoroGivenRepository {

    private final JdbcClient database;

    public PomodoroGivenRepository(JdbcClient database) {
        this.database = database;
    }

    public List<TimeRange> find(long sessionId) {
        return database.sql("SELECT started_at AS \"from\", ended_at AS \"to\" FROM pomodoro_given WHERE session_id = ? ORDER BY started_at")
            .param(sessionId).query(TimeRange.class).list();
    }

    public void save(long sessionId, List<ClientBlockRequest> given) {
        given.forEach(range -> database.sql("INSERT INTO pomodoro_given (session_id, started_at, ended_at) VALUES (?, ?, ?)")
            .params(sessionId, Timestamp.from(range.from()), Timestamp.from(range.to())).update());
    }

    public void delete(long sessionId) {
        database.sql("DELETE FROM pomodoro_given WHERE session_id = ?").param(sessionId).update();
    }
}
