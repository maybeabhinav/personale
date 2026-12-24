package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.dto.PlaceMark;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.util.Map;
import java.util.stream.Collectors;

/** What the owner said about projects and folders. The names are in lower case. */
@Repository
public class ClientPlaceRepository {

    private final JdbcClient database;

    public ClientPlaceRepository(JdbcClient database) {
        this.database = database;
    }

    public Map<String, Boolean> findShared() {
        return database.sql("SELECT name, shared FROM client_places").query(PlaceMark.class).list().stream()
            .collect(Collectors.toMap(PlaceMark::name, PlaceMark::shared));
    }

    public void save(String name, Boolean shared) {
        if (shared == null) database.sql("DELETE FROM client_places WHERE name = ?").param(name).update();
        else database.sql("INSERT INTO client_places (name, shared) VALUES (?, ?) ON CONFLICT (name) DO UPDATE SET shared = excluded.shared")
            .params(name, shared).update();
    }
}
