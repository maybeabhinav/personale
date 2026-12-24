package com.abhinavgpt.server.dto;

import com.fasterxml.jackson.annotation.JsonInclude;

import java.time.Instant;

public record ActivitySpan(String time, Instant from, Instant to, boolean away, String app, String bundleId, String domain, String detail,
                           String category, String client, String project, boolean assigned, Long breakId, long seconds,
                           @JsonInclude(JsonInclude.Include.NON_NULL) Long entryId,
                           @JsonInclude(JsonInclude.Include.NON_NULL) Boolean excluded,
                           @JsonInclude(JsonInclude.Include.NON_NULL) Long exclusionId,
                           @JsonInclude(JsonInclude.Include.NON_NULL) Boolean billed) {}
