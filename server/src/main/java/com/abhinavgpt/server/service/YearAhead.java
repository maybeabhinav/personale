package com.abhinavgpt.server.service;

import org.springframework.scheduling.TaskScheduler;
import org.springframework.stereotype.Component;

import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

/** Reads the last year soon after the first report, because the preview of a rule needs it. One month at a time, so that no request waits long. */
@Component
class YearAhead {

    private static final int DAYS = 365;
    private static final int DAYS_AT_ONCE = 31;
    private static final Duration FIRST_PAUSE = Duration.ofSeconds(4);
    private static final Duration PAUSE = Duration.ofMillis(150);

    private final ActivityTimeService activities;
    private final TaskScheduler scheduler;
    private final Set<Integer> known = ConcurrentHashMap.newKeySet();

    YearAhead(ActivityTimeService activities, TaskScheduler scheduler) {
        this.activities = activities;
        this.scheduler = scheduler;
    }

    void read(LocalDate last, ZoneId zone, int dayStartHour) {
        if (known.add(dayStartHour)) plan(last.minusDays(1), last.minusDays(DAYS), zone, dayStartHour, FIRST_PAUSE);
    }

    private void plan(LocalDate last, LocalDate first, ZoneId zone, int dayStartHour, Duration pause) {
        if (last.isBefore(first)) return;
        LocalDate start = last.minusDays(DAYS_AT_ONCE - 1);
        scheduler.schedule(() -> {
            activities.millisPerDay(start.isBefore(first) ? first : start, last, zone, Instant.now(), dayStartHour);
            plan(start.minusDays(1), first, zone, dayStartHour, PAUSE);
        }, Instant.now().plus(pause));
    }
}
