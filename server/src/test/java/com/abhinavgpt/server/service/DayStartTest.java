package com.abhinavgpt.server.service;

import com.abhinavgpt.server.entity.BilledPeriod;
import org.junit.jupiter.api.Test;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;

import static org.assertj.core.api.Assertions.assertThat;

class DayStartTest {

    private static final ZoneId BERLIN = ZoneId.of("Europe/Berlin");
    private static final ZoneId KOLKATA = ZoneId.of("Asia/Kolkata");
    private static final LocalDate SPRING = LocalDate.of(2026, 3, 29);
    private static final LocalDate AUTUMN = LocalDate.of(2026, 10, 25);

    @Test
    void theDayStartsByTheClockOnTheWallWhenTheClockChanges() {
        assertThat(ActivityTimeService.startOf(SPRING, BERLIN, 4)).isEqualTo("2026-03-29T02:00:00Z");
        assertThat(ActivityTimeService.startOf(AUTUMN, BERLIN, 4)).isEqualTo("2026-10-25T03:00:00Z");
        assertThat(ActivityTimeService.startOf(SPRING, BERLIN, 0)).isEqualTo("2026-03-28T23:00:00Z");
        assertThat(ActivityTimeService.startOf(SPRING, BERLIN, 2)).as("an hour that does not exist").isEqualTo("2026-03-29T01:00:00Z");
    }

    @Test
    void aZoneWithoutAChangeKeepsItsDays() {
        for (LocalDate day = LocalDate.of(2026, 1, 1); day.getYear() == 2026; day = day.plusDays(1)) {
            for (int hour = 0; hour < 24; hour++) {
                assertThat(ActivityTimeService.startOf(day, KOLKATA, hour)).isEqualTo(day.atStartOfDay(KOLKATA).plusHours(hour).toInstant());
            }
        }
    }

    @Test
    void aBilledPeriodKnowsTheHourOfItsDaysAlsoAtAChange() {
        for (LocalDate day : new LocalDate[] {SPRING, AUTUMN, LocalDate.of(2026, 6, 1)}) {
            Instant start = ActivityTimeService.startOf(day, BERLIN, 4);
            Instant end = ActivityTimeService.startOf(day.plusDays(1), BERLIN, 4);
            assertThat(new BilledPeriod(1L, "Acme", null, day, day, start, end, 0, null, null, end, null, null).dayStartHour(BERLIN)).isEqualTo(4);
        }
    }
}
