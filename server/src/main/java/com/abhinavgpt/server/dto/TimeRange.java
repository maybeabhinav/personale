package com.abhinavgpt.server.dto;

import java.time.Instant;
import java.util.Optional;

public record TimeRange(Instant from, Instant to) {

    public Optional<TimeRange> shared(TimeRange other) {
        Instant start = from.isAfter(other.from) ? from : other.from;
        Instant end = to.isBefore(other.to) ? to : other.to;
        return start.isBefore(end) ? Optional.of(new TimeRange(start, end)) : Optional.empty();
    }
}
