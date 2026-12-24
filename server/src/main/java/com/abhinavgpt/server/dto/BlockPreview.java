package com.abhinavgpt.server.dto;

import java.time.Instant;
import java.util.List;

/** The parts of a range that belong to other clients, and the blocks that leave these parts apart. */
public record BlockPreview(long seconds, List<Conflict> conflicts, List<ClientBlockRequest> apart) {

    public record Conflict(Instant from, Instant to, String client, String project, String app, String detail, long seconds,
                           CurrentWork.Reason reason) {}
}
