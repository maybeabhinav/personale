package com.abhinavgpt.server.dto;

import java.time.Instant;

public record TrackingState(Instant lastEventAt, Long trackerSilentSeconds, boolean openSession) {}
