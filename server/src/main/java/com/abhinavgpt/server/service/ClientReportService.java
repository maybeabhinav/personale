package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ActivitySpan;
import com.abhinavgpt.server.dto.AppUsageEntry;
import com.abhinavgpt.server.dto.ClientActivity;
import com.abhinavgpt.server.dto.ClientDay;
import com.abhinavgpt.server.dto.ClientReportResponse;
import com.abhinavgpt.server.dto.ClientReportResponse.ClientTime;
import com.abhinavgpt.server.dto.ClientReportResponse.UnmatchedActivity;
import com.abhinavgpt.server.dto.ClientRulePreview;
import com.abhinavgpt.server.dto.ClientRulePreviewRequest;
import com.abhinavgpt.server.dto.ClientRuleRequest;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.ClientRuleRepository;
import com.abhinavgpt.server.service.ActivityTimeService.Activity;
import com.abhinavgpt.server.service.ActivityTimeService.Span;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.stream.Stream;

@Service
public class ClientReportService {

    private static final int MAX_PREVIEW_RULES = 10;
    private static final Duration LONGEST_JOINED_GAP = Duration.ofMinutes(1);

    private record Client(String name, String project) {}

    private record Unmatched(String app, String bundleId, String domain, String detail, String category) {}

    private record LogRow(Span span, long millis) {}

    private record App(String name, String bundleId, String domain, String category) {}

    private final ActivityTimeService activities;
    private final ClientRuleRepository rules;

    public ClientReportService(ActivityTimeService activities, ClientRuleRepository rules) {
        this.activities = activities;
        this.rules = rules;
    }

    public ClientReportResponse report(LocalDate from, LocalDate to, ZoneId zone, Instant now,
                                       int dayStartHour, int unmatchedLimit) {
        ClientMatcher matcher = new ClientMatcher(rules.findAllSorted());
        Map<Client, Long> matched = new HashMap<>();
        Map<Unmatched, Long> unmatched = new HashMap<>();
        activities.millis(from, to, zone, now, dayStartHour).forEach((activity, ms) ->
            ownerOf(activity, matcher).ifPresentOrElse(
                rule -> matched.merge(new Client(rule.client(), rule.project()), ms, Long::sum),
                () -> unmatched.merge(new Unmatched(activity.appName(), activity.bundleId(), activity.domain(),
                    activity.detail(), activities.categoryOf(activity)), ms, Long::sum)));

        long unmatchedMillis = sum(unmatched);
        long totalMillis = sum(matched) + unmatchedMillis;
        return new ClientReportResponse(from.toString(), to.toString(), totalMillis / 1000,
            largestFirst(matched)
                .map(e -> new ClientTime(e.getKey().name(), e.getKey().project(), e.getValue() / 1000,
                    Math.round(e.getValue() * 1000.0 / totalMillis) / 10.0))
                .toList(),
            unmatchedMillis / 1000,
            largestFirst(unmatched).limit(unmatchedLimit)
                .map(e -> new UnmatchedActivity(e.getKey().app(), e.getKey().bundleId(), e.getKey().domain(),
                    e.getKey().detail(), e.getKey().category(), e.getValue() / 1000))
                .toList());
    }

    public List<ClientActivity> activitiesOf(String client, String project, LocalDate from, LocalDate to, ZoneId zone, Instant now,
                                             int dayStartHour, int limit) {
        ClientMatcher matcher = new ClientMatcher(rules.findAllSorted());
        Map<ClientActivity, Long> millis = new HashMap<>();
        Map<ClientActivity, LocalDate> lastDates = new HashMap<>();
        ActivityTimeService.checkRange(from, to);
        from.datesUntil(to.plusDays(1)).forEach(date ->
            activities.millis(date, date, zone, now, dayStartHour).forEach((activity, ms) ->
                ownerOf(activity, matcher)
                    .filter(rule -> rule.client().equals(client)
                        && (project == null || project.equals(Objects.requireNonNullElse(rule.project(), ""))))
                    .ifPresent(rule -> {
                        ClientActivity row = new ClientActivity(activity.appName(), activity.bundleId(),
                            activity.domain(), activity.detail(), activities.categoryOf(activity), rule.client(),
                            rule.project(), rule.id(), rule.keyword(), null, 0);
                        millis.merge(row, ms, Long::sum);
                        lastDates.put(row, date);
                    })));
        return largestFirst(millis).limit(limit).map(e -> {
            ClientActivity a = e.getKey();
            return new ClientActivity(a.app(), a.bundleId(), a.domain(), a.detail(), a.category(), a.client(),
                a.project(), a.ruleId(), a.keyword(), lastDates.get(a).toString(), e.getValue() / 1000);
        }).toList();
    }

    public List<ClientDay> days(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        ActivityTimeService.checkRange(from, to);
        ClientMatcher matcher = new ClientMatcher(rules.findAllSorted());
        return from.datesUntil(to.plusDays(1)).flatMap(date -> {
            Map<Client, Long> millis = new HashMap<>();
            activities.millis(date, date, zone, now, dayStartHour).forEach((activity, ms) -> millis.merge(
                ownerOf(activity, matcher).map(rule -> new Client(rule.client(), rule.project()))
                    .orElse(new Client(null, null)), ms, Long::sum));
            return largestFirst(millis).map(e ->
                new ClientDay(date.toString(), e.getKey().name(), e.getKey().project(), e.getValue() / 1000));
        }).toList();
    }

    public Optional<ClientActivity> current(Instant now) {
        return activities.current(now).map(activity -> {
            Optional<ClientRule> owner = ownerOf(activity, new ClientMatcher(rules.findAllSorted()));
            return new ClientActivity(activity.appName(), activity.bundleId(), activity.domain(), activity.detail(),
                activities.categoryOf(activity), owner.map(ClientRule::client).orElse(null),
                owner.map(ClientRule::project).orElse(null), owner.map(ClientRule::id).orElse(null),
                owner.map(ClientRule::keyword).orElse(null), null, 0);
        });
    }

    public List<ActivitySpan> log(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        ClientMatcher matcher = new ClientMatcher(rules.findAllSorted());
        Map<Activity, String> owners = new HashMap<>();
        List<LogRow> joined = new ArrayList<>();
        for (Span span : activities.dayWithBreaks(date, zone, now, dayStartHour)) {
            LogRow row = joined.isEmpty() ? null : joined.getLast();
            Span last = row == null ? null : row.span();
            long millis = Duration.between(span.from(), span.to()).toMillis();
            boolean continues = last != null && sameRow(last.activity(), span.activity())
                && Duration.between(last.to(), span.from()).compareTo(LONGEST_JOINED_GAP) < 0;
            if (continues) joined.set(joined.size() - 1, new LogRow(
                new Span(last.activity(), last.sessionId(), last.from(), span.to()), row.millis() + millis));
            else joined.add(new LogRow(span, millis));
        }
        DateTimeFormatter time = DateTimeFormatter.ofPattern("HH:mm:ss").withZone(zone);
        return joined.stream().map(row -> {
            Span span = row.span();
            Activity a = span.activity();
            long seconds = row.millis() / 1000;
            if (a == null) return new ActivitySpan(time.format(span.from()), span.from(), span.to(), true, null, null, null, null, null, null, false, span.sessionId(), seconds);
            String client = owners.computeIfAbsent(a, key ->
                ownerOf(key, matcher).map(ClientRule::client).orElse(""));
            return new ActivitySpan(time.format(span.from()), span.from(), span.to(), false, a.appName(), a.bundleId(), a.domain(), a.detail(),
                activities.categoryOf(a), client.isEmpty() ? null : client, a.client() != null,
                BreakService.OFFLINE_ID.equals(a.bundleId()) ? span.sessionId() : null, seconds);
        }).toList();
    }

    private static boolean sameRow(Activity a, Activity b) {
        if (a == null || b == null) return false;
        return Objects.equals(a.bundleId(), b.bundleId()) && Objects.equals(a.appName(), b.appName())
            && Objects.equals(a.detail(), b.detail()) && Objects.equals(a.client(), b.client())
            && !BreakService.OFFLINE_ID.equals(a.bundleId());
    }

    public List<AppUsageEntry> apps(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        Map<App, Long> millis = new HashMap<>();
        activities.millis(from, to, zone, now, dayStartHour).forEach((activity, ms) ->
            millis.merge(activity.domain() != null
                ? new App(activity.domain(), null, activity.domain(), activities.categoryOf(activity))
                : new App(activity.appName(), activity.bundleId(), null, activities.categoryOf(activity)), ms, Long::sum));
        return largestFirst(millis)
            .map(e -> new AppUsageEntry(e.getKey().name(), e.getKey().bundleId(), e.getKey().domain(),
                e.getKey().category(), e.getValue() / 1000))
            .toList();
    }

    public List<ClientRulePreview> preview(ClientRulePreviewRequest request, ZoneId zone, Instant now) {
        if (request.from() == null || request.to() == null || request.rules() == null
            || request.rules().isEmpty() || request.rules().size() > MAX_PREVIEW_RULES
            || request.rules().stream().anyMatch(r -> r.client() == null || r.keyword() == null || r.keyword().isBlank())) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                "send from, to and 1 to " + MAX_PREVIEW_RULES + " rules with a client and a keyword");
        }
        List<ClientRule> saved = rules.findAllSorted();
        ClientMatcher before = new ClientMatcher(saved);
        Map<Activity, Long> millis = activities.millis(request.from(), request.to(), zone, now,
            Math.clamp(request.dayStartHour(), 0, 23));
        Map<Activity, Optional<ClientRule>> owners = new HashMap<>();
        millis.keySet().forEach(a -> owners.put(a, ownerOf(a, before)));
        return request.rules().stream().map(rule -> preview(rule, request.replaces(), saved, millis, owners)).toList();
    }

    private static ClientRulePreview preview(ClientRuleRequest request, Long replaces, List<ClientRule> saved,
                                             Map<Activity, Long> millis, Map<Activity, Optional<ClientRule>> owners) {
        ClientRule candidate = new ClientRule(Long.MAX_VALUE, request.client().strip(), request.project(),
            request.keyword().strip(), request.app(), null);
        ClientMatcher after = new ClientMatcher(Stream.concat(
            saved.stream().filter(rule -> !isReplacedBy(rule, candidate) && !rule.id().equals(replaces)), Stream.of(candidate)).toList());
        long gained = 0;
        long matched = 0;
        long lost = 0;
        Map<String, Long> moved = new HashMap<>();
        for (var entry : millis.entrySet()) {
            Activity activity = entry.getKey();
            if (activity.client() != null) continue;
            Optional<ClientRule> owner = owners.get(activity);
            Optional<ClientRule> next = after.match(activity.text(), activity.apps()).filter(activity::isOpenFor);
            if (owner.isPresent() && next.isEmpty()) lost += entry.getValue();
            if (next.filter(candidate::equals).isEmpty()) continue;
            matched += entry.getValue();
            boolean isSameClient = owner.isPresent() && owner.get().client().equalsIgnoreCase(candidate.client());
            if (isSameClient && Objects.equals(owner.get().project(), candidate.project())) continue;
            gained += entry.getValue();
            if (!isSameClient) owner.ifPresent(rule -> moved.merge(rule.client(), entry.getValue(), Long::sum));
        }
        return new ClientRulePreview(request.keyword(), gained / 1000, sum(moved) / 1000,
            largestFirst(moved).map(Map.Entry::getKey).toList(), matched / 1000, lost / 1000);
    }

    private static boolean isReplacedBy(ClientRule rule, ClientRule candidate) {
        return rule.keyword().equalsIgnoreCase(candidate.keyword())
            && Objects.requireNonNullElse(rule.app(), "").equalsIgnoreCase(Objects.requireNonNullElse(candidate.app(), ""));
    }

    static Optional<ClientRule> ownerOf(Activity activity, ClientMatcher matcher) {
        return activity.client() != null
            ? Optional.of(new ClientRule(null, activity.client(), activity.project(), null, null, null))
            : matcher.match(activity.text(), activity.apps()).filter(activity::isOpenFor);
    }

    private static long sum(Map<?, Long> millis) {
        return millis.values().stream().mapToLong(Long::longValue).sum();
    }

    private static <K> Stream<Map.Entry<K, Long>> largestFirst(Map<K, Long> millis) {
        return millis.entrySet().stream().sorted(Map.Entry.<K, Long>comparingByValue().reversed());
    }
}
