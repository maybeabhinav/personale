package com.abhinavgpt.server.repository;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.sql.Timestamp;
import java.time.Instant;
import java.util.List;
import java.util.Optional;

/** The times without input that the tracker reported, with the answer of the owner. A break is made of exclusions, so it is one only as long as one of them exists. */
@Repository
public class NoInputRepository {

    public record Stored(long id, Instant startedAt, Instant endedAt, boolean wasThere, boolean isBreak) {

        public String answer() {
            return isBreak ? "break" : wasThere ? "there" : null;
        }
    }

    private static final String SELECT = "SELECT id, started_at, ended_at, was_there, "
        + "EXISTS (SELECT 1 FROM no_input_exclusions WHERE time_id = id) AS is_break FROM no_input_times ";

    private final JdbcClient database;

    public NoInputRepository(JdbcClient database) {
        this.database = database;
    }

    /** The tracker reports the same time again while it gets longer. */
    public void save(Instant start, Instant end) {
        database.sql("""
            INSERT INTO no_input_times (started_at, ended_at) VALUES (?, ?)
            ON CONFLICT (started_at) DO UPDATE SET ended_at = GREATEST(no_input_times.ended_at, excluded.ended_at)
            """).params(Timestamp.from(start), Timestamp.from(end)).update();
    }

    public List<Stored> findOverlapping(Instant start, Instant end) {
        return database.sql(SELECT + "WHERE started_at < ? AND ended_at > ? ORDER BY started_at")
            .params(Timestamp.from(end), Timestamp.from(start)).query(Stored.class).list();
    }

    public Optional<Stored> lock(long id) {
        return database.sql(SELECT + "WHERE id = ? FOR UPDATE").param(id).query(Stored.class).optional();
    }

    /** The first exclusion is stored here too, because earlier versions read only this one. */
    public void answer(long id, boolean wasThere) {
        database.sql("UPDATE no_input_times SET was_there = ?, exclusion_id = (SELECT min(exclusion_id) FROM no_input_exclusions WHERE time_id = id) WHERE id = ?").params(wasThere, id).update();
    }

    public List<Long> findExclusions(long id) {
        return database.sql("SELECT exclusion_id FROM no_input_exclusions WHERE time_id = ?").param(id).query(Long.class).list();
    }

    public void addExclusion(long id, long exclusionId) {
        database.sql("INSERT INTO no_input_exclusions (time_id, exclusion_id) VALUES (?, ?)").params(id, exclusionId).update();
    }
}
