package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.dto.TimeRange;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.sql.Timestamp;
import java.time.Instant;
import java.util.List;
import java.util.Objects;

/** The offered rules that the owner does not want. */
@Repository
public class RuleRefusalRepository {

    private final JdbcClient database;

    public RuleRefusalRepository(JdbcClient database) {
        this.database = database;
    }

    public boolean isRefused(String client, String keyword, String scope) {
        return database.sql("SELECT EXISTS (SELECT 1 FROM rule_refusals WHERE client = ? AND keyword = lower(?) AND scope = ?)")
            .params(client, keyword, Objects.requireNonNullElse(scope, "")).query(Boolean.class).single();
    }

    public void save(String client, String keyword, String scope, boolean isRefused) {
        database.sql(isRefused ? "INSERT INTO rule_refusals (client, keyword, scope) VALUES (?, lower(?), ?) ON CONFLICT DO NOTHING"
            : "DELETE FROM rule_refusals WHERE client = ? AND keyword = lower(?) AND scope = ?")
            .params(client, keyword, Objects.requireNonNullElse(scope, "")).update();
    }

    /** Time that a focus session or work for a client gave. The owner did not look at it. */
    public List<TimeRange> findGivenByTimers(Instant start) {
        return database.sql("""
            SELECT started_at AS "from", ended_at AS "to" FROM pomodoro_given WHERE ended_at > :start
            UNION ALL SELECT started_at, ended_at FROM client_work_given WHERE ended_at > :start
            """).param("start", Timestamp.from(start)).query(TimeRange.class).list();
    }
}
