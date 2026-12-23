package com.abhinavgpt.server.entity;

import org.springframework.data.annotation.Id;
import org.springframework.data.relational.core.mapping.Table;

import java.time.Instant;
import java.time.LocalDate;

@Table("billed_periods")
public record BilledPeriod(@Id Long id, String client, LocalDate fromDate, LocalDate toDate,
                           Instant startedAt, Instant endedAt, long seconds, Instant billedAt) {

    public boolean covers(Instant from, Instant to) {
        return from.isBefore(endedAt) && to.isAfter(startedAt);
    }
}
