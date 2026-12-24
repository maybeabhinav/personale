package com.abhinavgpt.server.service;

import com.abhinavgpt.server.entity.BilledPeriod;
import com.abhinavgpt.server.repository.BilledPeriodRepository;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;

import java.time.Instant;
import java.util.List;

/** Billing is off until the user turns it on. While it is off, billed periods stay stored, and only the billing endpoints know them. */
@Component
public class BillingSwitch {

    private static final String NAME = "billing";

    private final JdbcClient database;
    private final BilledPeriodRepository billed;
    private final ClosedDayCache closedDays;
    private volatile Boolean known;

    BillingSwitch(JdbcClient database, BilledPeriodRepository billed, ClosedDayCache closedDays) {
        this.database = database;
        this.billed = billed;
        this.closedDays = closedDays;
    }

    public boolean isOn() {
        if (known == null) known = database.sql("SELECT value FROM server_settings WHERE name = ?").param(NAME)
            .query(String.class).optional().map(Boolean::parseBoolean).orElse(false);
        return known;
    }

    public synchronized void turn(boolean on) {
        database.sql("INSERT INTO server_settings (name, value) VALUES (?, ?) ON CONFLICT (name) DO UPDATE SET value = excluded.value")
            .params(NAME, String.valueOf(on)).update();
        known = on;
        closedDays.forgetAll();
    }

    List<BilledPeriod> periodsDuring(Instant start, Instant end) {
        return isOn() ? billed.findOverlapping(start, end) : List.of();
    }

    List<BilledPeriod> periods() {
        return isOn() ? billed.findAllSorted() : List.of();
    }
}
