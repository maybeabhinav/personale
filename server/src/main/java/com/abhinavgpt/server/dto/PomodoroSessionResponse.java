package com.abhinavgpt.server.dto;

import java.util.List;

public record PomodoroSessionResponse(
    Long id,
    String goal,
    String startedAt,       // ISO-8601
    String endedAt,         // ISO-8601, nullable
    int targetSeconds,
    int durationSeconds,
    String status,
    String client,
    List<ClientBlockRequest> given    // open time that the client got when the session ended
) {
    public PomodoroSessionResponse withGiven(List<ClientBlockRequest> ranges) {
        return new PomodoroSessionResponse(id, goal, startedAt, endedAt, targetSeconds, durationSeconds, status, client, ranges);
    }
}
