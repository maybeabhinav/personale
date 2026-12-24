package com.abhinavgpt.server.dto;

import java.util.List;

public record ClientRulePreview(String keyword, long seconds, long movedSeconds, List<String> movedFrom,
                                long matchedSeconds, long lostSeconds, int days) {}
