package com.abhinavgpt.server.dto;

public record TitleChangeEvent(String appName, String bundleId, String windowTitle, String enrichedContext, String timestamp, String threadId) {}
