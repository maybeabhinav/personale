package com.abhinavgpt.server.dto;

import com.fasterxml.jackson.annotation.JsonInclude;

import java.time.Instant;
import java.util.List;

/** The client that gets the open time from now on. */
public record ClientWork(String client, String project, Instant startedAt,
                         @JsonInclude(JsonInclude.Include.NON_NULL) Ended ended) {

    /** What the client got. `bySelf`: the work ended at the day start and not by a request. */
    public record Ended(long id, String client, String project, Instant startedAt, Instant endedAt, long seconds, List<TimeRange> given,
                        boolean bySelf) {}
}
