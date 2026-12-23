package com.abhinavgpt.server.entity;

import org.springframework.data.annotation.Id;
import org.springframework.data.relational.core.mapping.Table;

import java.time.Instant;

@Table("client_blocks")
public record ClientBlock(@Id Long id, Instant startedAt, Instant endedAt, String client, String project,
                          Long billedId) {}
