package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.CategoryBreakdownEntry;
import com.abhinavgpt.server.dto.InsightsOverviewResponse;
import com.abhinavgpt.server.dto.InsightsOverviewResponse.*;
import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.entity.BrowserEvent;
import com.abhinavgpt.server.entity.CategoryThreshold;
import com.abhinavgpt.server.repository.CategoryThresholdRepository;
import org.springframework.stereotype.Service;

import java.time.*;
import java.time.temporal.ChronoUnit;
import java.time.format.DateTimeFormatter;
import java.util.*;

import static com.abhinavgpt.server.service.ActivityTimeService.startOf;

/**
 * Self-knowledge layer. Aggregates raw sessions over a date range into the
 * cards shown on the Insights page. Single fetch from the repos, all the
 * cuts computed in-memory — keeps a 30d range under one DB roundtrip per
 * call and lets us reuse `SessionMergeService` for the focus-block math.
 *
 * Productive vs distraction is decided by `CategoryThreshold.focus`. Categories
 * come from `ActivityTimeService`, so a website counts for its own category.
 */
@Service
public class InsightsService {

    /** Default productive-day threshold for streaks (4 hours). */
    private static final int DEFAULT_STREAK_THRESHOLD_SECONDS = 4 * 3600;

    /// Cap for "longest focus block" — anything beyond 6h is almost certainly an
    /// orphaned session (process died without emitting an end event) rather than
    /// a legit deep-work window. Filter these out so the card shows real signal.
    private static final long LONGEST_FOCUS_MAX_SECONDS = 6 * 3600;

    private final ActivityTimeService activities;
    private final CategoryThresholdRepository thresholdRepo;
    private final SessionMergeService mergeService;
    private final ClosedDayCache closedDays;

    public InsightsService(ActivityTimeService activities,
                           CategoryThresholdRepository thresholdRepo,
                           SessionMergeService mergeService,
                           ClosedDayCache closedDays) {
        this.activities = activities;
        this.thresholdRepo = thresholdRepo;
        this.mergeService = mergeService;
        this.closedDays = closedDays;
    }

    public InsightsOverviewResponse getOverview(LocalDate from, LocalDate to,
                                                ZoneId zone, Instant now, int dayStartHour) {
        int shift = Math.max(0, Math.min(23, dayStartHour));
        Set<String> productive = productiveCategoryNames();
        closedDays.fill("insights", from.minusDays(ChronoUnit.DAYS.between(from, to) + 1), to, zone, shift, now,
            (first, last) -> activities.load(startOf(first, zone, shift), startOf(last.plusDays(1), zone, shift)),
            (date, recorded) -> summarize(date, zone, now, shift, recorded.during(startOf(date, zone, shift), startOf(date.plusDays(1), zone, shift))));
        List<Day> days = from.datesUntil(to.plusDays(1)).map(date -> day(date, zone, now, shift)).toList();

        long[][] productiveGrid = new long[7][24];
        long[][] totalGrid = new long[7][24];
        for (Day day : days) {
            for (HourSlice slice : day.slices()) {
                totalGrid[slice.weekday()][slice.hour()] += slice.seconds();
                if (productive.contains(slice.category())) {
                    productiveGrid[slice.weekday()][slice.hour()] += slice.seconds();
                }
            }
        }
        List<HeatmapCell> heatmap = new ArrayList<>(7 * 24);
        for (int d = 0; d < 7; d++) {
            for (int h = 0; h < 24; h++) {
                heatmap.add(new HeatmapCell(d + 1, h, productiveGrid[d][h], totalGrid[d][h]));
            }
        }

        List<DailyTrendPoint> trend = days.stream().map(day -> new DailyTrendPoint(
            day.date().toString(), day.seconds(productive), day.total(), day.switches(), day.sessionCount(),
            day.sessionCount() > 0 ? (int) (day.total() / day.sessionCount()) : 0)).toList();

        List<LongestFocusEntry> longest = days.stream()
            .flatMap(day -> day.blocks().stream())
            .filter(block -> productive.contains(block.category()))
            .filter(block -> block.durationSeconds() <= LONGEST_FOCUS_MAX_SECONDS)
            .sorted(Comparator.comparingLong(LongestFocusEntry::durationSeconds).reversed())
            .limit(5)
            .toList();

        long length = days.size();
        List<Day> before = from.minusDays(length).datesUntil(from).map(date -> day(date, zone, now, shift)).toList();

        return new InsightsOverviewResponse(
            from.toString(), to.toString(),
            (int) trend.stream().filter(point -> point.totalSeconds() > 0).count(),
            trend.stream().mapToLong(DailyTrendPoint::totalSeconds).sum(),
            trend.stream().mapToLong(DailyTrendPoint::productiveSeconds).sum(),
            trend.stream().mapToLong(DailyTrendPoint::contextSwitches).sum(),
            heatmap, dayOfWeek(from, trend), trend,
            topDistractions(days, productive),
            longest, categoryBreakdown(days), categoryBreakdown(before), streaks(trend));
    }

    private record HourSlot(int weekday, int hour, String category) {}

    private record HourSlice(int weekday, int hour, String category, long seconds) {}

    private record AppTotal(String appName, String bundleId, String domain, String category, long millis, int sessionCount) {
        AppTotal plus(AppTotal other) {
            return new AppTotal(appName, bundleId, domain, category, millis + other.millis, sessionCount + other.sessionCount);
        }
    }

    private record Day(LocalDate date, long total, int switches, int sessionCount, Map<String, Long> categories,
                       List<HourSlice> slices, Map<String, AppTotal> apps, List<LongestFocusEntry> blocks) {
        long seconds(Set<String> wanted) {
            return categories.entrySet().stream().filter(e -> wanted.contains(e.getKey()))
                .mapToLong(Map.Entry::getValue).sum();
        }
    }

    private Day day(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        return closedDays.get("insights", date, zone, dayStartHour, now, () -> loadDay(date, zone, now, dayStartHour));
    }

    private Day loadDay(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        return summarize(date, zone, now, dayStartHour,
            activities.load(startOf(date, zone, dayStartHour), startOf(date.plusDays(1), zone, dayStartHour)));
    }

    private Day summarize(LocalDate date, ZoneId zone, Instant now, int dayStartHour, ActivityTimeService.Recorded recorded) {
        Instant start = startOf(date, zone, dayStartHour);
        Instant end = startOf(date.plusDays(1), zone, dayStartHour);
        List<AppSession> sessions = recorded.countedSessions();
        List<BrowserEvent> pages = recorded.pages().stream().filter(page -> !page.getTimestamp().isBefore(start)).toList();

        int switches = 0;
        int sessionCount = 0;
        String previous = null;
        for (AppSession session : sessions) {
            if ("idle".equals(session.getKind())) continue;
            if (!SessionMergeService.effectiveStart(session, start).isBefore(SessionMergeService.effectiveEnd(session, end, now))) continue;
            sessionCount++;
            if (session.getBundleId() == null) continue;
            if (previous != null && !previous.equals(session.getBundleId())) switches++;
            previous = session.getBundleId();
        }

        long total = 0;
        Map<String, Long> categories = new LinkedHashMap<>();
        Map<HourSlot, Long> slots = new LinkedHashMap<>();
        Map<String, AppTotal> apps = new LinkedHashMap<>();
        for (ActivityTimeService.Span span : activities.spans(recorded, start, end, now)) {
            ActivityTimeService.Activity activity = span.activity();
            String category = activities.categoryOf(activity);
            String name = activity.domain() != null ? activity.domain() : activity.appName();
            long millis = Duration.between(span.from(), span.to()).toMillis();
            total += millis;
            categories.merge(category, millis, Long::sum);
            apps.merge(activity.domain() != null || activity.bundleId() == null ? name : activity.bundleId(),
                new AppTotal(name, activity.bundleId(), activity.domain(), category, millis, 1), AppTotal::plus);
            addHours(slots, span.from(), span.to(), zone, category);
        }
        categories.replaceAll((category, millis) -> millis / 1000);
        List<HourSlice> slices = slots.entrySet().stream()
            .map(e -> new HourSlice(e.getKey().weekday(), e.getKey().hour(), e.getKey().category(), e.getValue() / 1000))
            .toList();

        DateTimeFormatter time = DateTimeFormatter.ofPattern("HH:mm").withZone(zone);
        List<LongestFocusEntry> blocks = mergeService.buildMergedBlocks(sessions, start, end, now, pages).stream()
            .map(block -> new LongestFocusEntry(date.toString(), time.format(block.start()), time.format(block.end()),
                block.seconds(), block.category(), block.label()))
            .toList();
        return new Day(date, total / 1000, switches, sessionCount, categories, slices, apps, blocks);
    }

    private static void addHours(Map<HourSlot, Long> slots, Instant from, Instant to, ZoneId zone, String category) {
        for (Instant at = from; at.isBefore(to); ) {
            ZonedDateTime local = at.atZone(zone);
            Instant nextHour = local.truncatedTo(ChronoUnit.HOURS).plusHours(1).toInstant();
            Instant end = nextHour.isBefore(to) ? nextHour : to;
            slots.merge(new HourSlot(local.getDayOfWeek().getValue() - 1, local.getHour(), category),
                Duration.between(at, end).toMillis(), Long::sum);
            at = end;
        }
    }

    private static List<DayOfWeekStat> dayOfWeek(LocalDate from, List<DailyTrendPoint> trend) {
        long[][] sums = new long[7][3];
        for (int i = 0; i < trend.size(); i++) {
            DailyTrendPoint point = trend.get(i);
            if (point.totalSeconds() == 0) continue;
            long[] sum = sums[from.plusDays(i).getDayOfWeek().getValue() - 1];
            sum[0] += point.productiveSeconds();
            sum[1] += point.totalSeconds();
            sum[2]++;
        }
        List<DayOfWeekStat> stats = new ArrayList<>(7);
        for (int i = 0; i < 7; i++) {
            long days = Math.max(1, sums[i][2]);
            stats.add(new DayOfWeekStat(i + 1, sums[i][0] / days, sums[i][1] / days, (int) sums[i][2]));
        }
        return stats;
    }

    private static List<DistractionEntry> topDistractions(List<Day> days, Set<String> productive) {
        Map<String, AppTotal> apps = new LinkedHashMap<>();
        days.forEach(day -> day.apps().forEach((key, app) -> apps.merge(key, app, AppTotal::plus)));
        return apps.values().stream()
            .filter(app -> !productive.contains(app.category()))
            .sorted(Comparator.comparingLong(AppTotal::millis).reversed())
            .limit(10)
            .map(app -> new DistractionEntry(app.appName(), app.bundleId(), app.domain(), app.category(), app.millis() / 1000, app.sessionCount()))
            .toList();
    }

    private static List<CategoryBreakdownEntry> categoryBreakdown(List<Day> days) {
        Map<String, Long> seconds = new LinkedHashMap<>();
        days.forEach(day -> day.categories().forEach((category, value) -> seconds.merge(category, value, Long::sum)));
        long total = seconds.values().stream().mapToLong(Long::longValue).sum();
        return seconds.entrySet().stream()
            .sorted(Map.Entry.<String, Long>comparingByValue().reversed())
            .map(e -> new CategoryBreakdownEntry(e.getKey(), e.getValue(),
                (int) Math.round(e.getValue() * 100.0 / total)))
            .toList();
    }

    private static StreakStats streaks(List<DailyTrendPoint> trend) {
        int current = 0;
        int longest = 0;
        for (DailyTrendPoint point : trend) {
            current = point.productiveSeconds() >= DEFAULT_STREAK_THRESHOLD_SECONDS ? current + 1 : 0;
            longest = Math.max(longest, current);
        }
        return new StreakStats(current, longest, DEFAULT_STREAK_THRESHOLD_SECONDS);
    }

    /**
     * Categories with focus=true are "productive". If thresholds aren't seeded
     * yet (fresh install) we fall back to a sensible default so the page isn't
     * blank before the user opens settings.
     */
    private Set<String> productiveCategoryNames() {
        Set<String> out = new HashSet<>();
        for (CategoryThreshold t : thresholdRepo.findAll()) {
            if (t.isFocus()) out.add(t.getCategory());
        }
        if (out.isEmpty()) {
            out.add("Code");
            out.add("Coding");
            out.add("Design");
            out.add("Writing");
            out.add("Reading");
        }
        return out;
    }
}
