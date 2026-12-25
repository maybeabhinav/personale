package com.abhinavgpt.server.dto;

/** `ended` says that the focus left the browser. It ends the page of its own `profile` only. */
public record BrowserEventRequest(
    String domain,
    String title,
    String url,
    String browser,
    String timestamp,
    String version,
    String profile,
    Boolean ended
) {}
