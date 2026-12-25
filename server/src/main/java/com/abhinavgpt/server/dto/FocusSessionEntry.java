package com.abhinavgpt.server.dto;

import java.time.Instant;
import java.util.List;

public record FocusSessionEntry(
    String name,
    String startTime,
    String endTime,
    long durationSeconds,
    String duration,
    List<SessionAppBreakdown> apps,
    List<CategoryBreakdownEntry> categories,
    List<SessionAppBreakdown.DomainTime> topDomains,
    Instant startedAt,
    Instant endedAt,
    MainActivity main
) {
    public record MainActivity(String app, String bundleId, String domain, String detail) {}

    public FocusSessionEntry withTopDomains(List<SessionAppBreakdown.DomainTime> domains) {
        return new FocusSessionEntry(name, startTime, endTime, durationSeconds, duration, apps, categories, domains, startedAt, endedAt, main);
    }
}
