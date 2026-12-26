package com.abhinavgpt.server.dto;

import com.abhinavgpt.server.entity.ClientRule;
import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.annotation.JsonUnwrapped;

import java.time.Instant;

public record CurrentWork(@JsonUnwrapped ClientActivity activity, @JsonInclude(JsonInclude.Include.NON_NULL) String folder, @JsonUnwrapped Evidence evidence, Reason reason, Instant since, Instant lastEventAt, ClientWork work) {

    /** Why the activity has its client. */
    @JsonInclude(JsonInclude.Include.NON_NULL)
    public record Reason(Kind kind, String keyword, Long ruleId) {
        public enum Kind { rule, never, fallback, project, thread, block, work, focus, personale }

        public static Reason of(Kind kind) {
            return new Reason(kind, null, null);
        }

        public static Reason of(ClientRule owner) {
            if (owner.id() == null) return of(owner.isFor(ClientRule.PERSONALE) ? Kind.personale : Kind.block);
            return new Reason(owner.scope() == null ? Kind.rule : Kind.valueOf(owner.scope()), owner.label() == null ? owner.keyword() : null, owner.id());
        }
    }
}
