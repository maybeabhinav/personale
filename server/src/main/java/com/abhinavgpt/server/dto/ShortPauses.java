package com.abhinavgpt.server.dto;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

/** The pauses of one day that nobody has answered. */
public record ShortPauses(LocalDate date, int count, long seconds, List<Part> parts) {

    /** It has a client only when the same client and project have the time on both sides. */
    public record Part(long id, Instant from, Instant to, long seconds, String client, String project, Side before, Side after) {}

    public record Side(String app, String detail, String client, String project) {}

    /** `work` with a client, `break`, or null for a pause that is not answered. The blocks are what the time had before, for undo. */
    public record Answer(Long id, String answer, String client, String project, List<ClientBlockRequest> blocks) {}
}
