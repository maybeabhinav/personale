package com.abhinavgpt.server.dto;

import com.fasterxml.jackson.annotation.JsonInclude;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;

public record BillingOverview(LocalDate from, LocalDate to, long unassignedSeconds, List<Row> rows, List<Client> clients,
                              List<Total> totals) {

    public record Row(String client, String project, long seconds, BigDecimal hours, BigDecimal rate, String currency, BigDecimal amount,
                      int lines, long missing, Period billed, List<Period> billedParts, InvoiceSummary invoice,
                      @JsonInclude(JsonInclude.Include.NON_NULL) Boolean mixedCurrency, boolean uniformRate) {}

    public record Client(String client, long seconds, BigDecimal hours, BigDecimal amount, String currency, int lines, long missing,
                         Period billed, InvoiceSummary invoice, boolean perProject,
                         @JsonInclude(JsonInclude.Include.NON_NULL) Boolean mixedCurrency, boolean uniformRate) {}

    public record Period(long id, LocalDate fromDate, LocalDate toDate, String project, long seconds) {}

    public record InvoiceSummary(long id, String number, LocalDate paidOn, boolean canceled, BigDecimal net, BigDecimal tax, String currency,
                                 BigDecimal gross) {}

    public record Total(String currency, BigDecimal hours, BigDecimal amount, BigDecimal billedAmount, BigDecimal openAmount) {}
}
