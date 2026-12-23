package com.abhinavgpt.server.dto;

import java.time.LocalDate;

public record InvoiceState(LocalDate paidOn, boolean canceled) {}
