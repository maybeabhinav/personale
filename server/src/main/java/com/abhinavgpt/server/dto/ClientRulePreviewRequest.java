package com.abhinavgpt.server.dto;

import java.time.LocalDate;
import java.util.List;

public record ClientRulePreviewRequest(LocalDate from, LocalDate to, int dayStartHour, List<ClientRuleRequest> rules,
                                       Long replaces) {}
