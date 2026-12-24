package com.abhinavgpt.server.dto;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;

public record OpenMonth(String month, LocalDate from, LocalDate to, List<String> clients, List<Amount> open, long unassignedSeconds) {

    public record Amount(String currency, BigDecimal amount) {}
}
