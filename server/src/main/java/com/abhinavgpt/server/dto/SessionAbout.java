package com.abhinavgpt.server.dto;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.annotation.JsonUnwrapped;

/** A session with what it was about, by the rules of now. */
public record SessionAbout(@JsonUnwrapped FocusSessionEntry session, @JsonInclude(JsonInclude.Include.NON_NULL) Work work) {

    /** The owner of the most time in the session and the longest title there that says something. No client when that time is unassigned, and only the app when no title says anything. */
    @JsonInclude(JsonInclude.Include.NON_NULL)
    public record Work(String client, String project, String place, String app, String bundleId, String domain, String detail) {}
}
