package com.abhinavgpt.server.entity;

import com.fasterxml.jackson.annotation.JsonInclude;
import org.springframework.data.annotation.Id;
import org.springframework.data.relational.core.mapping.Table;

import java.time.Instant;

/** Without a scope the keyword is any word. With `project` it is the whole name of a project or folder, with `thread` the id of a T3 Code thread. With `never` a whole app or website is not client work, whatever its titles say. With `fallback` the words count only when nothing names a client. */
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
    public static final String NEVER = "never";
    public static final String FALLBACK = "fallback";
    /** Not a stored rule: the default for time in Personale itself. */
    public static final String PERSONALE = "personale";

    public ClientRule(Long id, String client, String project, String keyword, String app, Instant createdAt) {
        this(id, client, project, keyword, app, createdAt, null, null);
    }

    public static boolean isForWords(String scope) {
        return scope == null || scope.equals(NEVER) || scope.equals(FALLBACK);
    }

    public boolean isFor(String wanted) {
        return wanted.equals(scope);
    }
}
