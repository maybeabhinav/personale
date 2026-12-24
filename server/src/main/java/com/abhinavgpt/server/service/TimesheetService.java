package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.FocusSessionEntry;
import com.abhinavgpt.server.dto.TimesheetNote;
import com.abhinavgpt.server.dto.TimesheetRow;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.BilledPeriodRepository;
import com.abhinavgpt.server.repository.ClientRuleRepository;
import com.abhinavgpt.server.repository.TimesheetNoteRepository;
import com.abhinavgpt.server.service.ActivityTimeService.Activity;
import com.abhinavgpt.server.service.ActivityTimeService.Span;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.TreeMap;
import java.util.function.Predicate;
import java.util.stream.Stream;

/** What a client can read on an invoice: hours per day and project, with the best description the day has. */
@Service
public class TimesheetService {

    private static final int MAX_DESCRIPTIONS = 4;
    private static final int MAX_NOTE = 1000;
    private static final Duration SHORTEST_PART = Duration.ofMinutes(1);

    record ClientRow(String client, TimesheetRow row) {}

    private record Owner(String client, String project) {}

    private record NoteKey(LocalDate date, Owner owner) {}

    private final ActivityTimeService activities;
    private final ClientRuleRepository rules;
    private final SessionReviewService reviews;
    private final TimesheetNoteRepository notes;
    private final BilledPeriodRepository billed;

    public TimesheetService(ActivityTimeService activities, ClientRuleRepository rules,
                            SessionReviewService reviews, TimesheetNoteRepository notes, BilledPeriodRepository billed) {
        this.billed = billed;
        this.notes = notes;
        this.activities = activities;
        this.rules = rules;
        this.reviews = reviews;
    }

    public List<TimesheetRow> rows(String client, String wanted, LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        return rows(from, to, zone, now, dayStartHour, rule -> rule.client().equals(client)
            && (wanted == null || wanted.equals(projectOf(rule)))).stream().map(ClientRow::row).toList();
    }

    /** The rows of all clients, without the time that is not client work. */
    List<ClientRow> rows(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        return rows(from, to, zone, now, dayStartHour, rule -> !ClientNames.NOT_CLIENT_WORK.equals(rule.client()));
    }

    private List<ClientRow> rows(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour, Predicate<ClientRule> wanted) {
        ActivityTimeService.checkRange(from, to);
        Map<NoteKey, String> written = new HashMap<>();
        notes.find(from, to).forEach(note -> written.put(new NoteKey(note.date(), new Owner(note.client(), note.project())), note.note()));
        ClientMatcher matcher = new ClientMatcher(rules.findAllSorted());
        Set<LocalDate> titled = reviews.titledDates(from, to);
        Map<LocalDate, List<Span>> days = activities.spansPerDay(from, to, zone, now, dayStartHour);
        return from.datesUntil(to.plusDays(1)).flatMap(date -> {
            Map<Owner, List<Span>> owners = new TreeMap<>(Comparator.comparing(Owner::client).thenComparing(Owner::project));
            for (Span span : days.get(date)) {
                ClientReportService.ownerOf(span.activity(), matcher).filter(wanted).ifPresent(rule ->
                    owners.computeIfAbsent(new Owner(rule.client(), projectOf(rule)), key -> new ArrayList<>()).add(span));
            }
            if (owners.isEmpty()) return Stream.empty();
            Map<FocusSessionEntry, String> titles = titled.contains(date) ? reviews.titles(date, zone, now, dayStartHour) : Map.of();
            return owners.entrySet().stream().map(entry -> new ClientRow(entry.getKey().client(), new TimesheetRow(date.toString(),
                entry.getKey().project().isEmpty() ? null : entry.getKey().project(), ActivityTimeService.sum(entry.getValue()) / 1000,
                describe(entry.getValue(), titles), written.get(new NoteKey(date, entry.getKey())), written(entry.getValue(), titles).isEmpty())));
        }).toList();
    }

    private static String projectOf(ClientRule rule) {
        return Objects.requireNonNullElse(rule.project(), "");
    }

    public void write(TimesheetNote request) {
        if (request.client() == null || request.date() == null || request.note() != null && request.note().length() > MAX_NOTE) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "a description needs a client, a date and at most " + MAX_NOTE + " characters");
        }
        boolean isBilled = billed.findAllSorted().stream().anyMatch(period -> period.holds(request.client(), request.project())
            && !request.date().isBefore(period.fromDate()) && !request.date().isAfter(period.toDate()));
        if (isBilled) throw new ResponseStatusException(HttpStatus.CONFLICT, "This day is billed. Reopen the period to change its text.");
        String text = request.note() == null ? "" : request.note().strip();
        TimesheetNote note = new TimesheetNote(request.client(), Objects.requireNonNullElse(request.project(), ""), request.date(), text);
        if (text.isEmpty()) notes.delete(note);
        else notes.save(note);
    }

    private static Set<String> written(List<Span> spans, Map<FocusSessionEntry, String> titles) {
        Set<String> written = new LinkedHashSet<>();
        titles.forEach((session, title) -> {
            Duration shared = spans.stream().map(span -> overlap(span, session)).reduce(Duration.ZERO, Duration::plus);
            if (shared.compareTo(SHORTEST_PART) >= 0) written.add(title);
        });
        spans.stream().map(Span::activity).filter(activity -> BreakService.OFFLINE_ID.equals(activity.bundleId()))
            .map(Activity::title).filter(Objects::nonNull).forEach(written::add);
        return written;
    }

    private static List<String> describe(List<Span> spans, Map<FocusSessionEntry, String> titles) {
        Set<String> written = written(spans, titles);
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
