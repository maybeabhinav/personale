package com.abhinavgpt.server.dto;

import java.time.Instant;

public record BackupStatus(String folder, boolean daily, int count, Instant lastAt) {}
