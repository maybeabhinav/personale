package com.abhinavgpt.server.dto;

import java.time.Instant;

public record ExclusionResponse(long id, Instant from, Instant to, String reason, long seconds) {}
