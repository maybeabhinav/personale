package com.abhinavgpt.server.dto;

import java.util.List;

/** The same work went to one client by hand on several days, so this rule can do it from now on. */
public record RuleOffer(int days, long seconds, String why, ClientRuleRequest rule) {

    /** The blocks that the owner has just given to a client. */
    public record Request(int dayStartHour, List<ClientBlockRequest> blocks) {}

    public record Refusal(String client, String keyword, String scope, boolean refused) {}
}
