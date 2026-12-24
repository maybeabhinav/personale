package com.abhinavgpt.server.dto;

import java.time.Instant;

public record EntryRequest(String title, String client, String project, Instant from, Instant to, Boolean fillGaps) {}
