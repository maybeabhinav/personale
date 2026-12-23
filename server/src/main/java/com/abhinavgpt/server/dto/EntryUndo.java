package com.abhinavgpt.server.dto;

import java.time.Instant;
import java.util.List;

public record EntryUndo(List<Long> ids, List<Range> breaks, List<ClientBlockRequest> blocks) {
    public record Range(Instant from, Instant to) {}
}
