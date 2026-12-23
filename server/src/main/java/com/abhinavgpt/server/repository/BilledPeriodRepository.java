package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.entity.BilledPeriod;
import org.springframework.data.jdbc.repository.query.Query;
import org.springframework.data.repository.CrudRepository;
import org.springframework.data.repository.query.Param;

import java.time.Instant;
import java.util.List;

public interface BilledPeriodRepository extends CrudRepository<BilledPeriod, Long> {

    @Query("SELECT * FROM billed_periods WHERE started_at < :end AND ended_at > :start AND reopened_at IS NULL ORDER BY started_at")
    List<BilledPeriod> findOverlapping(@Param("start") Instant start, @Param("end") Instant end);

    @Query("SELECT * FROM billed_periods WHERE reopened_at IS NULL ORDER BY started_at DESC, client")
    List<BilledPeriod> findAllSorted();

    @Query("SELECT * FROM billed_periods WHERE started_at < :end AND ended_at > :start AND client = :client AND reopened_at IS NOT NULL")
    List<BilledPeriod> findReopened(@Param("client") String client, @Param("start") Instant start, @Param("end") Instant end);

    List<BilledPeriod> findByClient(String client);
}
