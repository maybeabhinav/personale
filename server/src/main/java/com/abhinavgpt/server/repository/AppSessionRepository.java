package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.entity.AppSession;
import org.springframework.data.jdbc.repository.query.Query;
import org.springframework.data.repository.CrudRepository;
import org.springframework.data.repository.query.Param;

import java.time.Instant;
import java.util.List;
import java.util.Optional;

public interface AppSessionRepository extends CrudRepository<AppSession, Long> {

    @Query("SELECT * FROM app_sessions WHERE ended_at IS NULL ORDER BY started_at DESC LIMIT 1 FOR UPDATE")
    Optional<AppSession> findActiveSession();

    @Query("SELECT * FROM app_sessions WHERE ended_at IS NULL ORDER BY started_at DESC LIMIT 1")
    Optional<AppSession> readActiveSession();

    /** The inner query reads only idx_sessions_time, whatever the age of the day. The outer conditions decide the edges. */
    @Query(value = """
        WITH touching AS MATERIALIZED (
            SELECT * FROM app_sessions WHERE tstzrange(started_at, ended_at, '[]') && tstzrange(
                LEAST(CAST(:start AS timestamptz), CAST(:endExclusive AS timestamptz)),
                GREATEST(CAST(:start AS timestamptz), CAST(:endExclusive AS timestamptz)), '[]'))
        SELECT * FROM touching
        WHERE started_at < :endExclusive AND (ended_at >= :start OR ended_at IS NULL)
        ORDER BY started_at, id
        """, rowMapperClass = RecordedRows.Sessions.class)
    List<AppSession> findSessionsOverlapping(@Param("start") Instant start,
                                             @Param("endExclusive") Instant endExclusive);

    @Query("""
        SELECT * FROM app_sessions
        WHERE started_at >= :start AND started_at < :end
        ORDER BY started_at
        """)
    List<AppSession> findByStartedAtBetween(@Param("start") Instant start,
                                            @Param("end") Instant end);

    @Query("SELECT COUNT(*) FROM app_sessions WHERE started_at >= :since")
    long countSessionsStartedSince(@Param("since") Instant since);

    @Query("SELECT MAX(ended_at) FROM app_sessions")
    Optional<Instant> findMostRecentEndedAt();
}
