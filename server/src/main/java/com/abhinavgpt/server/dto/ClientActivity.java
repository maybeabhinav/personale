package com.abhinavgpt.server.dto;

public record ClientActivity(String app, String bundleId, String domain, String detail, String category,
                             String client, String project, Long ruleId, String keyword, String lastDate, boolean billed, long seconds) {}
