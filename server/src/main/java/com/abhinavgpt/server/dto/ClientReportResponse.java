package com.abhinavgpt.server.dto;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.annotation.JsonUnwrapped;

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
                                    String lastDate, long seconds,
                                    @JsonInclude(JsonInclude.Include.NON_NULL) String folder,
                                    @JsonInclude(JsonInclude.Include.NON_NULL) Suggestion suggestion,
                                    @JsonUnwrapped Evidence evidence) {}
}
