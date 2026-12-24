package com.abhinavgpt.server.dto;

public record AppSwitchEvent(
    String appName,
    String bundleId,
    String windowTitle,
    String enrichedContext,    // optional — app-specific extras (git branch, cwd, etc.)
    String timestamp,
    Integer maxSeconds         // optional — the longest time without a next event; longer means that the tracker stopped
) {}
