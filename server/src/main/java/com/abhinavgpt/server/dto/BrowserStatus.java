package com.abhinavgpt.server.dto;

import java.time.Instant;

/** An old extension sends no version. A newer page with a version says that it was reloaded. */
public record BrowserStatus(String browser, Instant lastAt, boolean old) {}
