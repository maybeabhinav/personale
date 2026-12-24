package com.abhinavgpt.server.entity;

import org.springframework.data.annotation.Id;
import org.springframework.data.relational.core.mapping.Table;

import java.math.BigDecimal;

@Table("client_profiles")
public record ClientProfile(@Id String client, BigDecimal rate, BigDecimal monthlyHours, boolean archived, String address, String currency,
                            BigDecimal taxPercent, Integer dueDays, String invoiceNote, String invoiceLayout) {}
