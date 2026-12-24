package com.abhinavgpt.server.dto;

import java.util.List;

/** A project of T3 Code or a folder. `state` is mapped, shared or open, `why` says why it is shared: owner, name or clients. */
public record ClientPlace(String name, String state, String why, String client, String project, Long ruleId,
                          long seconds, long openSeconds, List<Part> clients) {

    public record Part(String client, long seconds) {}
}
