package com.abhinavgpt.server.dto;

import com.fasterxml.jackson.annotation.JsonInclude;

import java.util.List;

/** `conflict` is the saved rule that makes the server refuse this one. */
public record ClientRulePreview(String keyword, long seconds, long movedSeconds, List<String> movedFrom,
                                long matchedSeconds, long lostSeconds, int days,
                                @JsonInclude(JsonInclude.Include.NON_EMPTY) List<String> folders,
                                @JsonInclude(JsonInclude.Include.NON_NULL) Tie tie,
                                @JsonInclude(JsonInclude.Include.NON_NULL) Shared shared,
                                @JsonInclude(JsonInclude.Include.NON_NULL) Evidence.Choice conflict) {

    /** Time that nobody gets, because these rules of other clients match equally well. */
    public record Tie(long seconds, List<Evidence.Choice> rules) {}

    /** Why this project or folder cannot belong to one client. */
    public record Shared(String why, List<String> clients) {}
}
