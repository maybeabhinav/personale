package com.abhinavgpt.server.dto;

import java.time.LocalDate;

public record TimesheetNote(String client, String project, LocalDate date, String note) {}
