package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.entity.ClientBlock;
import org.springframework.data.jdbc.repository.query.Query;
import org.springframework.data.repository.CrudRepository;
import org.springframework.data.repository.query.Param;

import java.time.Instant;
import java.util.List;

public interface ClientBlockRepository extends CrudRepository<ClientBlock, Long> {

    @Query("SELECT * FROM client_blocks WHERE started_at < :end AND ended_at > :start ORDER BY started_at")
    List<ClientBlock> findOverlapping(@Param("start") Instant start, @Param("end") Instant end);

    List<ClientBlock> findByClient(String client);

    boolean existsByClientIgnoreCase(String client);
}
