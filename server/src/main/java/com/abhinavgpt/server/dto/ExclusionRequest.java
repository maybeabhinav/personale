package com.abhinavgpt.server.dto;

import java.time.Instant;

public record ExclusionRequest(Instant from, Instant to, String reason) {}
