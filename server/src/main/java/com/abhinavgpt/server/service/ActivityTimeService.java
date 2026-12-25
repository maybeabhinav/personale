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
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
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
    private static final int LAST_YEAR = 9999;
    private static final Duration LONGEST_SESSION = Duration.ofHours(4);
    private static final Pattern LEADING_NOISE = Pattern.compile("^(?:[^\\p{L}\\p{N}(]+|\\(\\d+\\+?\\)\\s*)+");

    private static final String REMOTE_ID = "t3code-remote";
    /** The browser reports its page at once, the tracker sees the window at its next look. */
    private static final Duration LONGEST_LOOK = Duration.ofSeconds(2);
    private static final Duration LONGEST_ACTIVITY = Duration.ofHours(12);

    public record BilledKey(String client, String project) {}

    public record Activity(String appName, String bundleId, String title, String context, String threadId,
                           String domain, String pageTitle, String url,
                           String client, String project, Set<BilledKey> billed) {

        static Activity of(AppSession s) {
            return new Activity(s.getAppName(), s.getBundleId(), s.getWindowTitle(), s.getEnrichedContext(), s.getThreadId(),
                null, null, null, null, null, Set.of());
        }

        static Activity of(TitleEvent e) {
            return new Activity(e.bundleId(), e.bundleId(), e.title(), null, e.threadId(), null, null, null, null, null, Set.of());
        }

        /** The website stays until the browser extension reports another page. */
        Activity withTitle(String newTitle, String newContext, String newThread) {
            String page = pageTitle == null ? "" : LEADING_NOISE.matcher(pageTitle).replaceFirst("").strip();
            boolean samePage = !page.isEmpty() && newTitle != null && newTitle.contains(page);
            return new Activity(appName, bundleId, newTitle, newContext, newThread, domain, samePage ? pageTitle : null, url, client, project, billed);
        }

        /** An event without a website says that the browser shows a page that it does not report. */
        Activity withPage(BrowserEvent e) {
            if (e.getDomain().isEmpty()) return new Activity(appName, bundleId, title, context, threadId, null, null, null, client, project, billed);
            return new Activity(appName, bundleId, null, null, null, e.getDomain(), e.getTitle(), e.getUrl(), client, project, billed);
        }

        Activity ownedBy(ClientBlock block) {
            return new Activity(appName, bundleId, title, context, threadId, domain, pageTitle, url,
                block == null ? null : block.client(), block == null ? null : block.project(), billed);
        }

        Activity billedFor(Set<BilledKey> clients) {
            return new Activity(appName, bundleId, title, context, threadId, domain, pageTitle, url, client, project, clients);
        }

        /** As the rules alone would see it. */
        Activity withoutOwner() {
            return client == null && billed.isEmpty() ? this : ownedBy(null).billedFor(Set.of());
        }

        boolean isOpenFor(ClientRule rule) {
            return !isBilled(rule.client(), rule.project());
        }

        boolean isBilled() {
            return client != null && isBilled(client, project);
        }

        boolean isBilled(String owner, String part) {
            return billed.contains(new BilledKey(owner, null)) || billed.contains(new BilledKey(owner, part == null ? "" : part));
        }

        String text() {
            return textWith(context);
        }

        String textWithoutContext() {
            return textWith(null);
        }

        private String textWith(String place) {
            return lines(appName, title, place, domain, pageTitle, url);
        }

        /** The text without addresses, whose letters can stand together by chance. */
        String names() {
            ProjectFolder folder = folder();
            return lines(appName, title, pageTitle, folder == null ? null : folder.repository());
        }

        private static String lines(String... parts) {
            return Stream.of(parts).filter(Objects::nonNull).collect(Collectors.joining("\n"));
        }

        List<String> apps() {
            return Stream.of(appName, bundleId, domain).filter(Objects::nonNull).toList();
        }

        ProjectFolder folder() {
            return ProjectFolder.of(context);
        }

        /** The project of a T3 Code window, whose title is `project / thread`. */
        String threadProject() {
            if (title == null || bundleId == null || !bundleId.toLowerCase(Locale.ROOT).contains("t3code")) return null;
            int end = title.indexOf(" / ");
            return end <= 0 || title.startsWith("No project / ") ? null : title.substring(0, end);
        }

        /** The folded name is the project of the thread, or the end of the path of the folder. */
        boolean isIn(String place) {
            ProjectFolder folder = folder();
            if (folder != null) return folder.isAt(place);
            String own = threadProject();
            return own != null && ClientMatcher.fold(own).equals(place);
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

        Recorded withTimeOf(List<Long> ids) {
            return new Recorded(sessions, pages, titles, blocks, billed, exclusions.stream().filter(exclusion -> !ids.contains(exclusion.id())).toList());
        }

        /** As if this period were billed with these blocks. */
        Recorded with(BilledPeriod period, List<ClientBlock> own) {
            return new Recorded(sessions, pages, titles,
                Stream.concat(blocks.stream(), own.stream()).sorted(Comparator.comparing(ClientBlock::startedAt)).toList(),
                Stream.concat(billed.stream(), Stream.of(period)).toList(), exclusions);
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

    interface DayWork<T> {
        T of(LocalDate date, Recorded recorded, Instant start, Instant end);
    }

    private record Change(Instant at, Function<Activity, Activity> apply) {}

    private final AppSessionRepository sessions;
    private final BrowserEventRepository pages;
    private final TitleEventRepository titles;
    private final ClientBlockRepository blocks;
    private final BillingSwitch billing;
    private final ExclusionRepository exclusions;
    private final CategoryResolver categories;
    private final ClosedDayCache closedDays;

    public ActivityTimeService(AppSessionRepository sessions, BrowserEventRepository pages,
                               TitleEventRepository titles, ClientBlockRepository blocks, BillingSwitch billing,
                               ExclusionRepository exclusions, CategoryResolver categories,
                               ClosedDayCache closedDays) {
        this.sessions = sessions;
        this.pages = pages;
        this.titles = titles;
        this.blocks = blocks;
        this.billing = billing;
        this.exclusions = exclusions;
        this.categories = categories;
        this.closedDays = closedDays;
    }

    public Map<Activity, Long> millis(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        Map<Activity, Long> millis = new HashMap<>();
        millisPerDay(from, to, zone, now, dayStartHour).values()
            .forEach(day -> day.forEach((activity, ms) -> millis.merge(activity, ms, Long::sum)));
        return millis;
    }

    /** The activities of each day in the order they first appear. */
    Map<LocalDate, Map<Activity, Long>> millisPerDay(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        checkRange(from, to);
        return perDay("activities", from.datesUntil(to.plusDays(1)).toList(), zone, now, dayStartHour,
            (date, recorded, start, end) -> millisPerActivity(spans(recorded, start, end, now)));
    }

    /** The recorded time of each day in order. A break has no activity. */
    Map<LocalDate, List<Span>> spansPerDay(List<LocalDate> dates, ZoneId zone, Instant now, int dayStartHour) {
        return perDay("spans", dates, zone, now, dayStartHour, (date, recorded, start, end) -> withBreaks(recorded, start, end, now));
    }

    /** One result per day, kept for closed days under the name of its kind. */
    <T> Map<LocalDate, T> perDay(String kind, List<LocalDate> dates, ZoneId zone, Instant now, int dayStartHour, DayWork<T> work) {
        if (!dates.isEmpty()) checkYears(dates.getFirst(), dates.getLast());
        int shift = Math.clamp(dayStartHour, 0, 23);
        return closedDays.days(kind, dates, zone, shift, now,
            (first, last) -> load(startOf(first, zone, shift), startOf(last.plusDays(1), zone, shift)),
            (date, recorded) -> {
                Instant start = startOf(date, zone, shift);
                Instant end = startOf(date.plusDays(1), zone, shift);
                return work.of(date, recorded.during(start, end), start, end);
            });
    }

    /** The day starts when the clock on the wall shows the hour, also on a day when the clock changes. */
    public static Instant startOf(LocalDate date, ZoneId zone, int dayStartHour) {
        return date.atTime(Math.clamp(dayStartHour, 0, 23), 0).atZone(zone).toInstant();
    }

    /** The day that this moment belongs to. */
    static LocalDate dateOf(Instant at, ZoneId zone, int dayStartHour) {
        LocalDate date = LocalDate.ofInstant(at, zone);
        return at.isBefore(startOf(date, zone, dayStartHour)) ? date.minusDays(1) : date;
    }

    static void checkRange(LocalDate from, LocalDate to) {
        long days = ChronoUnit.DAYS.between(from, to) + 1;
        if (days < 1 || days > MAX_DAYS) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "range must be 1 to " + MAX_DAYS + " days");
        }
        checkYears(from, to);
    }

    static void checkYears(LocalDate from, LocalDate to) {
        if (from.getYear() < 1 || to.getYear() > LAST_YEAR) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "dates must be in the years 1 to " + LAST_YEAR);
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

    static Map<Activity, Long> millisPerActivity(List<Span> spans) {
        Map<Activity, Long> millis = new LinkedHashMap<>();
        spans.forEach(span -> millis.merge(span.activity(), Duration.between(span.from(), span.to()).toMillis(), Long::sum));
        return millis;
    }

    static Map<Activity, Long> millisDuring(Instant from, Instant to, List<Span> spans) {
        TimeRange time = new TimeRange(from, to);
        Map<Activity, Long> millis = new LinkedHashMap<>();
        for (Span span : spans) {
            if (!span.from().isBefore(to)) break;
            if (span.activity() != null && span.to().isAfter(from)) time.shared(new TimeRange(span.from(), span.to()))
                .ifPresent(part -> millis.merge(span.activity(), Duration.between(part.from(), part.to()).toMillis(), Long::sum));
        }
        return millis;
    }

    /** The recorded time in order. A break has no activity. */
    List<Span> withBreaks(Recorded recorded, Instant start, Instant end, Instant now) {
        Map<Activity, Activity> shared = new HashMap<>();
        List<Span> all = new ArrayList<>();
        for (Span span : spans(recorded, start, end, now)) {
            Activity known = shared.putIfAbsent(span.activity(), span.activity());
            all.add(known == null ? span : new Span(known, span.sessionId(), span.from(), span.to()));
        }
        for (AppSession session : recorded.sessions()) {
            if ("idle".equals(session.getKind())) {
                add(all, null, session.getId(), SessionMergeService.effectiveStart(session, start), SessionMergeService.effectiveEnd(session, end, now));
            }
        }
        all.sort(Comparator.comparing(Span::from));
        return List.copyOf(all);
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
        return new Recorded(withoutOverlaps(daySessions, start, sessions),
            pages.findByStartedAtBetween(eventsFrom, end), titles.findInWindow(eventsFrom, end),
            blocks.findOverlapping(start, end), billing.periodsDuring(start, end), exclusions.findOverlapping(start, end));
    }

    public List<Span> spans(Recorded recorded, Instant start, Instant end, Instant now) {
        List<Span> spans = new ArrayList<>();
        AppSession before = null;
        Activity activity = null;
        for (AppSession session : recorded.sessions()) {
            if ("idle".equals(session.getKind())) continue;
            Instant to = SessionMergeService.effectiveEnd(session, end, now);
            activity = goesOn(before, session) ? activity.withTitle(session.getWindowTitle(), session.getEnrichedContext(), session.getThreadId()).ownedBy(null)
                : Activity.of(session);
            before = session;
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

    /** A window ends when the next one or a break begins, whatever is stored, so no minute counts twice. */
    static List<AppSession> withoutOverlaps(List<AppSession> stored, Instant start, AppSessionRepository sessions) {
        List<AppSession> sorted = stored.stream().filter(session -> !isOverBefore(session, start, sessions))
            .sorted(Comparator.comparing(AppSession::getStartedAt)).collect(Collectors.toCollection(ArrayList::new));
        Instant next = Instant.MAX;
        for (int i = sorted.size() - 1; i >= 0; i--) {
            AppSession session = sorted.get(i);
            if (session.getStartedAt().equals(session.getEndedAt())) continue;
            boolean isOver = session.getEndedAt() == null ? next == Instant.MAX : !session.getEndedAt().isAfter(next);
            if (!isOver && !"idle".equals(session.getKind())) sorted.set(i, session.during(session.getStartedAt(), next));
            next = session.getStartedAt();
        }
        return sorted;
    }

    private static boolean isOverBefore(AppSession session, Instant start, AppSessionRepository sessions) {
        return !"idle".equals(session.getKind()) && session.getStartedAt().isBefore(start)
            && sessions.findNextTime(session.getStartedAt()).filter(next -> !next.isAfter(start)).isPresent();
    }

    /** Single actions on another device, at one moment without a length, that no recorded or excluded time covers. */
    List<Span> points(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        return perDay("points", List.of(date), zone, now, dayStartHour, (day, recorded, start, end) -> recorded.sessions().stream()
            .filter(session -> isRemote(session) && session.getStartedAt().equals(session.getEndedAt())
                && !session.getStartedAt().isBefore(start) && session.getStartedAt().isBefore(end))
            .filter(session -> isUncovered(session.getStartedAt(), recorded))
            .map(session -> new Span(ownerAt(session, recorded.blocks()), session.getId(), session.getStartedAt(), session.getStartedAt()))
            .toList()).get(date);
    }

    static boolean isRemote(AppSession session) {
        return REMOTE_ID.equals(session.getBundleId());
    }

    private static boolean isUncovered(Instant at, Recorded recorded) {
        return recorded.exclusions().stream().noneMatch(exclusion -> !exclusion.startedAt().isAfter(at) && exclusion.endedAt().isAfter(at))
            && recorded.sessions().stream().noneMatch(session -> !"idle".equals(session.getKind()) && !session.getStartedAt().equals(session.getEndedAt())
                && !session.getStartedAt().isAfter(at) && (session.getEndedAt() == null || !session.getEndedAt().isBefore(at)));
    }

    private static Activity ownerAt(AppSession session, List<ClientBlock> blocks) {
        Instant at = session.getStartedAt();
        return blocks.stream().filter(block -> !block.startedAt().isAfter(at) && block.endedAt().isAfter(at)).findFirst()
            .map(block -> Activity.of(session).ownedBy(block)).orElse(Activity.of(session));
    }

    /** The tracker reports the same window again every few minutes. */
    private static boolean goesOn(AppSession before, AppSession session) {
        return before != null && session.getStartedAt().equals(before.getEndedAt()) && Objects.equals(session.getBundleId(), before.getBundleId())
            && Objects.equals(session.getAppName(), before.getAppName()) && session.isPrivateWindow() == before.isPrivateWindow();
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
        return spans.stream().flatMap(span -> cutAtPeriods(span, periods)).map(span -> {
            Set<BilledKey> clients = periods.stream().filter(period -> period.covers(span.from(), span.to()))
                .map(period -> new BilledKey(period.client(), period.project())).collect(Collectors.toUnmodifiableSet());
            return new Span(span.activity().billedFor(clients), span.sessionId(), span.from(), span.to());
        }).toList();
    }

    private static Stream<Span> cutAtPeriods(Span span, List<BilledPeriod> periods) {
        List<Instant> edges = periods.stream().flatMap(period -> Stream.of(period.startedAt(), period.endedAt()))
            .filter(edge -> edge.isAfter(span.from()) && edge.isBefore(span.to())).distinct().sorted().toList();
        List<Span> parts = new ArrayList<>();
        Instant at = span.from();
        for (Instant edge : edges) {
            parts.add(new Span(span.activity(), span.sessionId(), at, edge));
            at = edge;
        }
        parts.add(new Span(span.activity(), span.sessionId(), at, span.to()));
        return parts.stream();
    }

    /** The last hours up to what is recorded now. Empty when nothing is recorded now. */
    List<Span> untilNow(Instant now) {
        Optional<AppSession> active = sessions.readActiveSession().filter(session -> !"idle".equals(session.getKind()));
        if (active.isEmpty()) return List.of();
        Instant end = now.plusSeconds(1);
        Instant start = Stream.of(active.get().getStartedAt(), now.minus(LONGEST_ACTIVITY)).min(Comparator.naturalOrder()).get();
        List<Span> spans = spans(load(start, end), start, end, end);
        return spans.isEmpty() || !active.get().getId().equals(spans.getLast().sessionId()) ? List.of() : spans;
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
                changes.add(new Change(e.timestamp(), a -> a.withTitle(e.title(), e.enrichedContext(), e.threadId())));
            }
        }
        for (BrowserEvent e : ownEnds(categories.pagesOf(session, between(recorded.pages(), BrowserEvent::getTimestamp, from.minus(LONGEST_LOOK), to)), to)) {
            changes.add(new Change(latest(e.getTimestamp(), from), a -> a.withPage(e)));
        }
        changes.sort(Comparator.comparing(Change::at));
        return changes;
    }

    /** An end counts only for the page of its profile, and not when the next page or window follows at once. */
    private static List<BrowserEvent> ownEnds(List<BrowserEvent> pages, Instant to) {
        if (pages.stream().noneMatch(BrowserEvent::isEnded)) return pages;
        List<BrowserEvent> known = new ArrayList<>();
        BrowserEvent shown = null;
        for (int i = 0; i < pages.size(); i++) {
            BrowserEvent page = pages.get(i);
            Instant next = pages.stream().skip(i + 1).filter(later -> !later.isEnded()).map(BrowserEvent::getTimestamp).findFirst().orElse(to);
            boolean isOther = shown != null && !Objects.equals(shown.getProfile(), page.getProfile());
            if (page.isEnded() && (isOther || !next.isAfter(page.getTimestamp().plus(LONGEST_LOOK)))) continue;
            known.add(page);
            if (!page.isEnded()) shown = page;
        }
        return known;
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
