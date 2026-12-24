package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.entity.ClientRule;
import org.springframework.data.jdbc.repository.query.Modifying;
import org.springframework.data.jdbc.repository.query.Query;
import org.springframework.data.repository.CrudRepository;
import org.springframework.data.repository.query.Param;

import java.util.List;

public interface ClientRuleRepository extends CrudRepository<ClientRule, Long> {

    @Query("SELECT * FROM client_rules ORDER BY lower(client), lower(keyword), id")
    List<ClientRule> findAllSorted();

    @Modifying
    @Query("UPDATE client_rules SET client = :to WHERE client = :from")
    void renameClient(@Param("from") String from, @Param("to") String to);

    @Modifying
    @Query("""
        INSERT INTO client_rules (client, project, keyword, app, scope, label)
        VALUES (:client, :project, :keyword, :app, :scope, :label)
        ON CONFLICT (lower(keyword), lower(coalesce(app, '')))
        DO UPDATE SET client = excluded.client, project = excluded.project, scope = excluded.scope, label = excluded.label
        """)
    void upsert(@Param("client") String client, @Param("project") String project,
                @Param("keyword") String keyword, @Param("app") String app,
                @Param("scope") String scope, @Param("label") String label);
}
