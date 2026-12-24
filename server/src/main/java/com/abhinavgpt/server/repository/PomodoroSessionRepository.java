package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.entity.PomodoroSession;
import org.springframework.data.jdbc.repository.query.Query;
import org.springframework.data.repository.CrudRepository;
import org.springframework.data.repository.query.Param;

import java.time.Instant;
import java.util.List;
import java.util.Optional;

public interface PomodoroSessionRepository extends CrudRepository<PomodoroSession, Long> {

    @Query("""
        SELECT * FROM pomodoro_sessions
        WHERE started_at < :end AND (started_at >= :start OR status = 'running')
        ORDER BY started_at DESC
        """)
    List<PomodoroSession> findByStartedAtBetween(@Param("start") Instant start,
                                                 @Param("end") Instant end);

    @Query("SELECT * FROM pomodoro_sessions WHERE status = 'running' FOR UPDATE")
    Optional<PomodoroSession> lockRunning();

    @Query("SELECT * FROM pomodoro_sessions WHERE id = :id FOR UPDATE")
    Optional<PomodoroSession> lock(@Param("id") Long id);
}
