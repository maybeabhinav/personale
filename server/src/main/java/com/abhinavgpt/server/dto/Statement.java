package com.abhinavgpt.server.dto;

import com.fasterxml.jackson.annotation.JsonInclude;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;

public record Statement(String client, String project, LocalDate from, LocalDate to, int rounding, BigDecimal taxPercent, String currency,
                        BigDecimal rate, boolean uniformRate, Long billedId, List<Line> lines, long seconds, BigDecimal hours,
                        BigDecimal net, BigDecimal tax, BigDecimal gross, long missing, String layout, Integer dueDays,
                        String invoiceNote, List<InvoiceLine> invoiceLines, List<InvoiceItem> items, BigDecimal timeNet, BigDecimal itemsNet) {

    /** A line to print. The text is the date, the project (null without one) or the period. A line with several rates has none. */
    public record InvoiceLine(String text, BigDecimal hours, BigDecimal rate, BigDecimal amount,
                              @JsonInclude(JsonInclude.Include.NON_NULL) String currency) {}

    public record Line(String date, String project, long seconds, BigDecimal hours, BigDecimal rate, BigDecimal amount,
                       List<String> descriptions, String note, boolean raw,
                       @JsonInclude(JsonInclude.Include.NON_NULL) String currency) {

        public Line in(String other) {
            return new Line(date, project, seconds, hours, rate, amount, descriptions, note, raw, other);
        }
    }
}
