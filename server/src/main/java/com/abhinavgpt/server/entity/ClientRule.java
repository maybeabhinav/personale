package com.abhinavgpt.server.entity;

import org.springframework.data.annotation.Id;
import org.springframework.data.relational.core.mapping.Table;

import java.time.Instant;

@Table("client_rules")
public record ClientRule(
    @Id Long id,
    String client,
    String project,
    String keyword,
    String app,
    Instant createdAt
) {}
