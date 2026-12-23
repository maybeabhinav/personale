package com.abhinavgpt.server.dto;

import java.time.Instant;

public record BreakRequest(String title, Instant from, Instant to) {}
