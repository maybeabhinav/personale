package com.abhinavgpt.server.dto;

import java.math.BigDecimal;
import java.util.Map;

public record ClientSettings(String client, BigDecimal rate, BigDecimal monthlyHours, boolean archived, String address,
                             String currency, Map<String, BigDecimal> projectRates, BigDecimal taxPercent, Integer dueDays, String invoiceNote,
                             String invoiceLayout) {}
