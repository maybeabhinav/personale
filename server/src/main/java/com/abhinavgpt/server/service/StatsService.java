package com.abhinavgpt.server.service;

import com.abhinavgpt.server.domain.AppUsage;
import com.abhinavgpt.server.domain.DomainUsage;
import com.abhinavgpt.server.domain.MergedBlock;
import com.abhinavgpt.server.dto.*;
import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.entity.BrowserEvent;
import com.abhinavgpt.server.entity.Exclusion;
import com.abhinavgpt.server.repository.AppSessionRepository;
import com.abhinavgpt.server.repository.BrowserEventRepository;
import org.springframework.stereotype.Service;

import java.time.*;
import java.time.format.DateTimeFormatter;
import java.util.*;

/**
 * Thin orchestration layer: fetches raw data, hands it to the focused
 * services (merge, domain-time, category resolver) and shapes the result
 * into DTOs for the controller. No algorithm lives here.
 */
@Service
public class StatsService {

    private final AppSessionRepository sessionRepo;
    private final BrowserEventRepository browserEventRepo;
    private final CategoryResolver categoryResolver;
    private final SessionMergeService mergeService;
    private final DomainTimeService domainTimeService;
    private final ClosedDayCache closedDays;
    private final ActivityTimeService activities;

    public StatsService(AppSessionRepository sessionRepo,
                        BrowserEventRepository browserEventRepo,
                        CategoryResolver categoryResolver,
                        SessionMergeService mergeService,
                        DomainTimeService domainTimeService,
                        ClosedDayCache closedDays,
                        ActivityTimeService activities) {
        this.sessionRepo = sessionRepo;
        this.browserEventRepo = browserEventRepo;
        this.categoryResolver = categoryResolver;
        this.mergeService = mergeService;
        this.domainTimeService = domainTimeService;
        this.closedDays = closedDays;
        this.activities = activities;
    }

    // ── Day context ──

    private record DayContext(LocalDate date, Instant startOfDay, Instant endOfDay,
                              List<Exclusion> exclusions, List<AppSession> sessions, List<BrowserEvent> pages) {}

    private record DaySignals(List<CategoryBreakdownEntry> categories, List<ContextSwitchHour> switches,
                              List<InterruptorEntry> interruptors) {}

    private DayContext loadDay(LocalDate date, ZoneId zone, int dayStartHour) {
        int shift = Math.max(0, Math.min(23, dayStartHour));
        Instant startOfDay = date.atStartOfDay(zone).plusHours(shift).toInstant();
        Instant endOfDay = date.plusDays(1).atStartOfDay(zone).plusHours(shift).toInstant();
        List<Exclusion> exclusions = activities.exclusions(startOfDay, endOfDay);
        List<AppSession> recorded = sessionRepo.findSessionsOverlapping(startOfDay, endOfDay);
        return new DayContext(date, startOfDay, endOfDay, exclusions, ActivityTimeService.counted(ActivityTimeService.withoutOverlaps(recorded, startOfDay, sessionRepo), exclusions),
            activities.countedPages(browserEventRepo.findByTimestampBetween(startOfDay, endOfDay), recorded, exclusions));
    }

    private DayContext dayOf(LocalDate date, ActivityTimeService.Recorded recorded, Instant start, Instant end) {
        return new DayContext(date, start, end, recorded.exclusions(), recorded.countedSessions(),
            activities.countedPages(recorded, start, end));
    }

    private List<MergedBlock> mergedBlocks(DayContext ctx, Instant now) {
        return mergeService.buildMergedBlocks(
            ctx.sessions(), ctx.startOfDay(), ctx.endOfDay(), now, ctx.pages());
    }

    // ── Daily per-app totals ──

    public DailyStatsResponse getTimePerApp(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        DayContext ctx = loadDay(date, zone, dayStartHour);

        Map<String, long[]> timeByBundle = new LinkedHashMap<>();
        Map<String, String> nameByBundle = new LinkedHashMap<>();

        for (AppSession session : ctx.sessions()) {
            if (isIdle(session)) continue;
            String key = session.getBundleId() != null ? session.getBundleId() : session.getAppName();
            Instant effStart = SessionMergeService.effectiveStart(session, ctx.startOfDay());
            Instant effEnd = SessionMergeService.effectiveEnd(session, ctx.endOfDay(), now);
            long seconds = Math.max(0, Duration.between(effStart, effEnd).getSeconds());

            timeByBundle.computeIfAbsent(key, k -> new long[1])[0] += seconds;
            nameByBundle.putIfAbsent(key, session.getAppName());
        }

        // Suppress browser apps that already emit per-domain events via the
        // extension — avoids double counting (Firefox stays because no
        // extension exists for it yet; domain rows replace the browser entry).
        java.util.Set<String> trackedBrowserNames = ctx.pages().stream()
            .map(BrowserEvent::getBrowser)
            .filter(java.util.Objects::nonNull)
            .map(String::toLowerCase)
            .collect(java.util.stream.Collectors.toSet());

        List<AppTimeEntry> apps = timeByBundle.entrySet().stream()
            .filter(e -> {
                if (!categoryResolver.isBrowserBundle(e.getKey())) return true;
                String appName = nameByBundle.get(e.getKey());
                return appName == null || !trackedBrowserNames.contains(appName.toLowerCase());
            })
            .map(e -> {
                String bundleId = e.getKey().equals(nameByBundle.get(e.getKey())) ? null : e.getKey();
                return new AppTimeEntry(nameByBundle.get(e.getKey()), bundleId, e.getValue()[0]);
            })
            .sorted(Comparator.comparingLong(AppTimeEntry::totalSeconds).reversed())
            .toList();

        long total = apps.stream().mapToLong(AppTimeEntry::totalSeconds).sum();
        long idleCount = ctx.sessions().stream()
            .filter(s -> s.getEndedAt() != null && !s.getEndedAt().isAfter(s.getStartedAt()))
            .count();

        return new DailyStatsResponse(ctx.date().toString(), apps, total, idleCount);
    }

    public DailyStatsResponse getTimePerAppToday(ZoneId zone, Instant now, int dayStartHour) {
        return getTimePerApp(effectiveDate(now, zone, dayStartHour), zone, now, dayStartHour);
    }

    /** The logical date whose [dayStartHour, dayStartHour+24h) window contains `now`. */
    private static LocalDate effectiveDate(Instant now, ZoneId zone, int dayStartHour) {
        LocalDateTime ldt = LocalDateTime.ofInstant(now, zone);
        int shift = Math.max(0, Math.min(23, dayStartHour));
        return ldt.getHour() < shift ? ldt.toLocalDate().minusDays(1) : ldt.toLocalDate();
    }

    // ── Timeline ──

    public List<TimelineEntry> getTimeline(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        DayContext ctx = loadDay(date, zone, dayStartHour);
        DateTimeFormatter timeFmt = DateTimeFormatter.ofPattern("HH:mm").withZone(zone);

        return mergedBlocks(ctx, now).stream()
            .map(block -> new TimelineEntry(
                timeFmt.format(block.start()),
                timeFmt.format(block.end()),
                block.label(),
                null,
                block.category()))
            .toList();
    }

    // ── Activity log ──

    public List<ActivityLogEntry> getActivityLog(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        DayContext ctx = loadDay(date, zone, dayStartHour);
        DateTimeFormatter timeFmt = DateTimeFormatter.ofPattern("HH:mm:ss").withZone(zone);

        return ctx.sessions().stream()
            .filter(s -> {
                Instant effEnd = SessionMergeService.effectiveEnd(s, ctx.endOfDay(), now);
                return Duration.between(
                    SessionMergeService.effectiveStart(s, ctx.startOfDay()), effEnd).getSeconds() > 0;
            })
            .sorted(Comparator.comparing(AppSession::getStartedAt))
            .map(s -> toActivityEntry(s, ctx, now, timeFmt, ctx.pages()))
            .toList();
    }

    private ActivityLogEntry toActivityEntry(AppSession s, DayContext ctx, Instant now,
                                             DateTimeFormatter timeFmt,
                                             List<BrowserEvent> browserEvents) {
        Instant effStart = SessionMergeService.effectiveStart(s, ctx.startOfDay());
        Instant effEnd = SessionMergeService.effectiveEnd(s, ctx.endOfDay(), now);
        long secs = Duration.between(effStart, effEnd).getSeconds();
        String detail = s.getWindowTitle() != null
            ? s.getWindowTitle()
            : categoryResolver.categoryForBundle(s.getBundleId());

        if (categoryResolver.isBrowserBundle(s.getBundleId()) && !browserEvents.isEmpty()) {
            List<BrowserEvent> during = DomainTimeService.eventsInWindow(effStart, effEnd, browserEvents);
            if (!during.isEmpty() && !during.getLast().getDomain().isEmpty()) {
                BrowserEvent latest = during.getLast();
                detail = latest.getDomain()
                    + (latest.getTitle() != null ? " — " + latest.getTitle() : "");
            }
        }

        return new ActivityLogEntry(
            timeFmt.format(effStart), s.getAppName(), s.getBundleId(), detail, secs);
    }

    // ── Workblocks ──

    public List<WorkblockEntry> getWorkblocks(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        DayContext ctx = loadDay(date, zone, dayStartHour);
        DateTimeFormatter timeFmt = DateTimeFormatter.ofPattern("H:mm").withZone(zone);

        return mergedBlocks(ctx, now).stream()
            .map(block -> new WorkblockEntry(
                timeFmt.format(block.start()),
                block.category(),
                formatDuration(block.seconds()),
                block.seconds()))
            .toList();
    }

    // ── Focus sessions (merged blocks with per-app + top-domain detail) ──

    public List<FocusSessionEntry> getFocusSessions(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        return getFocusSessions(List.of(date), zone, now, dayStartHour).get(date);
    }

    Map<LocalDate, List<FocusSessionEntry>> getFocusSessions(List<LocalDate> dates, ZoneId zone, Instant now, int dayStartHour) {
        DateTimeFormatter timeFmt = DateTimeFormatter.ofPattern("HH:mm").withZone(zone);
        return activities.perDay("focus", dates, zone, now, dayStartHour, (date, recorded, start, end) -> {
            DayContext ctx = dayOf(date, recorded, start, end);
            List<ActivityTimeService.Span> spans = activities.spans(recorded, start, end, now);
            return mergedBlocks(ctx, now).stream()
                .map(block -> toFocusSession(block, timeFmt, ctx.pages(), ctx.exclusions(), mainActivity(block, spans)))
                .toList();
        });
    }

    private FocusSessionEntry.MainActivity mainActivity(MergedBlock block, List<ActivityTimeService.Span> spans) {
        Map<FocusSessionEntry.MainActivity, Long> millis = new HashMap<>();
        for (ActivityTimeService.Span span : spans) {
            Instant from = span.from().isBefore(block.start()) ? block.start() : span.from();
            Instant to = span.to().isAfter(block.end()) ? block.end() : span.to();
            ActivityTimeService.Activity activity = span.activity();
            if (!from.isBefore(to) || !block.category().equals(activities.categoryOf(activity))) continue;
            millis.merge(new FocusSessionEntry.MainActivity(activity.appName(), activity.bundleId(), activity.domain(),
                activity.detail()), Duration.between(from, to).toMillis(), Long::sum);
        }
        return millis.entrySet().stream().max(Map.Entry.comparingByValue()).map(Map.Entry::getKey).orElse(null);
    }

    private FocusSessionEntry toFocusSession(MergedBlock block,
                                             DateTimeFormatter timeFmt,
                                             List<BrowserEvent> dayBrowserEvents,
                                             List<Exclusion> exclusions,
                                             FocusSessionEntry.MainActivity main) {
        // Aggregate constituents by bundle id (or app name if no bundle)
        Map<String, long[]> appTime = new LinkedHashMap<>();
        Map<String, String> appBundle = new LinkedHashMap<>();
        Map<String, String> appCategory = new LinkedHashMap<>();
        Map<String, String> appDisplayName = new LinkedHashMap<>();

        for (AppUsage u : block.constituents()) {
            String key = u.bundleId() != null ? u.bundleId() : u.appName();
            appTime.computeIfAbsent(key, k -> new long[1])[0] += u.seconds();
            appBundle.putIfAbsent(key, u.bundleId());
            appCategory.putIfAbsent(key, u.category());
            appDisplayName.putIfAbsent(key, u.appName());
        }

        List<SessionAppBreakdown> apps = appTime.entrySet().stream()
            .sorted((a, b) -> Long.compare(b.getValue()[0], a.getValue()[0]))
            .map(e -> {
                long secs = e.getValue()[0];
                int pct = block.seconds() > 0 ? (int) Math.round(secs * 100.0 / block.seconds()) : 0;
                return new SessionAppBreakdown(
                    appDisplayName.get(e.getKey()),
                    appBundle.get(e.getKey()),
                    appCategory.get(e.getKey()),
                    secs, pct, List.of());
            })
            .toList();

        // Per-category within block
        Map<String, Long> catTime = new LinkedHashMap<>();
        for (AppUsage u : block.constituents()) {
            catTime.merge(u.category(), u.seconds(), Long::sum);
        }
        List<CategoryBreakdownEntry> categories = catTime.entrySet().stream()
            .sorted(Map.Entry.<String, Long>comparingByValue().reversed())
            .map(e -> new CategoryBreakdownEntry(
                e.getKey(), e.getValue(),
                block.seconds() > 0 ? (int) Math.round(e.getValue() * 100.0 / block.seconds()) : 0))
            .toList();

        // Top domains once per session (only if a browser was involved)
        List<SessionAppBreakdown.DomainTime> topDomains = List.of();
        boolean hasBrowser = apps.stream().anyMatch(a -> categoryResolver.isBrowserBundle(a.bundleId()));
        if (hasBrowser && !dayBrowserEvents.isEmpty()) {
            topDomains = domainTimeService
                .topDomainsInWindows(ActivityTimeService.countedParts(block.start(), block.end(), exclusions), dayBrowserEvents, 8)
                .stream()
                .map(d -> new SessionAppBreakdown.DomainTime(d.domain(), categoryResolver.categoryForDomain(d.domain()), d.seconds()))
                .toList();
        }

        return new FocusSessionEntry(
            block.category(),
            timeFmt.format(block.start()),
            timeFmt.format(block.end()),
            block.seconds(),
            formatDuration(block.seconds()),
            apps,
            categories,
            topDomains,
            block.start(),
            block.end(),
            main);
    }

    // ── Category breakdown ──

    public List<CategoryBreakdownEntry> getCategoryBreakdown(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        return signals(date, zone, now, dayStartHour).categories();
    }

    private DaySignals signals(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        return signals(date, date, zone, now, dayStartHour).get(date);
    }

    /** Computes the categories, switches and interruptors of several days from a few large reads. */
    public void prepareSignals(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        signals(from, to, zone, now, dayStartHour);
    }

    private Map<LocalDate, DaySignals> signals(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        List<LocalDate> dates = from.isAfter(to) ? List.of() : from.datesUntil(to.plusDays(1)).toList();
        return activities.perDay("signals", dates, zone, now, dayStartHour,
            (date, recorded, start, end) -> signals(dayOf(date, recorded, start, end), zone, now, dayStartHour));
    }

    private DaySignals signals(DayContext ctx, ZoneId zone, Instant now, int dayStartHour) {
        return new DaySignals(categories(ctx, now), switches(ctx, zone, dayStartHour), interruptors(ctx, now));
    }

    private List<CategoryBreakdownEntry> categories(DayContext ctx, Instant now) {
        List<BrowserEvent> browserEvents = ctx.pages();

        Map<String, Long> timeByCategory = new LinkedHashMap<>();

        for (AppSession session : ctx.sessions()) {
            if (isIdle(session)) continue;
            Instant effStart = SessionMergeService.effectiveStart(session, ctx.startOfDay());
            Instant effEnd = SessionMergeService.effectiveEnd(session, ctx.endOfDay(), now);
            long seconds = Math.max(0, Duration.between(effStart, effEnd).getSeconds());
            if (seconds == 0) continue;

            if (categoryResolver.isBrowserBundle(session.getBundleId()) && !browserEvents.isEmpty()) {
                Map<String, Long> byCategory = domainTimeService.secondsPerDomainCategory(
                    effStart, effEnd, browserEvents);
                if (!byCategory.isEmpty()) {
                    long accounted = 0;
                    for (var entry : byCategory.entrySet()) {
                        timeByCategory.merge(entry.getKey(), entry.getValue(), Long::sum);
                        accounted += entry.getValue();
                    }
                    long remainder = seconds - accounted;
                    if (remainder > 0) {
                        timeByCategory.merge(categoryResolver.categoryForBundle(session.getBundleId()), remainder, Long::sum);
                    }
                } else {
                    timeByCategory.merge(categoryResolver.categoryForBundle(session.getBundleId()), seconds, Long::sum);
                }
            } else {
                String category = categoryResolver.categoryForBundle(session.getBundleId());
                timeByCategory.merge(category, seconds, Long::sum);
            }
        }

        long total = timeByCategory.values().stream().mapToLong(Long::longValue).sum();
        return timeByCategory.entrySet().stream()
            .sorted(Map.Entry.<String, Long>comparingByValue().reversed())
            .map(e -> new CategoryBreakdownEntry(
                e.getKey(), e.getValue(),
                total > 0 ? (int) Math.round(e.getValue() * 100.0 / total) : 0))
            .toList();
    }

    /// Per-hour app-switch counts for the day. A "switch" = adjacent sessions
    /// with different bundle ids. Useful focus-quality signal: high switches/hour
    /// = fragmented attention. No external lib.
    public List<ContextSwitchHour> getContextSwitchesPerHour(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        return signals(date, zone, now, dayStartHour).switches();
    }

    private static List<ContextSwitchHour> switches(DayContext ctx, ZoneId zone, int dayStartHour) {
        int shift = Math.max(0, Math.min(23, dayStartHour));

        // Sort sessions by start; collect adjacent-pair switch points.
        List<AppSession> sorted = ctx.sessions().stream()
            .sorted(Comparator.comparing(AppSession::getStartedAt))
            .toList();

        int[] perHour = new int[24];
        String prevKey = null;
        for (AppSession s : sorted) {
            if (s.getBundleId() == null) continue;
            String key = s.getBundleId();
            if (prevKey != null && !prevKey.equals(key)) {
                Instant effStart = SessionMergeService.effectiveStart(s, ctx.startOfDay());
                int hourOfDay = effStart.atZone(zone).getHour();
                int slot = (hourOfDay - shift + 24) % 24;
                perHour[slot]++;
            }
            prevKey = key;
        }

        List<ContextSwitchHour> rows = new ArrayList<>();
        for (int i = 0; i < 24; i++) {
            int hourLabel = (shift + i) % 24;
            rows.add(new ContextSwitchHour(hourLabel, perHour[i]));
        }
        return rows;
    }

    // ── Interruptors: small raw sessions that fragment longer ones ──

    /** Small (< 2 min) app sessions that likely interrupted longer focus work. A repeated report of the same window is no interruption. */
    public List<InterruptorEntry> getInterruptors(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        return signals(date, zone, now, dayStartHour).interruptors();
    }

    private List<InterruptorEntry> interruptors(DayContext ctx, Instant now) {
        final long SHORT_THRESHOLD = 120; // 2 min

        Map<String, long[]> byApp = new LinkedHashMap<>();       // [count, totalSeconds]
        Map<String, String> nameByKey = new LinkedHashMap<>();
        Map<String, String> bundleByKey = new LinkedHashMap<>();
        Map<String, String> catByKey = new LinkedHashMap<>();

        AppSession last = null;
        for (AppSession s : ctx.sessions()) {
            boolean isRepeated = last != null && s.getMaxSeconds() != null && s.getStartedAt().equals(last.getEndedAt()) && Objects.equals(s.getBundleId(), last.getBundleId());
            last = s;
            if (isIdle(s) || isRepeated) continue;
            Instant effStart = SessionMergeService.effectiveStart(s, ctx.startOfDay());
            Instant effEnd = SessionMergeService.effectiveEnd(s, ctx.endOfDay(), now);
            long secs = Math.max(0, Duration.between(effStart, effEnd).getSeconds());
            if (secs == 0 || secs >= SHORT_THRESHOLD) continue;

            String key = s.getBundleId() != null ? s.getBundleId() : s.getAppName();
            long[] agg = byApp.computeIfAbsent(key, k -> new long[2]);
            agg[0] += 1;
            agg[1] += secs;
            nameByKey.putIfAbsent(key, s.getAppName());
            bundleByKey.putIfAbsent(key, s.getBundleId());
            catByKey.putIfAbsent(key, categoryResolver.categoryForBundle(s.getBundleId()));
        }

        return byApp.entrySet().stream()
            .sorted((a, b) -> Long.compare(b.getValue()[0], a.getValue()[0]))
            .limit(10)
            .map(e -> new InterruptorEntry(
                nameByKey.get(e.getKey()),
                bundleByKey.get(e.getKey()),
                catByKey.get(e.getKey()),
                (int) e.getValue()[0],
                (int) e.getValue()[1]))
            .toList();
    }

    /** Range rollup: interruptor count + seconds aggregated across days. */
    public List<InterruptorEntry> getInterruptorsRange(LocalDate from, LocalDate to,
                                                       ZoneId zone, Instant now, int dayStartHour) {
        ActivityTimeService.checkRange(from, to);
        Map<String, long[]> byApp = new LinkedHashMap<>();
        Map<String, String> nameByKey = new LinkedHashMap<>();
        Map<String, String> bundleByKey = new LinkedHashMap<>();
        Map<String, String> catByKey = new LinkedHashMap<>();

        for (DaySignals day : signals(from, to, zone, now, dayStartHour).values()) {
            for (InterruptorEntry e : day.interruptors()) {
                String key = e.bundleId() != null ? e.bundleId() : e.appName();
                long[] agg = byApp.computeIfAbsent(key, k -> new long[2]);
                agg[0] += e.count();
                agg[1] += e.totalSeconds();
                nameByKey.putIfAbsent(key, e.appName());
                bundleByKey.putIfAbsent(key, e.bundleId());
                catByKey.putIfAbsent(key, e.category());
            }
        }

        return byApp.entrySet().stream()
            .sorted((a, b) -> Long.compare(b.getValue()[0], a.getValue()[0]))
            .limit(10)
            .map(e -> new InterruptorEntry(
                nameByKey.get(e.getKey()),
                bundleByKey.get(e.getKey()),
                catByKey.get(e.getKey()),
                (int) e.getValue()[0],
                (int) e.getValue()[1]))
            .toList();
    }

    // ── Domain stats: per-category with app + domain sources ──

    public DomainStatsResponse getDomainStats(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        DayContext ctx = loadDay(date, zone, dayStartHour);
        List<BrowserEvent> browserEvents = ctx.pages();

        Map<String, Map<String, long[]>> catSources = new LinkedHashMap<>();
        Map<String, Map<String, String>> catSourceTypes = new LinkedHashMap<>();

        for (AppSession session : ctx.sessions()) {
            if (isIdle(session)) continue;
            Instant effStart = SessionMergeService.effectiveStart(session, ctx.startOfDay());
            Instant effEnd = SessionMergeService.effectiveEnd(session, ctx.endOfDay(), now);
            long seconds = Math.max(0, Duration.between(effStart, effEnd).getSeconds());
            if (seconds == 0) continue;

            if (categoryResolver.isBrowserBundle(session.getBundleId()) && !browserEvents.isEmpty()) {
                Map<String, Long> perDomain = domainTimeService.secondsPerDomain(
                    effStart, effEnd, browserEvents);
                long accounted = 0;
                for (var entry : perDomain.entrySet()) {
                    String cat = categoryResolver.categoryForDomain(entry.getKey());
                    catSources.computeIfAbsent(cat, k -> new LinkedHashMap<>())
                        .computeIfAbsent(entry.getKey(), k -> new long[1])[0] += entry.getValue();
                    catSourceTypes.computeIfAbsent(cat, k -> new LinkedHashMap<>())
                        .putIfAbsent(entry.getKey(), "domain");
                    accounted += entry.getValue();
                }
                long remainder = seconds - accounted;
                if (remainder > 0) {
                    String cat = categoryResolver.categoryForBundle(session.getBundleId());
                    catSources.computeIfAbsent(cat, k -> new LinkedHashMap<>())
                        .computeIfAbsent("(other browsing)", k -> new long[1])[0] += remainder;
                    catSourceTypes.computeIfAbsent(cat, k -> new LinkedHashMap<>())
                        .putIfAbsent("(other browsing)", "domain");
                }
            } else {
                String cat = categoryResolver.categoryForBundle(session.getBundleId());
                String appName = session.getAppName();
                catSources.computeIfAbsent(cat, k -> new LinkedHashMap<>())
                    .computeIfAbsent(appName, k -> new long[1])[0] += seconds;
                catSourceTypes.computeIfAbsent(cat, k -> new LinkedHashMap<>())
                    .putIfAbsent(appName, "app");
            }
        }

        List<DomainStatsResponse.CategoryDetail> details = catSources.entrySet().stream()
            .sorted((a, b) -> {
                long aTotal = a.getValue().values().stream().mapToLong(v -> v[0]).sum();
                long bTotal = b.getValue().values().stream().mapToLong(v -> v[0]).sum();
                return Long.compare(bTotal, aTotal);
            })
            .map(catEntry -> {
                String cat = catEntry.getKey();
                long catTotal = catEntry.getValue().values().stream().mapToLong(v -> v[0]).sum();
                List<DomainStatsResponse.Source> sources = catEntry.getValue().entrySet().stream()
                    .sorted((a, b) -> Long.compare(b.getValue()[0], a.getValue()[0]))
                    .map(e -> new DomainStatsResponse.Source(
                        e.getKey(),
                        catSourceTypes.getOrDefault(cat, Map.of()).getOrDefault(e.getKey(), "app"),
                        e.getValue()[0]))
                    .toList();
                return new DomainStatsResponse.CategoryDetail(cat, catTotal, sources);
            })
            .toList();

        return new DomainStatsResponse(details);
    }

    // ── Range queries ──

    public RangeResponse getRange(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        Map<LocalDate, RangeDayBreakdown> days = closedDays.days("range", from.datesUntil(to.plusDays(1)).toList(), zone, dayStartHour, now,
            (first, last) -> activities.millisPerDay(first, last, zone, now, dayStartHour),
            (date, recorded) -> rangeDay(date, recorded.get(date)));
        return new RangeResponse(from.toString(), to.toString(), List.copyOf(days.values()));
    }

    private RangeDayBreakdown rangeDay(LocalDate date, Map<ActivityTimeService.Activity, Long> recorded) {
        Map<String, Long> timeByCategory = new LinkedHashMap<>();
        recorded.forEach((activity, ms) ->
            timeByCategory.merge(activities.categoryOf(activity), ms, Long::sum));

        long dayTotal = timeByCategory.values().stream().mapToLong(Long::longValue).sum() / 1000;
        List<RangeDayBreakdown.CategorySeconds> cats = timeByCategory.entrySet().stream()
            .sorted(Map.Entry.<String, Long>comparingByValue().reversed())
            .map(e -> new RangeDayBreakdown.CategorySeconds(e.getKey(), e.getValue() / 1000))
            .toList();

        return new RangeDayBreakdown(date.toString(), dayTotal, cats);
    }

    public RangeSummaryResponse getRangeSummary(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        RangeResponse range = getRange(from, to, zone, now, dayStartHour);

        long totalTracked = 0;
        int daysWithData = 0;
        Map<String, Long> totalByCategory = new LinkedHashMap<>();

        for (RangeDayBreakdown day : range.days()) {
            if (day.totalTrackedSeconds() > 0) {
                daysWithData++;
                totalTracked += day.totalTrackedSeconds();
                for (RangeDayBreakdown.CategorySeconds cs : day.categories()) {
                    totalByCategory.merge(cs.category(), cs.seconds(), Long::sum);
                }
            }
        }

        final long total = totalTracked;
        long avgPerDay = daysWithData > 0 ? total / daysWithData : 0;
        int daysInRange = (int) (to.toEpochDay() - from.toEpochDay()) + 1;
        double weeksInRange = Math.max(1.0, daysInRange / 7.0);
        long avgPerWeek = Math.round(total / weeksInRange);

        List<CategoryBreakdownEntry> breakdown = totalByCategory.entrySet().stream()
            .sorted(Map.Entry.<String, Long>comparingByValue().reversed())
            .map(e -> new CategoryBreakdownEntry(
                e.getKey(), e.getValue(),
                total > 0 ? (int) Math.round(e.getValue() * 100.0 / total) : 0))
            .toList();

        return new RangeSummaryResponse(
            from.toString(), to.toString(),
            total, daysWithData, avgPerDay, avgPerWeek, breakdown);
    }

    // ── Formatting ──

    private String formatDuration(long totalSeconds) {
        long hours = totalSeconds / 3600;
        long minutes = (totalSeconds % 3600) / 60;
        return hours > 0 ? hours + " hr " + minutes + " min" : minutes + " min";
    }

    private static boolean isIdle(AppSession session) {
        return "idle".equals(session.getKind());
    }
}
