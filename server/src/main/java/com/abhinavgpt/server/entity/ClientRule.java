package com.abhinavgpt.server.entity;

import com.fasterxml.jackson.annotation.JsonInclude;
import org.springframework.data.annotation.Id;
import org.springframework.data.relational.core.mapping.Table;

import java.time.Instant;

/** Without a scope the keyword is any word. With `project` it is the whole name of a project or folder, with `thread` the id of a T3 Code thread. */
@Table("client_rules")
public record ClientRule(
    @Id Long id,
    String client,
    String project,
    String keyword,
    String app,
    Instant createdAt,
    @JsonInclude(JsonInclude.Include.NON_NULL) String scope,
    @JsonInclude(JsonInclude.Include.NON_NULL) String label
) {
    public static final String PROJECT = "project";
    public static final String THREAD = "thread";

    public ClientRule(Long id, String client, String project, String keyword, String app, Instant createdAt) {
        this(id, client, project, keyword, app, createdAt, null, null);
    }

    public boolean isFor(String wanted) {
        return wanted.equals(scope);
    }
}
