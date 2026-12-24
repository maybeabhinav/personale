package com.abhinavgpt.server.dto;

import com.fasterxml.jackson.annotation.JsonInclude;

import java.util.List;

/** What can name the client: the project or folder, the T3 Code thread, and the rules of several clients that match equally well. */
@JsonInclude(JsonInclude.Include.NON_NULL)
public record Evidence(Place place, String threadId, List<Choice> choices) {

    /** A shared place holds work for several clients, so it never names one by itself. */
    public record Place(String name, boolean shared) {}

    public record Choice(String client, String project, String keyword, Long ruleId) {}
}
