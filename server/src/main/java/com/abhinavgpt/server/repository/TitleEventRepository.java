package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.entity.TitleEvent;
import org.springframework.data.jdbc.repository.query.Query;
import org.springframework.data.repository.CrudRepository;
import org.springframework.data.repository.query.Param;

import java.time.Instant;
import java.util.List;
import java.util.Optional;

public interface TitleEventRepository extends CrudRepository<TitleEvent, Long> {

    @Query(value = "SELECT * FROM title_events WHERE timestamp >= :start AND timestamp < :end ORDER BY timestamp, id", rowMapperClass = RecordedRows.Titles.class)
    List<TitleEvent> findInWindow(@Param("start") Instant start, @Param("end") Instant end);

    @Query("""
        SELECT EXISTS (SELECT 1 FROM title_events
        WHERE timestamp = :at AND bundle_id = :bundleId AND title IS NOT DISTINCT FROM CAST(:title AS text))
        """)
    boolean isKnown(@Param("bundleId") String bundleId, @Param("title") String title, @Param("at") Instant at);

    @Query("SELECT MAX(timestamp) FROM title_events WHERE bundle_id = :bundleId AND timestamp > :start AND timestamp <= :until")
    Optional<Instant> findLast(@Param("bundleId") String bundleId, @Param("start") Instant start, @Param("until") Instant until);

    @Query(value = """
        SELECT 0 AS id, bundle_id, title, NULL AS enriched_context, thread_id, MAX(timestamp) AS timestamp FROM (
            SELECT bundle_id, title, thread_id, timestamp FROM title_events WHERE thread_id IS NOT NULL
            UNION ALL SELECT bundle_id, window_title, thread_id, started_at FROM app_sessions WHERE thread_id IS NOT NULL) seen
        GROUP BY bundle_id, title, thread_id ORDER BY MAX(timestamp)
        """, rowMapperClass = RecordedRows.Titles.class)
    List<TitleEvent> findThreadTitles();
}
