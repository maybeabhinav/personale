package com.abhinavgpt.server.dto;

import java.time.Instant;

public record ActivitySpan(String time, Instant from, Instant to, boolean away, String app, String bundleId, String domain, String detail,
                           String category, String client, String project, boolean assigned, Long breakId, long seconds) {}
