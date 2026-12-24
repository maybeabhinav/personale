package com.abhinavgpt.server.dto;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;

public record Statement(String client, String project, LocalDate from, LocalDate to, int rounding, BigDecimal taxPercent, String currency,
                        BigDecimal rate, boolean uniformRate, Long billedId, List<Line> lines, long seconds, BigDecimal hours,
                        BigDecimal net, BigDecimal tax, BigDecimal gross, long missing) {

    public record Line(String date, String project, long seconds, BigDecimal hours, BigDecimal rate, BigDecimal amount,
                       List<String> descriptions, String note, boolean raw) {}
}
