package com.abhinavgpt.server.repository;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.sql.Timestamp;
import java.time.Instant;
import java.util.List;
import java.util.Optional;

/** The times without input that the tracker reported, with the answer of the owner. A break is an exclusion, so it is one only as long as that exists. */
@Repository
public class NoInputRepository {

    public record Stored(long id, Instant startedAt, Instant endedAt, boolean wasThere, Long exclusionId) {

        public String answer() {
            return exclusionId != null ? "break" : wasThere ? "there" : null;
        }
    }

    private static final String SELECT = "SELECT id, started_at, ended_at, was_there, exclusion_id FROM no_input_times ";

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

    public void answer(long id, boolean wasThere, Long exclusionId) {
        database.sql("UPDATE no_input_times SET was_there = ?, exclusion_id = ? WHERE id = ?").params(wasThere, exclusionId, id).update();
    }
}
