package com.abhinavgpt.server.dto;

/** What the owner says about a place. Null leaves the answer to the recorded work. */
public record PlaceMark(String name, Boolean shared) {}
