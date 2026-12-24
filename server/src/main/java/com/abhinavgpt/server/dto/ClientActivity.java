package com.abhinavgpt.server.dto;

import com.fasterxml.jackson.annotation.JsonInclude;

public record ClientActivity(String app, String bundleId, String domain, String detail, String category,
                             String client, String project, Long ruleId, String keyword, String lastDate, boolean billed, long seconds,
                             @JsonInclude(JsonInclude.Include.NON_NULL) String scope) {}
