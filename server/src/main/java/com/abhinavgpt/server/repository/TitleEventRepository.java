package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.entity.TitleEvent;
import org.springframework.data.jdbc.repository.query.Query;
import org.springframework.data.repository.CrudRepository;
import org.springframework.data.repository.query.Param;

import java.time.Instant;
import java.util.List;

public interface TitleEventRepository extends CrudRepository<TitleEvent, Long> {

    @Query(value = "SELECT * FROM title_events WHERE timestamp >= :start AND timestamp < :end ORDER BY timestamp, id", rowMapperClass = RecordedRows.Titles.class)
    List<TitleEvent> findInWindow(@Param("start") Instant start, @Param("end") Instant end);
}
