package com.abhinavgpt.server.dto;

import java.time.Instant;
import java.util.List;

public record BreakRequest(String title, Instant from, Instant to, List<ClientBlockRequest> blocks) {}
