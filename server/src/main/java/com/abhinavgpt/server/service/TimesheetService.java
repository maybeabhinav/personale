package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.FocusSessionEntry;
import com.abhinavgpt.server.dto.SessionReviewResponse;
import com.abhinavgpt.server.dto.TimesheetRow;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.ClientRuleRepository;
import com.abhinavgpt.server.service.ActivityTimeService.Activity;
import com.abhinavgpt.server.service.ActivityTimeService.Span;
import org.springframework.stereotype.Service;

import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.TreeMap;

/** What a client can read on an invoice: hours per day and project, with the best description the day has. */
@Service
public class TimesheetService {

    private static final int MAX_DESCRIPTIONS = 4;
    private static final Duration SHORTEST_PART = Duration.ofMinutes(1);

    private final ActivityTimeService activities;
    private final ClientRuleRepository rules;
    private final StatsService stats;
    private final SessionReviewService reviews;

    public TimesheetService(ActivityTimeService activities, ClientRuleRepository rules, StatsService stats,
                            SessionReviewService reviews) {
        this.activities = activities;
        this.rules = rules;
        this.stats = stats;
        this.reviews = reviews;
    }

    public List<TimesheetRow> rows(String client, LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        ActivityTimeService.checkRange(from, to);
        ClientMatcher matcher = new ClientMatcher(rules.findAllSorted());
        return from.datesUntil(to.plusDays(1)).flatMap(date -> {
            Map<String, List<Span>> projects = new TreeMap<>();
            for (Span span : activities.spans(date, zone, now, dayStartHour)) {
                Optional<ClientRule> owner = ClientReportService.ownerOf(span.activity(), matcher).filter(rule -> rule.client().equals(client));
                owner.ifPresent(rule -> projects.computeIfAbsent(Objects.requireNonNullElse(rule.project(), ""), key -> new ArrayList<>()).add(span));
            }
            if (projects.isEmpty()) return java.util.stream.Stream.empty();
            Map<FocusSessionEntry, String> titles = sessionTitles(date, zone, now, dayStartHour);
            return projects.entrySet().stream().map(project -> new TimesheetRow(date.toString(),
                project.getKey().isEmpty() ? null : project.getKey(),
                project.getValue().stream().mapToLong(span -> Duration.between(span.from(), span.to()).toMillis()).sum() / 1000,
                describe(project.getValue(), titles)));
        }).toList();
    }

    private Map<FocusSessionEntry, String> sessionTitles(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        Map<String, String> byTime = new HashMap<>();
        for (SessionReviewResponse review : reviews.listForDate(date, zone, now, dayStartHour, null)) {
            if (review.title() != null && !review.title().isBlank()) byTime.put(review.startTime() + review.endTime(), review.title());
        }
        Map<FocusSessionEntry, String> titles = new HashMap<>();
        if (byTime.isEmpty()) return titles;
        for (FocusSessionEntry session : stats.getFocusSessions(date, zone, now, dayStartHour)) {
            String title = byTime.get(session.startTime() + session.endTime());
            if (title != null) titles.put(session, title);
        }
        return titles;
    }

    private static List<String> describe(List<Span> spans, Map<FocusSessionEntry, String> titles) {
        Set<String> written = new LinkedHashSet<>();
        titles.forEach((session, title) -> {
            Duration shared = spans.stream().map(span -> overlap(span, session)).reduce(Duration.ZERO, Duration::plus);
            if (shared.compareTo(SHORTEST_PART) >= 0) written.add(title);
        });
        spans.stream().map(Span::activity).filter(activity -> BreakService.OFFLINE_ID.equals(activity.bundleId()))
            .map(Activity::title).filter(Objects::nonNull).forEach(written::add);
        if (written.isEmpty()) {
            Map<String, Long> millis = new HashMap<>();
            for (Span span : spans) {
                Activity activity = span.activity();
                String text = activity.pageTitle() != null ? activity.pageTitle() : activity.title() != null ? activity.title() : activity.appName();
                millis.merge(text, Duration.between(span.from(), span.to()).toMillis(), Long::sum);
            }
            millis.entrySet().stream().sorted(Map.Entry.<String, Long>comparingByValue().reversed())
                .map(Map.Entry::getKey).forEach(written::add);
        }
        return written.stream().limit(MAX_DESCRIPTIONS).toList();
    }

    private static Duration overlap(Span span, FocusSessionEntry session) {
        Instant from = span.from().isAfter(session.startedAt()) ? span.from() : session.startedAt();
        Instant to = span.to().isBefore(session.endedAt()) ? span.to() : session.endedAt();
        return from.isBefore(to) ? Duration.between(from, to) : Duration.ZERO;
    }
}
