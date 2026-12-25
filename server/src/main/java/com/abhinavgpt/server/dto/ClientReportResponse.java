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

    /** `openDays`: on how many of the last 14 days this work had no client, if there are at least 5. */
    public record UnmatchedActivity(String app, String bundleId, String domain, String detail, String category,
                                    String lastDate, long seconds,
                                    @JsonInclude(JsonInclude.Include.NON_NULL) String folder,
                                    @JsonInclude(JsonInclude.Include.NON_NULL) Suggestion suggestion,
                                    @JsonInclude(JsonInclude.Include.NON_NULL) Integer openDays,
                                    @JsonUnwrapped Evidence evidence) {}
}
