package com.abhinavgpt.server.repository;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.sql.Timestamp;
import java.time.Instant;
import java.util.Optional;

/** The one client that gets the open time now. */
@Repository
public class ClientWorkRepository {

    public record Running(String client, String project, Instant startedAt, Instant endsAt) {}

    private final JdbcClient database;

    public ClientWorkRepository(JdbcClient database) {
        this.database = database;
    }

    public Optional<Running> lock() {
        return database.sql("SELECT client, project, started_at, ends_at FROM client_work FOR UPDATE").query(Running.class).optional();
    }

    /** False when another one started at the same moment. */
    public boolean start(Running work) {
        return database.sql("INSERT INTO client_work (client, project, started_at, ends_at) VALUES (?, ?, ?, ?) ON CONFLICT DO NOTHING")
            .params(work.client(), work.project(), Timestamp.from(work.startedAt()), Timestamp.from(work.endsAt())).update() == 1;
    }

    public void delete() {
        database.sql("DELETE FROM client_work").update();
    }
}
