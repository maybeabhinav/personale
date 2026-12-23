package com.abhinavgpt.server.dto;

import java.util.List;

public record ClientReportResponse(
    String from,
    String to,
    long totalSeconds,
    List<ClientTime> clients,
    long unmatchedSeconds,
    List<UnmatchedActivity> unmatched
) {
    public record ClientTime(String client, String project, long seconds, double percent) {}

    public record UnmatchedActivity(String app, String bundleId, String domain, String detail, String category,
                                    String lastDate, long seconds) {}
}
