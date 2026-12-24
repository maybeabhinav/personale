package com.abhinavgpt.server.dto;

/** `aliveAt`: when a tracker that crashed was last seen. */
public record CloseSessionRequest(String timestamp, String bundleId, String sessionStartedAt, String aliveAt) {}
