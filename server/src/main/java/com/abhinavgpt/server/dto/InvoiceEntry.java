package com.abhinavgpt.server.dto;

import com.fasterxml.jackson.annotation.JsonUnwrapped;

import java.math.BigDecimal;
import java.util.List;

/** A stored invoice with what follows from it today: "open", "overdue", "paid" or "canceled", and if the hours of a canceled one are not billed again. */
public record InvoiceEntry(@JsonUnwrapped Invoice invoice, BigDecimal gross, String state, boolean restorable, List<InvoiceItem> items) {}
