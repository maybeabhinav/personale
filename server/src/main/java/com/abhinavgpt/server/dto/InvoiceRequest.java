package com.abhinavgpt.server.dto;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;

public record InvoiceRequest(String number, BillRequest bill, LocalDate issuedOn, LocalDate dueOn, BigDecimal net, BigDecimal tax,
                             BigDecimal taxPercent, String currency, String page, List<InvoiceItem> items, String layout) {}
