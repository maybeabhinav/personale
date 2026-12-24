package com.abhinavgpt.server.dto;

import com.fasterxml.jackson.annotation.JsonInclude;

import java.time.Instant;
import java.util.List;

public record EntryUndo(List<Long> ids, List<TimeRange> breaks, List<ClientBlockRequest> blocks,
                        @JsonInclude(JsonInclude.Include.NON_NULL) List<Entry> entries) {
    public record Entry(long id, String title, Instant from, Instant to) {}
}
