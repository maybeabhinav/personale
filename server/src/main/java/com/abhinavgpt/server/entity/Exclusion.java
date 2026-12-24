package com.abhinavgpt.server.entity;

import org.springframework.data.annotation.Id;
import org.springframework.data.relational.core.mapping.Table;

import java.time.Instant;

/** Recorded time that stays stored but counts nowhere. */
@Table("exclusions")
public record Exclusion(@Id Long id, Instant startedAt, Instant endedAt, String reason, Instant createdAt) {

    public boolean holds(Instant at) {
        return !at.isBefore(startedAt) && at.isBefore(endedAt);
    }
}
