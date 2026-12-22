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
    @Query("""
        INSERT INTO client_rules (client, project, keyword, app)
        VALUES (:client, :project, :keyword, :app)
        ON CONFLICT (lower(keyword), lower(coalesce(app, '')))
        DO UPDATE SET client = excluded.client, project = excluded.project
        """)
    void upsert(@Param("client") String client, @Param("project") String project,
                @Param("keyword") String keyword, @Param("app") String app);
}
