package com.abhinavgpt.server.dto;

import java.time.LocalDate;

public record BillRequest(String client, LocalDate from, LocalDate to, int dayStartHour) {}
