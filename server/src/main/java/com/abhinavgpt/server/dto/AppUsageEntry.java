package com.abhinavgpt.server.dto;

public record AppUsageEntry(String app, String bundleId, String domain, String category, long seconds) {}
