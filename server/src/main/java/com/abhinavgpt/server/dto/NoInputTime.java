package com.abhinavgpt.server.dto;

import com.fasterxml.jackson.annotation.JsonInclude;

import java.time.Instant;
import java.time.LocalDate;

/** Recorded time in which nobody touched this computer, for example a call. It counts until the owner says that it was a break. */
public record NoInputTime(long id, LocalDate date, Instant from, Instant to, long seconds, String answer, boolean review,
                          String app, String detail, String client, String project) {

    /** `there` or `break`, or null as long as the owner said nothing. */
    public record Answer(Long id, String answer) {}

    /** The part of it in one row of the log. */
    public record Part(long id, Instant from, Instant to, @JsonInclude(JsonInclude.Include.NON_NULL) String answer) {}
}
