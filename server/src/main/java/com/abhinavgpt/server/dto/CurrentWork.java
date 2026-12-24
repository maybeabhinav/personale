package com.abhinavgpt.server.dto;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.annotation.JsonUnwrapped;

import java.time.Instant;

public record CurrentWork(@JsonUnwrapped ClientActivity activity, @JsonInclude(JsonInclude.Include.NON_NULL) String folder, Reason reason, Instant since, Instant lastEventAt, ClientWork work) {

    /** Why the activity has its client. */
    @JsonInclude(JsonInclude.Include.NON_NULL)
    public record Reason(Kind kind, String keyword, Long ruleId) {
        public enum Kind { rule, block, work, focus }

        public static Reason of(Kind kind) {
            return new Reason(kind, null, null);
        }
    }
}
