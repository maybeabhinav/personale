package com.abhinavgpt.server.dto;

/** A name in the recorded work without a client that can be a client. */
public record NameSuggestion(String name, String why, int days, long seconds) {}
