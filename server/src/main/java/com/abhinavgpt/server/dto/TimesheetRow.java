package com.abhinavgpt.server.dto;

import java.util.List;

public record TimesheetRow(String date, String project, long seconds, List<String> descriptions, String note, boolean raw) {}
