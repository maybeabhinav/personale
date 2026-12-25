package com.abhinavgpt.server.dto;

/** The context is the project folder. After more than maxSeconds without a next event the tracker had stopped. */
public record AppSwitchEvent(
    String appName,
    String bundleId,
    String windowTitle,
    String enrichedContext,
    String timestamp,
    Integer maxSeconds,
    String threadId,
    Boolean privateWindow
) {
    /** Its title is never stored. */
    public boolean isPrivate() {
        return Boolean.TRUE.equals(privateWindow);
    }
}
