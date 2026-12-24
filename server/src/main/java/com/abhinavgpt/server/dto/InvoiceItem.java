package com.abhinavgpt.server.dto;

import java.math.BigDecimal;

/** A fixed price, an expense or a discount. The server computes the amount and ignores a sent one. */
public record InvoiceItem(String text, BigDecimal quantity, BigDecimal price, BigDecimal amount) {}
