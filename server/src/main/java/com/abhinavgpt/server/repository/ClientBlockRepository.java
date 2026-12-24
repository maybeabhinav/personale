package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.entity.ClientBlock;
import org.springframework.data.jdbc.repository.query.Modifying;
import org.springframework.data.jdbc.repository.query.Query;
import org.springframework.data.repository.CrudRepository;
import org.springframework.data.repository.query.Param;

import java.time.Instant;
import java.util.List;

public interface ClientBlockRepository extends CrudRepository<ClientBlock, Long> {

    /** Until the end of the transaction nobody else can give time to a client or bill it. Reads go on. */
    @Modifying
    @Query("LOCK TABLE client_blocks IN SHARE ROW EXCLUSIVE MODE")
    void lock();

    @Query("""
        WITH touching AS MATERIALIZED (
            SELECT * FROM client_blocks WHERE tstzrange(LEAST(started_at, ended_at), GREATEST(started_at, ended_at), '[]') && tstzrange(
                LEAST(CAST(:start AS timestamptz), CAST(:end AS timestamptz)),
                GREATEST(CAST(:start AS timestamptz), CAST(:end AS timestamptz)), '[]'))
        SELECT * FROM touching b
        WHERE started_at < :end AND ended_at > :start
          AND NOT EXISTS (SELECT 1 FROM billed_periods p WHERE p.id = b.billed_id AND p.reopened_at IS NOT NULL)
        ORDER BY started_at
        """)
    List<ClientBlock> findOverlapping(@Param("start") Instant start, @Param("end") Instant end);

    List<ClientBlock> findByBilledId(Long billedId);

    List<ClientBlock> findByClient(String client);
}
