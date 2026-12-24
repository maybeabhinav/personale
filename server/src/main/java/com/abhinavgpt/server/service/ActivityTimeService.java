package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.TimeRange;
import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.entity.BilledPeriod;
import com.abhinavgpt.server.entity.BrowserEvent;
import com.abhinavgpt.server.entity.ClientBlock;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.entity.Exclusion;
import com.abhinavgpt.server.entity.TitleEvent;
import com.abhinavgpt.server.repository.AppSessionRepository;
import com.abhinavgpt.server.repository.BilledPeriodRepository;
import com.abhinavgpt.server.repository.BrowserEventRepository;
import com.abhinavgpt.server.repository.ClientBlockRepository;
import com.abhinavgpt.server.repository.ExclusionRepository;
import com.abhinavgpt.server.repository.TitleEventRepository;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.function.Function;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import java.util.stream.Stream;

@Service
public class ActivityTimeService {

    private static final int MAX_DAYS = 366;
    private static final Duration LONGEST_SESSION = Duration.ofHours(4);
    private static final Pattern LEADING_NOISE = Pattern.compile("^(?:[^\\p{L}\\p{N}(]+|\\(\\d+\\+?\\)\\s*)+");

    public record BilledKey(String client, String project) {}

    public record Activity(String appName, String bundleId, String title, String context,
                           String domain, String pageTitle, String url,
                           String client, String project, Set<BilledKey> billed) {

        static Activity of(AppSession s) {
            return new Activity(s.getAppName(), s.getBundleId(), s.getWindowTitle(), s.getEnrichedContext(),
                null, null, null, null, null, Set.of());
        }

        Activity withTitle(String newTitle) {
            String page = pageTitle == null ? "" : LEADING_NOISE.matcher(pageTitle).replaceFirst("").strip();
            boolean samePage = !page.isEmpty() && newTitle != null && newTitle.contains(page);
            return samePage
                ? new Activity(appName, bundleId, newTitle, null, domain, pageTitle, url, client, project, billed)
                : new Activity(appName, bundleId, newTitle, null, null, null, null, client, project, billed);
        }

        Activity withPage(BrowserEvent e) {
            return new Activity(appName, bundleId, null, null, e.getDomain(), e.getTitle(), e.getUrl(), client, project, billed);
        }

        Activity ownedBy(ClientBlock block) {
            return new Activity(appName, bundleId, title, context, domain, pageTitle, url,
                block == null ? null : block.client(), block == null ? null : block.project(), billed);
        }

        Activity billedFor(Set<BilledKey> clients) {
            return new Activity(appName, bundleId, title, context, domain, pageTitle, url, client, project, clients);
        }

        boolean isOpenFor(ClientRule rule) {
            return !isBilled(rule.client(), rule.project());
        }

        boolean isBilled(String owner, String part) {
            return billed.contains(new BilledKey(owner, null)) || billed.contains(new BilledKey(owner, part == null ? "" : part));
        }

        String text() {
            return Stream.of(appName, title, context, domain, pageTitle, url)
                .filter(Objects::nonNull).collect(Collectors.joining("\n"));
        }

        List<String> apps() {
            return Stream.of(appName, bundleId, domain).filter(Objects::nonNull).toList();
        }

        String detail() {
            return Stream.of(domain, pageTitle != null ? pageTitle : title)
                .filter(Objects::nonNull).collect(Collectors.joining(" - "));
        }
    }

    public record Span(Activity activity, Long sessionId, Instant from, Instant to) {}

    public record Recorded(List<AppSession> sessions, List<BrowserEvent> pages, List<TitleEvent> titles,
                           List<ClientBlock> blocks, List<BilledPeriod> billed, List<Exclusion> exclusions) {

        Recorded withExcludedTime() {
            return new Recorded(sessions, pages, titles, blocks, billed, List.of());
        }

        List<AppSession> countedSessions() {
            return counted(sessions, exclusions);
        }

        Recorded during(Instant start, Instant end) {
            Instant eventsFrom = start.minus(LONGEST_SESSION);
            return new Recorded(
                sessions.subList(0, firstAtOrAfter(sessions, AppSession::getStartedAt, end)).stream()
                    .filter(session -> session.getEndedAt() == null || !session.getEndedAt().isBefore(start)).toList(),
                between(pages, BrowserEvent::getTimestamp, eventsFrom, end),
                between(titles, TitleEvent::timestamp, eventsFrom, end),
                blocks.stream().filter(block -> block.startedAt().isBefore(end) && block.endedAt().isAfter(start)).toList(),
                billed.stream().filter(period -> period.startedAt().isBefore(end) && period.endedAt().isAfter(start)).toList(),
                exclusions.stream().filter(exclusion -> exclusion.startedAt().isBefore(end) && exclusion.endedAt().isAfter(start)).toList());
        }
    }

    private record Change(Instant at, Function<Activity, Activity> apply) {}

    private final AppSessionRepository sessions;
    private final BrowserEventRepository pages;
    private final TitleEventRepository titles;
    private final ClientBlockRepository blocks;
    private final BilledPeriodRepository billed;
    private final ExclusionRepository exclusions;
    private final CategoryResolver categories;
    private final ClosedDayCache closedDays;

    public ActivityTimeService(AppSessionRepository sessions, BrowserEventRepository pages,
                               TitleEventRepository titles, ClientBlockRepository blocks, BilledPeriodRepository billed,
                               ExclusionRepository exclusions, CategoryResolver categories,
                               ClosedDayCache closedDays) {
        this.sessions = sessions;
        this.pages = pages;
        this.titles = titles;
        this.blocks = blocks;
        this.billed = billed;
        this.exclusions = exclusions;
        this.categories = categories;
        this.closedDays = closedDays;
    }

    public Map<Activity, Long> millis(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        checkRange(from, to);
        prepare(from, to, zone, now, dayStartHour);
        Map<Activity, Long> millis = new HashMap<>();
        from.datesUntil(to.plusDays(1)).forEach(date -> closedDays.get("activities", date, zone, dayStartHour, now, () ->
            millisPerActivity(spans(date, zone, now, dayStartHour)))
            .forEach((activity, ms) -> millis.merge(activity, ms, Long::sum)));
        return millis;
    }

    void prepare(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        closedDays.fill("activities", from, to, zone, dayStartHour, now,
            (first, last) -> load(startOf(first, zone, dayStartHour), startOf(last.plusDays(1), zone, dayStartHour)),
            (date, recorded) -> {
                Instant start = startOf(date, zone, dayStartHour);
                Instant end = startOf(date.plusDays(1), zone, dayStartHour);
                return millisPerActivity(spans(recorded.during(start, end), start, end, now));
            });
    }

    Map<LocalDate, List<Span>> spansPerDay(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        Map<LocalDate, List<Span>> days = new HashMap<>();
        for (LocalDate first = from; !first.isAfter(to); first = first.plusDays(ClosedDayCache.DAYS_PER_READ)) {
            LocalDate next = first.plusDays(ClosedDayCache.DAYS_PER_READ);
            LocalDate end = next.isAfter(to) ? to.plusDays(1) : next;
            Recorded recorded = load(startOf(first, zone, dayStartHour), startOf(end, zone, dayStartHour));
            first.datesUntil(end).forEach(date -> {
                Instant start = startOf(date, zone, dayStartHour);
                Instant stop = startOf(date.plusDays(1), zone, dayStartHour);
                days.put(date, spans(recorded.during(start, stop), start, stop, now));
            });
        }
        return days;
    }

    static Instant startOf(LocalDate date, ZoneId zone, int dayStartHour) {
        return date.atStartOfDay(zone).plusHours(dayStartHour).toInstant();
    }

    static void checkRange(LocalDate from, LocalDate to) {
        long days = ChronoUnit.DAYS.between(from, to) + 1;
        if (days < 1 || days > MAX_DAYS) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "range must be 1 to " + MAX_DAYS + " days");
        }
    }

    public String categoryOf(Activity activity) {
        return activity.domain() != null
            ? categories.categoryForDomain(activity.domain())
            : categories.categoryForBundle(activity.bundleId() != null ? activity.bundleId() : activity.appName());
    }

    static long sum(List<Span> spans) {
        return spans.stream().mapToLong(span -> Duration.between(span.from(), span.to()).toMillis()).sum();
    }

    private static Map<Activity, Long> millisPerActivity(List<Span> spans) {
        Map<Activity, Long> millis = new HashMap<>();
        spans.forEach(span -> millis.merge(span.activity(), Duration.between(span.from(), span.to()).toMillis(), Long::sum));
        return millis;
    }

    public List<Span> dayWithBreaks(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        Instant start = date.atStartOfDay(zone).plusHours(dayStartHour).toInstant();
        Instant end = date.plusDays(1).atStartOfDay(zone).plusHours(dayStartHour).toInstant();
        List<Span> all = new ArrayList<>(spans(date, zone, now, dayStartHour));
        for (AppSession session : sessions.findSessionsOverlapping(start, end)) {
            if ("idle".equals(session.getKind())) {
                add(all, null, session.getId(), SessionMergeService.effectiveStart(session, start), SessionMergeService.effectiveEnd(session, end, now));
            }
        }
        all.sort(Comparator.comparing(Span::from));
        return all;
    }

    public List<Span> spans(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        Instant start = startOf(date, zone, dayStartHour);
        Instant end = startOf(date.plusDays(1), zone, dayStartHour);
        return spans(load(start, end), start, end, now);
    }

    public Recorded load(Instant start, Instant end) {
        return load(sessions.findSessionsOverlapping(start, end), start, end);
    }

    private Recorded load(List<AppSession> daySessions, Instant start, Instant end) {
        Instant eventsFrom = start.minus(LONGEST_SESSION);
        return new Recorded(daySessions.stream().sorted(Comparator.comparing(AppSession::getStartedAt)).toList(),
            pages.findByStartedAtBetween(eventsFrom, end), titles.findInWindow(eventsFrom, end),
            blocks.findOverlapping(start, end), billed.findOverlapping(start, end), exclusions.findOverlapping(start, end));
    }

    public List<Span> spans(List<AppSession> daySessions, Instant start, Instant end, Instant now) {
        return spans(load(daySessions, start, end), start, end, now);
    }

    public List<Span> spans(Recorded recorded, Instant start, Instant end, Instant now) {
        List<Span> spans = new ArrayList<>();
        for (AppSession session : recorded.sessions()) {
            if ("idle".equals(session.getKind())) continue;
            Instant to = SessionMergeService.effectiveEnd(session, end, now);
            Activity activity = Activity.of(session);
            Instant at = session.getStartedAt();
            for (Change change : changesDuring(session, at, to, recorded)) {
                add(spans, activity, session.getId(), latest(at, start), change.at());
                activity = change.apply().apply(activity);
                at = change.at();
            }
            add(spans, activity, session.getId(), latest(at, start), to);
        }
        return markBilled(countedSpans(spans, recorded.exclusions()), recorded.billed());
    }

    private static List<Span> countedSpans(List<Span> spans, List<Exclusion> exclusions) {
        if (exclusions.isEmpty()) return spans;
        return spans.stream().flatMap(span -> countedParts(span.from(), span.to(), exclusions).stream()
            .map(part -> new Span(span.activity(), span.sessionId(), part.from(), part.to()))).toList();
    }

    static List<AppSession> counted(List<AppSession> sessions, List<Exclusion> exclusions) {
        if (exclusions.isEmpty()) return sessions;
        return sessions.stream().flatMap(session -> "idle".equals(session.getKind()) ? Stream.of(session)
            : countedParts(session.getStartedAt(), session.getEndedAt(), exclusions).stream()
                .map(part -> session.during(part.from(), part.to()))).toList();
    }

    /** The parts of a time that no exclusion covers. A session that is still open has no end. */
    static List<TimeRange> countedParts(Instant from, Instant to, List<Exclusion> exclusions) {
        List<Exclusion> hits = exclusions.stream().filter(exclusion -> exclusion.endedAt().isAfter(from)
            && (to == null || exclusion.startedAt().isBefore(to))).toList();
        if (hits.isEmpty()) return List.of(new TimeRange(from, to));
        List<TimeRange> parts = new ArrayList<>();
        Instant at = from;
        for (Exclusion hit : hits) {
            if (hit.startedAt().isAfter(at)) parts.add(new TimeRange(at, hit.startedAt()));
            at = latest(at, hit.endedAt());
        }
        if (to == null || at.isBefore(to)) parts.add(new TimeRange(at, to));
        return parts;
    }

    List<Exclusion> exclusions(Instant start, Instant end) {
        return exclusions.findOverlapping(start, end);
    }

    private List<Span> markBilled(List<Span> spans, List<BilledPeriod> periods) {
        if (periods.isEmpty()) return spans;
        return spans.stream().map(span -> {
            Set<BilledKey> clients = periods.stream().filter(period -> period.covers(span.from(), span.to()))
                .map(period -> new BilledKey(period.client(), period.project())).collect(Collectors.toUnmodifiableSet());
            return new Span(span.activity().billedFor(clients), span.sessionId(), span.from(), span.to());
        }).toList();
    }

    public Optional<Activity> current(Instant now) {
        return sessions.readActiveSession().filter(session -> !"idle".equals(session.getKind()))
            .map(session -> spans(load(List.of(session), session.getStartedAt(), now.plusSeconds(1)), session.getStartedAt(), now.plusSeconds(1), now.plusSeconds(1)))
            .filter(spans -> !spans.isEmpty()).map(spans -> spans.getLast().activity());
    }

    private List<Change> changesDuring(AppSession session, Instant from, Instant to, Recorded recorded) {
        List<Change> changes = new ArrayList<>();
        for (ClientBlock block : recorded.blocks()) {
            if (!block.startedAt().isBefore(to) || !block.endedAt().isAfter(from)) continue;
            changes.add(new Change(latest(block.startedAt(), from), a -> a.ownedBy(block)));
            if (block.endedAt().isBefore(to)) changes.add(new Change(block.endedAt(), a -> a.ownedBy(null)));
        }
        for (TitleEvent e : between(recorded.titles(), TitleEvent::timestamp, from, to)) {
            if (Objects.equals(e.bundleId(), session.getBundleId())) {
                changes.add(new Change(e.timestamp(), a -> a.withTitle(e.title())));
            }
        }
        if (categories.isBrowserBundle(session.getBundleId())) {
            for (BrowserEvent e : between(recorded.pages(), BrowserEvent::getTimestamp, from, to)) {
                changes.add(new Change(e.getTimestamp(), a -> a.withPage(e)));
            }
        }
        changes.sort(Comparator.comparing(Change::at));
        return changes;
    }

    private static <T> List<T> between(List<T> sorted, Function<T, Instant> time, Instant from, Instant to) {
        int first = firstAtOrAfter(sorted, time, from);
        return sorted.subList(first, Math.max(first, firstAtOrAfter(sorted, time, to)));
    }

    private static <T> int firstAtOrAfter(List<T> sorted, Function<T, Instant> time, Instant instant) {
        int low = 0;
        int high = sorted.size();
        while (low < high) {
            int mid = (low + high) >>> 1;
            if (time.apply(sorted.get(mid)).isBefore(instant)) low = mid + 1;
            else high = mid;
        }
        return low;
    }

    private static void add(List<Span> spans, Activity activity, Long sessionId, Instant from, Instant to) {
        if (from.isBefore(to)) spans.add(new Span(activity, sessionId, from, to));
    }

    private static Instant latest(Instant a, Instant b) {
        return a.isAfter(b) ? a : b;
    }
}
