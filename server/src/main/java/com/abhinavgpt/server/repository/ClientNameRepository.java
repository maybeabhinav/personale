package com.abhinavgpt.server.repository;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public class ClientNameRepository {

    private final JdbcClient database;

    public ClientNameRepository(JdbcClient database) {
        this.database = database;
    }

    public List<String> findAll() {
        return database.sql("""
            SELECT client FROM client_rules UNION SELECT client FROM client_blocks
            UNION SELECT client FROM client_profiles UNION SELECT client FROM billed_periods ORDER BY client
            """).query(String.class).list();
    }

    public void renameFocusSessions(String from, String to) {
        database.sql("UPDATE pomodoro_sessions SET client = ? WHERE client = ?").params(to, from).update();
    }
}
