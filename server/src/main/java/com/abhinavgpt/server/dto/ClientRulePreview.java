package com.abhinavgpt.server.dto;

import com.fasterxml.jackson.annotation.JsonInclude;

import java.util.List;

public record ClientRulePreview(String keyword, long seconds, long movedSeconds, List<String> movedFrom,
                                long matchedSeconds, long lostSeconds, int days,
                                @JsonInclude(JsonInclude.Include.NON_EMPTY) List<String> folders) {}
