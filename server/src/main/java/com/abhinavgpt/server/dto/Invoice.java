package com.abhinavgpt.server.dto;

import java.math.BigDecimal;
import java.time.LocalDate;

public record Invoice(Long id, String number, String client, String project, LocalDate fromDate, LocalDate toDate, LocalDate issuedOn,
                      LocalDate dueOn, BigDecimal net, BigDecimal tax, String currency, Long billedId, LocalDate paidOn, boolean canceled) {}
