package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ClientReportResponse;
import com.abhinavgpt.server.dto.ClientReportResponse.ClientTime;
import com.abhinavgpt.server.dto.ClientReportResponse.UnmatchedActivity;
import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.entity.BrowserEvent;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.entity.TitleEvent;
import com.abhinavgpt.server.repository.AppSessionRepository;
import com.abhinavgpt.server.repository.BrowserEventRepository;
import com.abhinavgpt.server.repository.ClientRuleRepository;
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
import java.util.function.Function;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import java.util.stream.Stream;

@Service
public class ClientReportService {

    private static final int MAX_DAYS = 366;
    private static final Duration LONGEST_SESSION = Duration.ofHours(4);
    private static final Pattern LEADING_NOISE = Pattern.compile("^(?:[^\\p{L}\\p{N}(]+|\\(\\d+\\+?\\)\\s*)+");

    private record Activity(String appName, String bundleId, String title, String context,
                            String domain, String pageTitle, String url) {

        static Activity of(AppSession s) {
            return new Activity(s.getAppName(), s.getBundleId(), s.getWindowTitle(), s.getEnrichedContext(),
                null, null, null);
        }

        Activity withTitle(String newTitle) {
            String page = pageTitle == null ? "" : LEADING_NOISE.matcher(pageTitle).replaceFirst("").strip();
            boolean samePage = !page.isEmpty() && newTitle != null && newTitle.contains(page);
            return samePage
                ? new Activity(appName, bundleId, newTitle, null, domain, pageTitle, url)
                : new Activity(appName, bundleId, newTitle, null, null, null, null);
        }

        Activity withPage(BrowserEvent e) {
            return new Activity(appName, bundleId, null, null, e.getDomain(), e.getTitle(), e.getUrl());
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

    private record Change(Instant at, Function<Activity, Activity> apply) {}

    private record Label(String first, String second) {}

    private final AppSessionRepository sessions;
    private final BrowserEventRepository pages;
    private final TitleEventRepository titles;
    private final ClientRuleRepository rules;
    private final CategoryResolver categories;

    public ClientReportService(AppSessionRepository sessions, BrowserEventRepository pages,
                               TitleEventRepository titles, ClientRuleRepository rules,
                               CategoryResolver categories) {
        this.sessions = sessions;
        this.pages = pages;
        this.titles = titles;
        this.rules = rules;
        this.categories = categories;
    }

    public ClientReportResponse report(LocalDate from, LocalDate to, ZoneId zone, Instant now,
                                       int dayStartHour, int unmatchedLimit) {
        long days = ChronoUnit.DAYS.between(from, to) + 1;
        if (days < 1 || days > MAX_DAYS) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "range must be 1 to " + MAX_DAYS + " days");
        }
        Instant start = from.atStartOfDay(zone).plusHours(dayStartHour).toInstant();
        Instant end = to.plusDays(1).atStartOfDay(zone).plusHours(dayStartHour).toInstant();

        Map<Activity, Long> millis = millisPerActivity(start, end, now);
        ClientMatcher matcher = new ClientMatcher(rules.findAllSorted());
        Map<Label, Long> matched = new HashMap<>();
        Map<Label, Long> unmatched = new HashMap<>();
        millis.forEach((activity, ms) -> {
            Optional<ClientRule> rule = matcher.match(activity.text(), activity.apps());
            if (rule.isPresent()) {
                matched.merge(new Label(rule.get().client(), rule.get().project()), ms, Long::sum);
            } else {
                unmatched.merge(new Label(activity.appName(), activity.detail()), ms, Long::sum);
            }
        });

        long unmatchedMillis = sum(unmatched);
        long totalMillis = sum(matched) + unmatchedMillis;
        return new ClientReportResponse(from.toString(), to.toString(), totalMillis / 1000,
            largestFirst(matched)
                .map(e -> new ClientTime(e.getKey().first(), e.getKey().second(), e.getValue() / 1000,
                    Math.round(e.getValue() * 1000.0 / totalMillis) / 10.0))
                .toList(),
            unmatchedMillis / 1000,
            largestFirst(unmatched).limit(unmatchedLimit)
                .map(e -> new UnmatchedActivity(e.getKey().first(), e.getKey().second(), e.getValue() / 1000))
                .toList());
    }

    private Map<Activity, Long> millisPerActivity(Instant start, Instant end, Instant now) {
        Instant eventsFrom = start.minus(LONGEST_SESSION);
        List<BrowserEvent> pageEvents = pages.findByStartedAtBetween(eventsFrom, end);
        List<TitleEvent> titleEvents = titles.findInWindow(eventsFrom, end);
        Map<Activity, Long> millis = new HashMap<>();
        for (AppSession session : sessions.findSessionsOverlapping(start, end)) {
            if ("idle".equals(session.getKind())) continue;
            Instant to = SessionMergeService.effectiveEnd(session, end, now);
            Activity activity = Activity.of(session);
            Instant at = session.getStartedAt();
            for (Change change : changesDuring(session, at, to, titleEvents, pageEvents)) {
                add(millis, activity, latest(at, start), change.at());
                activity = change.apply().apply(activity);
                at = change.at();
            }
            add(millis, activity, latest(at, start), to);
        }
        return millis;
    }

    private List<Change> changesDuring(AppSession session, Instant from, Instant to,
                                       List<TitleEvent> titleEvents, List<BrowserEvent> pageEvents) {
        List<Change> changes = new ArrayList<>();
        for (TitleEvent e : between(titleEvents, TitleEvent::timestamp, from, to)) {
            if (Objects.equals(e.bundleId(), session.getBundleId())) {
                changes.add(new Change(e.timestamp(), a -> a.withTitle(e.title())));
            }
        }
        if (categories.isBrowserBundle(session.getBundleId())) {
            for (BrowserEvent e : between(pageEvents, BrowserEvent::getTimestamp, from, to)) {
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

    private static void add(Map<Activity, Long> millis, Activity activity, Instant from, Instant to) {
        long ms = Duration.between(from, to).toMillis();
        if (ms > 0) millis.merge(activity, ms, Long::sum);
    }

    private static Instant latest(Instant a, Instant b) {
        return a.isAfter(b) ? a : b;
    }

    private static long sum(Map<Label, Long> millis) {
        return millis.values().stream().mapToLong(Long::longValue).sum();
    }

    private static Stream<Map.Entry<Label, Long>> largestFirst(Map<Label, Long> millis) {
        return millis.entrySet().stream().sorted(Map.Entry.<Label, Long>comparingByValue().reversed());
    }
}
