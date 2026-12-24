package com.abhinavgpt.server.dto;

/** The client that got the same kind of work before, with its time and days as evidence. */
public record Suggestion(String client, String project, String why, int days, long seconds) {}
