package com.abhinavgpt.server.dto;

import java.time.Instant;

public record BrowserStatus(String browser, Instant lastAt) {}
