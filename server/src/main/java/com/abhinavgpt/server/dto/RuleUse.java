package com.abhinavgpt.server.dto;

import com.abhinavgpt.server.entity.ClientRule;
import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.annotation.JsonUnwrapped;

import java.time.LocalDate;

/** What a rule did in the last 30 days: its time, and the time that nobody got because of rules that match equally well. The last match is one of the last 90 days. */
public record RuleUse(@JsonUnwrapped ClientRule rule, long seconds, LocalDate lastMatch, boolean stale,
                      @JsonInclude(JsonInclude.Include.NON_NULL) ClientRulePreview.Tie tie) {}
