package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.entity.AppSession;
import org.springframework.data.jdbc.repository.query.Modifying;
import org.springframework.data.jdbc.repository.query.Query;
import org.springframework.data.repository.CrudRepository;
import org.springframework.data.repository.query.Param;

import java.time.Instant;
import java.util.List;
import java.util.Optional;

public interface AppSessionRepository extends CrudRepository<AppSession, Long> {

    /** The session that the next event of the tracker ends: the open one, or else the one whose end the server guessed. */
    @Query("""
        SELECT * FROM app_sessions WHERE ended_at IS NULL OR end_guessed
        ORDER BY (ended_at IS NULL) DESC, started_at DESC LIMIT 1 FOR UPDATE
        """)
    Optional<AppSession> findActiveSession();

    @Query("SELECT * FROM app_sessions WHERE end_guessed AND started_at < :at ORDER BY started_at DESC LIMIT 1")
    Optional<AppSession> findGuessedBefore(@Param("at") Instant at);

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

    @Query("""
        SELECT EXISTS (SELECT 1 FROM app_sessions
        WHERE started_at = :start AND kind = 'active' AND bundle_id IS NOT DISTINCT FROM CAST(:bundleId AS text))
        """)
    boolean hasSession(@Param("bundleId") String bundleId, @Param("start") Instant start);

    /** A single action on another device that nothing recorded follows. */
    @Query("""
        SELECT * FROM app_sessions s WHERE started_at = :start AND ended_at = :start AND kind = 'active' AND bundle_id = CAST(:bundleId AS text)
          AND bundle_id = 't3code-remote' AND NOT EXISTS (SELECT 1 FROM app_sessions later WHERE later.started_at > :start)
        LIMIT 1
        """)
    Optional<AppSession> findLastPoint(@Param("bundleId") String bundleId, @Param("start") Instant start);

    /** Sessions before the given one. A clock that was fast leaves later ones, which stay. */
    @Query("SELECT * FROM app_sessions WHERE ended_at > :end AND ended_at <= :before AND kind = 'active' AND max_seconds IS NOT NULL")
    List<AppSession> findTrackedBetween(@Param("end") Instant end, @Param("before") Instant before);

    @Query("SELECT MIN(started_at) FROM app_sessions WHERE started_at > :start")
    Optional<Instant> findNextStart(@Param("start") Instant start);

    @Query("SELECT MIN(started_at) FROM app_sessions WHERE started_at > :start AND ended_at IS DISTINCT FROM started_at")
    Optional<Instant> findNextTime(@Param("start") Instant start);

    @Query("""
        SELECT enriched_context FROM app_sessions WHERE enriched_context IS NOT NULL
        UNION SELECT enriched_context FROM title_events WHERE enriched_context IS NOT NULL
        """)
    List<String> findContexts();

    /** Added time does not come from the tracker. */
    @Query("""
        SELECT GREATEST(
            (SELECT started_at FROM app_sessions WHERE bundle_id IS DISTINCT FROM 'offline' ORDER BY started_at DESC LIMIT 1),
            (SELECT ended_at FROM app_sessions WHERE ended_at IS NOT NULL AND bundle_id IS DISTINCT FROM 'offline' ORDER BY ended_at DESC LIMIT 1),
            (SELECT timestamp FROM title_events ORDER BY timestamp DESC LIMIT 1))
        """)
    Optional<Instant> findLastTrackerEvent();

    @Query(value = "SELECT * FROM app_sessions WHERE pause = 'open' AND kind = 'idle' AND started_at >= :start AND started_at < :end ORDER BY started_at",
        rowMapperClass = RecordedRows.Sessions.class)
    List<AppSession> findOpenPauses(@Param("start") Instant start, @Param("end") Instant end);

    @Modifying
    @Query("UPDATE app_sessions SET pause = :pause WHERE id = :id")
    void savePause(@Param("id") long id, @Param("pause") String pause);

    @Query("SELECT MAX(ended_at) FROM app_sessions")
    Optional<Instant> findMostRecentEndedAt();
}
