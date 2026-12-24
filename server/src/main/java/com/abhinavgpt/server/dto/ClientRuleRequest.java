package com.abhinavgpt.server.dto;

public record ClientRuleRequest(String client, String project, String keyword, String app, String scope) {}
