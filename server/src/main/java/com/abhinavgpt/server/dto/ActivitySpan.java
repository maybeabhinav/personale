package com.abhinavgpt.server.dto;

public record ActivitySpan(String time, boolean away, String app, String bundleId, String domain, String detail,
                           String category, String client, Long breakId, long seconds) {}
