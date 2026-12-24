package com.abhinavgpt.server.dto;

import java.math.BigDecimal;

/** Gross amounts of the invoices that are not paid. The open ones include the overdue ones. */
public record InvoiceTotal(String currency, BigDecimal open, BigDecimal overdue, long openCount, long overdueCount) {}
