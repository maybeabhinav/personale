package com.abhinavgpt.server.dto;

import java.math.BigDecimal;
import java.time.LocalDate;

/** The fields of a statement that a URL can hold: all but the items. */
public record StatementQuery(String client, String project, LocalDate from, LocalDate to, Integer dayStartHour, Integer rounding,
                             BigDecimal rate, BigDecimal tax, BigDecimal taxPercent, String currency, Integer dueDays, String layout) {

    public StatementRequest toRequest() {
        return new StatementRequest(client, project, from, to, dayStartHour, rounding, rate, tax, taxPercent, currency, dueDays, layout, null);
    }
}
