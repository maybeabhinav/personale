package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.dto.TimeRange;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.sql.Timestamp;
import java.time.Instant;
import java.util.Collection;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** The parts of breaks that added time replaced. They go with the entry. */
@Repository
public class EntryBreakRepository {

    /** The whole time of an entry, and if a break filled all of it before. */
    public record Entry(long id, Instant from, Instant to, boolean fromBreak) {}

    private final JdbcClient database;

    public EntryBreakRepository(JdbcClient database) {
        this.database = database;
    }

    public List<TimeRange> find(long entryId) {
        return database.sql("SELECT started_at AS \"from\", ended_at AS \"to\" FROM entry_breaks WHERE entry_id = ? ORDER BY started_at")
            .param(entryId).query(TimeRange.class).list();
    }

    public void replace(long entryId, List<TimeRange> breaks) {
        database.sql("DELETE FROM entry_breaks WHERE entry_id = ?").param(entryId).update();
        breaks.forEach(part -> database.sql("INSERT INTO entry_breaks (entry_id, started_at, ended_at) VALUES (?, ?, ?)")
            .params(entryId, Timestamp.from(part.from()), Timestamp.from(part.to())).update());
    }

    public Map<Long, Entry> findEntries(Collection<Long> ids) {
        if (ids.isEmpty()) return Map.of();
        Map<Long, Entry> entries = new HashMap<>();
        database.sql("""
            SELECT id, started_at AS "from", ended_at AS "to", COALESCE((SELECT range_agg(tstzrange(b.started_at, b.ended_at)) FROM entry_breaks b
                WHERE b.entry_id = s.id) @> tstzrange(s.started_at, s.ended_at), FALSE) AS from_break
            FROM app_sessions s WHERE id IN (:ids)
            """).param("ids", ids).query(Entry.class).list().forEach(entry -> entries.put(entry.id(), entry));
        return entries;
    }
}
