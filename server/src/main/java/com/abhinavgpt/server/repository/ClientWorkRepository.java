package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.dto.ClientBlockRequest;
import com.abhinavgpt.server.dto.NowChanged;
import com.abhinavgpt.server.dto.TimeRange;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.sql.Timestamp;
import java.time.Instant;
import java.util.List;
import java.util.Optional;

/** The one client that gets the open time now, and the work that ended with the time it gave. */
@Repository
public class ClientWorkRepository {

    public record Running(String client, String project, Instant startedAt, Instant endsAt) {}

    public record Ended(long id, String client, String project, Instant startedAt, Instant endedAt, Instant endsAt) {}

    private static final String ENDED = "SELECT id, client, project, started_at, ended_at, ends_at FROM client_work_ended ";

    private final JdbcClient database;
    private final ApplicationEventPublisher events;

    public ClientWorkRepository(JdbcClient database, ApplicationEventPublisher events) {
        this.events = events;
        this.database = database;
    }

    public Optional<Running> lock() {
        return database.sql("SELECT client, project, started_at, ends_at FROM client_work FOR UPDATE").query(Running.class).optional();
    }

    /** False when another one started at the same moment. */
    public boolean start(Running work) {
        events.publishEvent(new NowChanged());
        return database.sql("INSERT INTO client_work (client, project, started_at, ends_at) VALUES (?, ?, ?, ?) ON CONFLICT DO NOTHING")
            .params(work.client(), work.project(), Timestamp.from(work.startedAt()), Timestamp.from(work.endsAt())).update() == 1;
    }

    public void delete() {
        events.publishEvent(new NowChanged());
        database.sql("DELETE FROM client_work").update();
    }

    public long addEnded(Running work, Instant endedAt) {
        return database.sql("INSERT INTO client_work_ended (client, project, started_at, ended_at, ends_at) VALUES (?, ?, ?, ?, ?) RETURNING id")
            .params(work.client(), work.project(), Timestamp.from(work.startedAt()), Timestamp.from(endedAt), Timestamp.from(work.endsAt()))
            .query(Long.class).single();
    }

    public Optional<Ended> findEnded(long id) {
        return database.sql(ENDED + "WHERE id = ?").param(id).query(Ended.class).optional();
    }

    public Optional<Ended> findLastEnded() {
        return database.sql(ENDED + "ORDER BY id DESC LIMIT 1").query(Ended.class).optional();
    }

    /** The first one that ended comes first, as when it got its time. */
    public List<Ended> findEndedDuring(TimeRange time) {
        return database.sql(ENDED + "WHERE NOT undone AND started_at < ? AND ended_at > ? ORDER BY id")
            .params(Timestamp.from(time.to()), Timestamp.from(time.from())).query(Ended.class).list();
    }

    public void deleteEnded(long id) {
        database.sql("DELETE FROM client_work_ended WHERE id = ?").param(id).update();
    }

    public void undo(long id) {
        database.sql("DELETE FROM client_work_given WHERE work_id = ?").param(id).update();
        database.sql("UPDATE client_work_ended SET undone = TRUE WHERE id = ?").param(id).update();
    }

    public List<TimeRange> findGiven(long id) {
        return database.sql("SELECT started_at AS \"from\", ended_at AS \"to\" FROM client_work_given WHERE work_id = ? ORDER BY started_at")
            .param(id).query(TimeRange.class).list();
    }

    public void addGiven(long id, List<ClientBlockRequest> given) {
        given.forEach(range -> database.sql("INSERT INTO client_work_given (work_id, started_at, ended_at) VALUES (?, ?, ?)")
            .params(id, Timestamp.from(range.from()), Timestamp.from(range.to())).update());
    }
}
