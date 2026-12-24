package com.abhinavgpt.server.dto;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;

/** `rate`, `tax` and `layout` win over the values of the client. `taxPercent`, `currency` and `dueDays` count only for a client without its own. */
public record StatementRequest(String client, String project, LocalDate from, LocalDate to, Integer dayStartHour, Integer rounding,
                               BigDecimal rate, BigDecimal tax, BigDecimal taxPercent, String currency, Integer dueDays, String layout,
                               List<InvoiceItem> items) {}
