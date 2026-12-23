package com.abhinavgpt.server.dto;

import java.time.Instant;

public record ClientBlockRequest(Instant from, Instant to, String client, String project) {}
