package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.FocusSessionEntry;
import com.abhinavgpt.server.dto.TimesheetNote;
import com.abhinavgpt.server.dto.TimesheetRow;
import com.abhinavgpt.server.entity.ClientRule;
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
import java.util.Comparator;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.TreeMap;
import java.util.function.Function;
import java.util.function.Predicate;

/** What a client can read on an invoice: hours per day and project, with the best description the day has. */
@Service
public class TimesheetService {

    private static final int MAX_DESCRIPTIONS = 4;
    private static final int MAX_NOTE = 1000;
    private static final Duration SHORTEST_PART = Duration.ofMinutes(1);

    record ClientRow(String client, TimesheetRow row, boolean billed) {}

    private record Owner(String client, String project, boolean billed) {}

    private record NoteKey(LocalDate date, String client, String project) {}

    private final ActivityTimeService activities;
    private final ClientOwners owners;
    private final SessionReviewService reviews;
    private final TimesheetNoteRepository notes;
    private final BillingSwitch billing;

    TimesheetService(ActivityTimeService activities, ClientOwners owners,
                            SessionReviewService reviews, TimesheetNoteRepository notes, BillingSwitch billing) {
        this.billing = billing;
        this.notes = notes;
        this.activities = activities;
        this.owners = owners;
        this.reviews = reviews;
    }

    public List<TimesheetRow> rows(String client, String wanted, LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        return rows(from, to, zone, now, dayStartHour, false, rule -> rule.client().equals(client)
            && (wanted == null || wanted.equals(projectOf(rule)))).stream().map(ClientRow::row).toList();
    }

    /** The rows of all clients, without the time that is not client work. */
    List<ClientRow> rows(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        return rows(from, to, zone, now, dayStartHour, false, TimesheetService::isClientWork);
    }

    /** The rows of one client or of all clients. A day that is billed in part has one row for the billed time and one for the open time. */
    List<ClientRow> billedAndOpenRows(String client, LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        return rows(from, to, zone, now, dayStartHour, true, client == null ? TimesheetService::isClientWork : rule -> rule.client().equals(client));
    }

    private static boolean isClientWork(ClientRule rule) {
        return !ClientNames.NOT_CLIENT_WORK.equals(rule.client());
    }

    private List<ClientRow> rows(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour, boolean billedApart,
                                 Predicate<ClientRule> wanted) {
        Map<LocalDate, Map<Activity, Long>> days = activities.millisPerDay(from, to, zone, now, dayStartHour);
        Map<NoteKey, String> written = new HashMap<>();
        notes.find(from, to).forEach(note -> written.put(new NoteKey(note.date(), note.client(), note.project()), note.note()));
        Map<LocalDate, Map<FocusSessionEntry, String>> titles = reviews.titles(from, to, zone, now, dayStartHour);
        Map<LocalDate, List<Span>> spans = activities.spansPerDay(List.copyOf(titles.keySet()), zone, now, dayStartHour);
        Function<Activity, Optional<ClientRule>> ownerOf = owners.now();
        return days.entrySet().stream().flatMap(day -> {
            LocalDate date = day.getKey();
            Map<Owner, Map<Activity, Long>> parts = new TreeMap<>(Comparator.comparing(Owner::client).thenComparing(Owner::project).thenComparing(Owner::billed));
            day.getValue().forEach((activity, millis) -> ownerOf.apply(activity).filter(wanted).ifPresent(rule ->
                parts.computeIfAbsent(new Owner(rule.client(), projectOf(rule), billedApart && activity.isBilled()), key -> new LinkedHashMap<>()).put(activity, millis)));
            return parts.entrySet().stream().map(part -> {
                Owner owner = part.getKey();
                Set<String> texts = written(part.getValue().keySet(), spans.getOrDefault(date, List.of()), titles.getOrDefault(date, Map.of()));
                return new ClientRow(owner.client(), new TimesheetRow(date.toString(), owner.project().isEmpty() ? null : owner.project(),
                    part.getValue().values().stream().mapToLong(Long::longValue).sum() / 1000,
                    describe(part.getValue(), texts), written.get(new NoteKey(date, owner.client(), owner.project())), texts.isEmpty()),
                    owner.billed());
            });
        }).toList();
    }

    private static String projectOf(ClientRule rule) {
        return Objects.requireNonNullElse(rule.project(), "");
    }

    public void write(TimesheetNote request) {
        if (request.client() == null || request.date() == null || request.note() != null && request.note().length() > MAX_NOTE) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "a description needs a client, a date and at most " + MAX_NOTE + " characters");
        }
        boolean isBilled = billing.periods().stream().anyMatch(period -> period.holds(request.client(), request.project())
            && period.touches(request.date(), request.date()));
        if (isBilled) throw new ResponseStatusException(HttpStatus.CONFLICT, "This day is billed. Reopen the period to change its text.");
        String text = request.note() == null ? "" : request.note().strip();
        TimesheetNote note = new TimesheetNote(request.client(), Objects.requireNonNullElse(request.project(), ""), request.date(), text);
        if (text.isEmpty()) notes.delete(note);
        else notes.save(note);
    }

    private static Set<String> written(Set<Activity> work, List<Span> spans, Map<FocusSessionEntry, String> titles) {
        Set<String> written = new LinkedHashSet<>();
        List<Span> own = spans.stream().filter(span -> work.contains(span.activity())).toList();
        titles.forEach((session, title) -> {
            Duration shared = own.stream().map(span -> overlap(span, session)).reduce(Duration.ZERO, Duration::plus);
            if (shared.compareTo(SHORTEST_PART) >= 0) written.add(title);
        });
        work.stream().filter(activity -> BreakService.OFFLINE_ID.equals(activity.bundleId()) && !ShortPauseService.TITLE.equals(activity.title()))
            .map(Activity::title).filter(Objects::nonNull).forEach(written::add);
        return written;
    }

    private static List<String> describe(Map<Activity, Long> work, Set<String> written) {
        if (!written.isEmpty()) return written.stream().limit(MAX_DESCRIPTIONS).toList();
        Map<String, Long> millis = new HashMap<>();
        work.forEach((activity, ms) -> {
            if (!ShortPauseService.TITLE.equals(activity.title())) millis.merge(activity.pageTitle() != null ? activity.pageTitle()
            : activity.title() != null ? activity.title() : activity.appName(), ms, Long::sum);
        });
        return millis.entrySet().stream().sorted(Map.Entry.<String, Long>comparingByValue().reversed())
            .limit(MAX_DESCRIPTIONS).map(Map.Entry::getKey).toList();
    }

    private static Duration overlap(Span span, FocusSessionEntry session) {
        Instant from = span.from().isAfter(session.startedAt()) ? span.from() : session.startedAt();
        Instant to = span.to().isBefore(session.endedAt()) ? span.to() : session.endedAt();
        return from.isBefore(to) ? Duration.between(from, to) : Duration.ZERO;
    }
}
