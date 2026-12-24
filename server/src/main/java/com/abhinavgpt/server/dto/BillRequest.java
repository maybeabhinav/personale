package com.abhinavgpt.server.dto;

import java.math.BigDecimal;
import java.time.LocalDate;

public record BillRequest(String client, String project, LocalDate from, LocalDate to, int dayStartHour, BigDecimal rate, Integer rounding,
                          String currency) {}
