package com.abhinavgpt.server.repository;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.math.BigDecimal;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

/** The own hourly rates of projects, now and as they were when a period was billed. */
@Repository
public class ProjectRateRepository {

    private record Rate(String client, String project, BigDecimal rate) {}

    private final JdbcClient database;

    public ProjectRateRepository(JdbcClient database) {
        this.database = database;
    }

    public Map<String, Map<String, BigDecimal>> findAll() {
        Map<String, Map<String, BigDecimal>> clients = new HashMap<>();
        database.sql("SELECT client, project, rate FROM client_project_rates").query(Rate.class).list()
            .forEach(rate -> clients.computeIfAbsent(rate.client(), key -> new TreeMap<>()).put(rate.project(), rate.rate()));
        return clients;
    }

    public void replace(String client, Map<String, BigDecimal> rates) {
        database.sql("DELETE FROM client_project_rates WHERE client = ?").param(client).update();
        rates.forEach((project, rate) ->
            database.sql("INSERT INTO client_project_rates (client, project, rate) VALUES (?, ?, ?)").params(client, project, rate).update());
    }

    public Map<String, BigDecimal> findFrozen(long billedId) {
        List<Rate> rates = database.sql("SELECT NULL AS client, project, rate FROM billed_project_rates WHERE billed_id = ?")
            .param(billedId).query(Rate.class).list();
        Map<String, BigDecimal> projects = new HashMap<>();
        rates.forEach(rate -> projects.put(rate.project(), rate.rate()));
        return projects;
    }

    public void freeze(long billedId, Map<String, BigDecimal> rates) {
        rates.forEach((project, rate) ->
            database.sql("INSERT INTO billed_project_rates (billed_id, project, rate) VALUES (?, ?, ?)").params(billedId, project, rate).update());
    }
}
