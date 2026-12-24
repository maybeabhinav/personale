package com.abhinavgpt.server.dto;

import java.util.List;

public record DeliveredWork(String client, String project, long seconds, String note, List<String> descriptions, boolean raw, boolean billed) {}
