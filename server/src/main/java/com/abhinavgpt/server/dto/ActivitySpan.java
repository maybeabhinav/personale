package com.abhinavgpt.server.dto;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.annotation.JsonUnwrapped;

import java.time.Instant;
import java.util.List;

public record ActivitySpan(String time, Instant from, Instant to, boolean away, String app, String bundleId, String domain, String detail,
                           String category, String client, String project, boolean assigned, Long breakId, long seconds,
                           @JsonUnwrapped Entry entry, @JsonUnwrapped Exclusion exclusion,
                           @JsonInclude(JsonInclude.Include.NON_NULL) Boolean billed,
                           @JsonInclude(JsonInclude.Include.NON_NULL) String folder,
                           @JsonInclude(JsonInclude.Include.NON_NULL) Suggestion suggestion,
                           @JsonUnwrapped Evidence evidence,
                           @JsonInclude(JsonInclude.Include.NON_NULL) CurrentWork.Reason reason,
                           @JsonInclude(JsonInclude.Include.NON_NULL) Boolean point,
                           @JsonInclude(JsonInclude.Include.NON_EMPTY) List<NoInputTime.Part> noInput) {

    /** The whole added time that this row is a part of. */
    @JsonInclude(JsonInclude.Include.NON_NULL)
    public record Entry(Long entryId, Instant entryFrom, Instant entryTo, Boolean fromBreak) {}

    /** The whole excluded time that this row is a part of. */
    public record Exclusion(boolean excluded, long exclusionId, Instant exclusionFrom, Instant exclusionTo) {}
}
