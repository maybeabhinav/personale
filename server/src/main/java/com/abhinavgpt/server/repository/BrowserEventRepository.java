package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.dto.BrowserStatus;
import com.abhinavgpt.server.entity.BrowserEvent;
import org.springframework.data.jdbc.repository.query.Query;
import org.springframework.data.repository.CrudRepository;
import org.springframework.data.repository.query.Param;

import java.time.Instant;
import java.util.List;

public interface BrowserEventRepository extends CrudRepository<BrowserEvent, Long> {

    @Query("""
        SELECT browser, MAX(timestamp) AS last_at, COALESCE(MAX(timestamp) FILTER (WHERE version IS NULL)
            > (SELECT COALESCE(MAX(timestamp), '-infinity') FROM browser_events WHERE version IS NOT NULL), FALSE) AS old
        FROM browser_events WHERE browser IS NOT NULL GROUP BY browser ORDER BY browser
        """)
    List<BrowserStatus> findLastPerBrowser();

    @Query(value = "SELECT * FROM browser_events WHERE timestamp >= :start AND timestamp < :end ORDER BY timestamp LIMIT 10000",
        rowMapperClass = RecordedRows.Pages.class)
    List<BrowserEvent> findByTimestampBetween(@Param("start") Instant start, @Param("end") Instant end);

    @Query(value = """
        SELECT * FROM browser_events
        WHERE timestamp >= :start AND timestamp < :end
        ORDER BY timestamp, id
        """, rowMapperClass = RecordedRows.Pages.class)
    List<BrowserEvent> findByStartedAtBetween(@Param("start") Instant start, @Param("end") Instant end);
}
