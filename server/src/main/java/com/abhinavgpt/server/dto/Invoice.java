package com.abhinavgpt.server.dto;

import java.math.BigDecimal;
import java.time.LocalDate;

/** `madePeriod`: the last step that made this invoice count also billed the hours, so they are open again when it goes. */
public record Invoice(Long id, String number, String client, String project, LocalDate fromDate, LocalDate toDate, LocalDate issuedOn,
                      LocalDate dueOn, BigDecimal net, BigDecimal tax, String currency, Long billedId, LocalDate paidOn, boolean canceled,
                      boolean madePeriod, BigDecimal taxPercent, BigDecimal itemsNet) {

    public BigDecimal gross() {
        return net.add(tax);
    }
}
