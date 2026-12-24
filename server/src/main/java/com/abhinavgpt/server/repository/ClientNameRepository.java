package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.dto.ClientProject;
import com.abhinavgpt.server.dto.NowChanged;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public class ClientNameRepository {

    private final JdbcClient database;
    private final ApplicationEventPublisher events;

    public ClientNameRepository(JdbcClient database, ApplicationEventPublisher events) {
        this.events = events;
        this.database = database;
    }

    public List<String> findAll() {
        return database.sql("""
            SELECT client FROM client_rules UNION SELECT client FROM client_blocks
            UNION SELECT client FROM client_profiles UNION SELECT client FROM billed_periods ORDER BY client
            """).query(String.class).list();
    }

    public List<ClientProject> findProjects() {
        return database.sql("""
            SELECT client, project FROM (SELECT client, project FROM client_rules UNION SELECT client, project FROM client_blocks
                UNION SELECT client, project FROM client_project_rates UNION SELECT client, project FROM timesheet_notes) known
            WHERE project <> '' ORDER BY client, project
            """).query(ClientProject.class).list();
    }

    public void renameTimers(String from, String to) {
        events.publishEvent(new NowChanged());
        database.sql("UPDATE client_work SET client = ? WHERE client = ?").params(to, from).update();
        database.sql("UPDATE pomodoro_sessions SET client = ? WHERE client = ?").params(to, from).update();
    }

    public void renameEndedWork(String from, String to) {
        database.sql("UPDATE client_work_ended SET client = ? WHERE client = ?").params(to, from).update();
    }

    public void renameRefusals(String from, String to) {
        database.sql("UPDATE rule_refusals r SET client = :to WHERE client = :from AND NOT EXISTS (SELECT 1 FROM rule_refusals o WHERE o.client = :to AND o.keyword = r.keyword AND o.scope = r.scope)")
            .param("from", from).param("to", to).update();
    }
}
