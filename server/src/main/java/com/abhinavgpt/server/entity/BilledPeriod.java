package com.abhinavgpt.server.entity;

import com.fasterxml.jackson.annotation.JsonInclude;
import org.springframework.data.annotation.Id;
import org.springframework.data.relational.core.mapping.Table;

import java.math.BigDecimal;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.util.Objects;

/** Without a project it holds all projects of the client. An empty project is the time without a project. */
@Table("billed_periods")
public record BilledPeriod(@Id Long id, String client, String project, LocalDate fromDate, LocalDate toDate,
                           Instant startedAt, Instant endedAt, long seconds, BigDecimal rate, Integer rounding,
                           Instant billedAt, Instant reopenedAt,
                           @JsonInclude(JsonInclude.Include.NON_NULL) String currency) {

    public boolean covers(Instant from, Instant to) {
        return from.isBefore(endedAt) && to.isAfter(startedAt);
    }

    public boolean holds(String otherClient, String otherProject) {
        return client.equals(otherClient) && (project == null || project.equals(otherProject == null ? "" : otherProject));
    }

    /** The hour its days start at. It can differ from the hour of today. An edge at a change of the clock can be an hour late. */
    public int dayStartHour(ZoneId zone) {
        return Math.min(hourOf(startedAt, fromDate, zone), hourOf(endedAt, toDate.plusDays(1), zone));
    }

    private static int hourOf(Instant edge, LocalDate date, ZoneId zone) {
        return Math.clamp(Duration.between(date.atStartOfDay(), LocalDateTime.ofInstant(edge, zone)).toHours(), 0, 23);
    }

    public boolean isWhole(LocalDate from, LocalDate to) {
        return !fromDate.isAfter(from) && !toDate.isBefore(to);
    }

    public boolean isExactly(String otherProject, LocalDate from, LocalDate to) {
        return Objects.equals(project, otherProject) && fromDate.equals(from) && toDate.equals(to);
    }

    public boolean touches(LocalDate from, LocalDate to) {
        return !fromDate.isAfter(to) && !toDate.isBefore(from);
    }

    public BilledPeriod named(String name) {
        return new BilledPeriod(id, name, project, fromDate, toDate, startedAt, endedAt, seconds, rate, rounding, billedAt, reopenedAt, currency);
    }

    public BilledPeriod reopened(Instant at) {
        return new BilledPeriod(id, client, project, fromDate, toDate, startedAt, endedAt, seconds, rate, rounding, billedAt, at, currency);
    }
}
