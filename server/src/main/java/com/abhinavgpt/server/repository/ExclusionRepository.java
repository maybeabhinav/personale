package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.entity.Exclusion;
import org.springframework.data.jdbc.repository.query.Query;
import org.springframework.data.repository.CrudRepository;
import org.springframework.data.repository.query.Param;

import java.time.Instant;
import java.util.List;

public interface ExclusionRepository extends CrudRepository<Exclusion, Long> {

    @Query("SELECT * FROM exclusions WHERE started_at < :end AND ended_at > :start ORDER BY started_at")
    List<Exclusion> findOverlapping(@Param("start") Instant start, @Param("end") Instant end);
}
