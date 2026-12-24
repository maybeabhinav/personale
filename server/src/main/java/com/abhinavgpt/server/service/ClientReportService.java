package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ActivitySpan;
import com.abhinavgpt.server.dto.AppUsageEntry;
import com.abhinavgpt.server.dto.ClientActivity;
import com.abhinavgpt.server.dto.ClientBlockRequest;
import com.abhinavgpt.server.dto.ClientDay;
import com.abhinavgpt.server.dto.ClientReportResponse;
import com.abhinavgpt.server.dto.ClientReportResponse.ClientTime;
import com.abhinavgpt.server.dto.ClientReportResponse.UnmatchedActivity;
import com.abhinavgpt.server.dto.ClientRulePreview;
import com.abhinavgpt.server.dto.ClientRulePreviewRequest;
import com.abhinavgpt.server.dto.ClientRuleRequest;
import com.abhinavgpt.server.dto.CurrentWork.Reason;
import com.abhinavgpt.server.dto.Suggestion;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.ClientRuleRepository;
import com.abhinavgpt.server.repository.EntryBreakRepository;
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
import java.util.Arrays;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.function.BiPredicate;
import java.util.function.Function;
import java.util.stream.Stream;

@Service
public class ClientReportService {

    private static final int MAX_PREVIEW_RULES = 10;
    private static final int MAX_FOUND = 500;
    private static final Duration LONGEST_JOINED_GAP = Duration.ofMinutes(1);

    private record Client(String name, String project) {}

    /** The rule or the exact time that gives what is recorded now to a client, if any. */
    record Current(Activity activity, ClientActivity row, String folder, Instant since, Optional<Reason> reason) {}

    private record Unmatched(String app, String bundleId, String domain, String detail, String category, String root) {}

    private record LogRow(Span span, long millis) {}

    private record App(String name, String bundleId, String domain, String category) {}

    private interface EachActivity {
        void accept(LocalDate date, Activity activity, long millis);
    }

    private final ActivityTimeService activities;
    private final ClientRuleRepository rules;
    private final ExclusionService exclusions;
    private final ClientOwners owners;
    private final EntryBreakRepository entryBreaks;
    private final ClientSuggestions suggestions;
    private final FolderNames folders;

    ClientReportService(ActivityTimeService activities, ClientRuleRepository rules, ExclusionService exclusions, ClientOwners owners,
                        EntryBreakRepository entryBreaks, ClientSuggestions suggestions, FolderNames folders) {
        this.folders = folders;
        this.suggestions = suggestions;
        this.entryBreaks = entryBreaks;
        this.owners = owners;
        this.activities = activities;
        this.exclusions = exclusions;
        this.rules = rules;
    }

    public ClientReportResponse report(LocalDate from, LocalDate to, ZoneId zone, Instant now,
                                       int dayStartHour, int unmatchedLimit) {
        Function<Activity, Optional<ClientRule>> ownerOf = owners.now();
        Map<Client, Long> matched = new HashMap<>();
        Map<Unmatched, Long> unmatched = new HashMap<>();
        Map<Unmatched, LocalDate> lastDates = new HashMap<>();
        Map<Unmatched, Activity> samples = new HashMap<>();
        Map<LocalDate, Map<Activity, Long>> days = activities.millisPerDay(from, to, zone, now, dayStartHour);
        days.forEach((date, day) -> day.forEach((activity, ms) ->
            ownerOf.apply(activity).ifPresentOrElse(
                rule -> matched.merge(new Client(rule.client(), rule.project()), ms, Long::sum),
                () -> {
                    Unmatched row = new Unmatched(activity.appName(), activity.bundleId(), activity.domain(),
                        activity.detail(), activities.categoryOf(activity), ProjectFolder.rootOf(activity.folder()));
                    unmatched.merge(row, ms, Long::sum);
                    lastDates.put(row, date);
                    samples.put(row, activity);
                })));

        long unmatchedMillis = sum(unmatched);
        long totalMillis = sum(matched) + unmatchedMillis;
        LocalDate last = lastRecorded(days, to);
        Function<Activity, Suggestion> suggestion = suggestions.until(last, days.get(last), zone, now, dayStartHour, ownerOf);
        return new ClientReportResponse(from.toString(), to.toString(), totalMillis / 1000,
            largestFirst(matched)
                .map(e -> new ClientTime(e.getKey().name(), e.getKey().project(), e.getValue() / 1000,
                    Math.round(e.getValue() * 1000.0 / totalMillis) / 10.0))
                .toList(),
            unmatchedMillis / 1000,
            largestFirst(unmatched).limit(unmatchedLimit)
                .map(e -> new UnmatchedActivity(e.getKey().app(), e.getKey().bundleId(), e.getKey().domain(),
                    e.getKey().detail(), e.getKey().category(), lastDates.get(e.getKey()).toString(), e.getValue() / 1000,
                    folders.of(samples.get(e.getKey()).folder()), suggestion.apply(samples.get(e.getKey()))))
                .toList());
    }

    private static LocalDate lastRecorded(Map<LocalDate, Map<Activity, Long>> days, LocalDate to) {
        return days.entrySet().stream().filter(day -> !day.getValue().isEmpty()).map(Map.Entry::getKey).max(Comparator.naturalOrder()).orElse(to);
    }

    public List<ClientActivity> activitiesOf(String client, String project, LocalDate from, LocalDate to, ZoneId zone, Instant now,
                                             int dayStartHour, int limit) {
        return largest(from, to, zone, now, dayStartHour, limit, (activity, owner) -> owner.filter(rule -> rule.client().equals(client)
            && (project == null || project.equals(Objects.requireNonNullElse(rule.project(), "")))).isPresent());
    }

    public List<ClientActivity> search(String text, LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour, int limit) {
        List<String> words = List.of(text.strip().toLowerCase(Locale.ROOT).split("\\s+"));
        return joined(largest(from, to, zone, now, dayStartHour, MAX_FOUND, (activity, owner) -> {
            String known = activity.text().toLowerCase(Locale.ROOT);
            return words.stream().allMatch(known::contains);
        }), limit);
    }

    private static List<ClientActivity> joined(List<ClientActivity> found, int limit) {
        Map<List<String>, ClientActivity> rows = new LinkedHashMap<>();
        for (ClientActivity a : found) {
            rows.merge(Arrays.asList(a.app(), a.domain(), a.detail(), a.client()), a, (one, other) -> new ClientActivity(one.app(), one.bundleId(),
                one.domain(), one.detail(), one.category(), one.client(), one.project(), one.ruleId(), one.keyword(),
                one.lastDate().compareTo(other.lastDate()) > 0 ? one.lastDate() : other.lastDate(), one.billed(), one.seconds() + other.seconds()));
        }
        return rows.values().stream().sorted(Comparator.comparingLong(ClientActivity::seconds).reversed()).limit(limit).toList();
    }

    private List<ClientActivity> largest(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour, int limit,
                                         BiPredicate<Activity, Optional<ClientRule>> wanted) {
        Function<Activity, Optional<ClientRule>> ownerOf = owners.now();
        Map<ClientActivity, Long> millis = new HashMap<>();
        Map<ClientActivity, LocalDate> lastDates = new HashMap<>();
        Map<Activity, Optional<ClientActivity>> rows = new HashMap<>();
        eachDay(from, to, zone, now, dayStartHour, (date, activity, ms) -> rows.computeIfAbsent(activity, key -> {
            Optional<ClientRule> owner = ownerOf.apply(key);
            return wanted.test(key, owner) ? Optional.of(rowOf(key, owner)) : Optional.empty();
        }).ifPresent(row -> {
            millis.merge(row, ms, Long::sum);
            lastDates.put(row, date);
        }));
        return largestFirst(millis).limit(limit).map(e -> {
            ClientActivity a = e.getKey();
            return new ClientActivity(a.app(), a.bundleId(), a.domain(), a.detail(), a.category(), a.client(),
                a.project(), a.ruleId(), a.keyword(), lastDates.get(a).toString(), a.billed(), e.getValue() / 1000);
        }).toList();
    }

    public List<ClientDay> days(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        Function<Activity, Optional<ClientRule>> ownerOf = owners.now();
        return activities.millisPerDay(from, to, zone, now, dayStartHour).entrySet().stream().flatMap(day -> {
            Map<Client, Long> millis = new HashMap<>();
            day.getValue().forEach((activity, ms) -> millis.merge(
                ownerOf.apply(activity).map(rule -> new Client(rule.client(), rule.project()))
                    .orElse(new Client(null, null)), ms, Long::sum));
            return largestFirst(millis).map(e ->
                new ClientDay(day.getKey().toString(), e.getKey().name(), e.getKey().project(), e.getValue() / 1000));
        }).toList();
    }

    Optional<Current> current(Instant now) {
        List<Span> spans = activities.untilNow(now);
        if (spans.isEmpty()) return Optional.empty();
        Function<Activity, Optional<ClientRule>> ownerOf = owners.now();
        Activity activity = spans.getLast().activity();
        Optional<ClientRule> owner = ownerOf.apply(activity);
        return Optional.of(new Current(activity, rowOf(activity, owner), folders.of(activity.folder()), sinceWhen(spans, ownerOf), owner.map(rule -> rule.id() == null
            ? Reason.of(Reason.Kind.block) : new Reason(Reason.Kind.rule, rule.keyword(), rule.id()))));
    }

    private static Instant sinceWhen(List<Span> spans, Function<Activity, Optional<ClientRule>> ownerOf) {
        int first = spans.size() - 1;
        while (first > 0 && continues(spans.get(first - 1), spans.get(first), ownerOf)) first--;
        return spans.get(first).from();
    }

    private static boolean continues(Span last, Span next, Function<Activity, Optional<ClientRule>> ownerOf) {
        return sameRow(last.activity(), next.activity(), ownerOf) && Duration.between(last.to(), next.from()).compareTo(LONGEST_JOINED_GAP) < 0;
    }

    private ClientActivity rowOf(Activity activity, Optional<ClientRule> owner) {
        return new ClientActivity(activity.appName(), activity.bundleId(), activity.domain(), activity.detail(),
            activities.categoryOf(activity), owner.map(ClientRule::client).orElse(null),
            owner.map(ClientRule::project).orElse(null), owner.map(ClientRule::id).orElse(null),
            owner.map(ClientRule::keyword).orElse(null), null,
            owner.filter(rule -> activity.isBilled(rule.client(), rule.project())).isPresent(), 0);
    }

    private void eachDay(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour, EachActivity each) {
        activities.millisPerDay(from, to, zone, now, dayStartHour)
            .forEach((date, millis) -> millis.forEach((activity, ms) -> each.accept(date, activity, ms)));
    }

    public List<ActivitySpan> log(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        Function<Activity, Optional<ClientRule>> ownerOf = owners.now();
        List<LogRow> joined = new ArrayList<>();
        List<Span> spans = activities.spansPerDay(List.of(date), zone, now, dayStartHour).get(date);
        for (Span span : spans) {
            LogRow row = joined.isEmpty() ? null : joined.getLast();
            Span last = row == null ? null : row.span();
            long millis = Duration.between(span.from(), span.to()).toMillis();
            if (last != null && continues(last, span, ownerOf)) joined.set(joined.size() - 1, new LogRow(
                new Span(last.activity(), last.sessionId(), last.from(), span.to()), row.millis() + millis));
            else joined.add(new LogRow(span, millis));
        }
        DateTimeFormatter time = DateTimeFormatter.ofPattern("HH:mm:ss").withZone(zone);
        Map<Long, EntryBreakRepository.Entry> entries = entryBreaks.findEntries(joined.stream().map(LogRow::span)
            .filter(span -> span.activity() != null && isOffline(span.activity())).map(Span::sessionId).distinct().toList());
        Function<Activity, Suggestion> suggestion = suggestions.until(date, dayOf(spans, date, zone, now, dayStartHour), zone, now, dayStartHour, ownerOf);
        List<ActivitySpan> log = joined.stream().map(row -> {
            Span span = row.span();
            Activity a = span.activity();
            long seconds = row.millis() / 1000;
            if (a == null) return new ActivitySpan(time.format(span.from()), span.from(), span.to(), true, null, null, null, null, null, null, null, false, span.sessionId(), seconds, null, null, null, null, null);
            Optional<ClientRule> owner = ownerOf.apply(a);
            return new ActivitySpan(time.format(span.from()), span.from(), span.to(), false, a.appName(), a.bundleId(), a.domain(), a.detail(),
                activities.categoryOf(a), owner.map(ClientRule::client).orElse(null), owner.map(ClientRule::project).orElse(null), a.client() != null,
                isOffline(a) ? span.sessionId() : null, seconds, isOffline(a) ? entryOf(span, entries.get(span.sessionId())) : null, null,
                a.isBilled() ? true : null, folders.of(a.folder()), owner.isPresent() ? null : suggestion.apply(a));
        }).toList();
        Stream<ActivitySpan> excluded = exclusions.during(ActivityTimeService.startOf(date, zone, dayStartHour),
                ActivityTimeService.startOf(date.plusDays(1), zone, dayStartHour), now).stream()
            .map(stretch -> new ActivitySpan(time.format(stretch.from()), stretch.from(), stretch.to(), false, null, null, null, stretch.whole().reason(),
                null, null, null, false, null, stretch.seconds(), null,
                new ActivitySpan.Exclusion(true, stretch.whole().id(), stretch.whole().startedAt(), stretch.whole().endedAt()), null, null, null));
        return Stream.concat(log.stream(), excluded).sorted(Comparator.comparing(ActivitySpan::from)).toList();
    }

    /** A closed day is known already. The day that is still open would need another read. */
    private Map<Activity, Long> dayOf(List<Span> spans, LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        return ActivityTimeService.startOf(date.plusDays(1), zone, dayStartHour).isAfter(now)
            ? ActivityTimeService.millisPerActivity(spans.stream().filter(span -> span.activity() != null).toList())
            : activities.millisPerDay(date, date, zone, now, dayStartHour).get(date);
    }

    private static ActivitySpan.Entry entryOf(Span span, EntryBreakRepository.Entry entry) {
        return entry == null ? new ActivitySpan.Entry(span.sessionId(), span.from(), span.to(), null)
            : new ActivitySpan.Entry(entry.id(), entry.from(), entry.to(), entry.fromBreak() ? true : null);
    }

    private static boolean isOffline(Activity activity) {
        return BreakService.OFFLINE_ID.equals(activity.bundleId());
    }

    /** Windows with the same title can work in different folders. */
    private static boolean sameRow(Activity a, Activity b, Function<Activity, Optional<ClientRule>> ownerOf) {
        if (a == null || b == null) return false;
        return Objects.equals(a.bundleId(), b.bundleId()) && Objects.equals(a.appName(), b.appName())
            && Objects.equals(a.detail(), b.detail()) && Objects.equals(a.client(), b.client()) && Objects.equals(a.project(), b.project())
            && a.isBilled() == b.isBilled() && !isOffline(a) && ProjectFolder.isSame(a.folder(), b.folder())
            && (a.folder() == null || clientOf(a, ownerOf).equals(clientOf(b, ownerOf)));
    }

    private static Optional<Client> clientOf(Activity activity, Function<Activity, Optional<ClientRule>> ownerOf) {
        return ownerOf.apply(activity).map(rule -> new Client(rule.client(), rule.project()));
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
        Map<Activity, Long> millis = new HashMap<>();
        Map<Activity, Set<LocalDate>> dates = new HashMap<>();
        eachDay(request.from(), request.to(), zone, now, Math.clamp(request.dayStartHour(), 0, 23), (date, activity, ms) -> {
            millis.merge(activity, ms, Long::sum);
            dates.computeIfAbsent(activity, key -> new HashSet<>()).add(date);
        });
        Map<Activity, Optional<ClientRule>> owners = new HashMap<>();
        millis.keySet().forEach(a -> owners.put(a, ownerOf(a, before)));
        return request.rules().stream().map(rule -> preview(rule, request.replaces(), saved, millis, dates, owners)).toList();
    }

    private ClientRulePreview preview(ClientRuleRequest request, Long replaces, List<ClientRule> saved,
                                             Map<Activity, Long> millis, Map<Activity, Set<LocalDate>> dates,
                                             Map<Activity, Optional<ClientRule>> owners) {
        ClientRule candidate = new ClientRule(Long.MAX_VALUE, request.client().strip(), request.project(),
            request.keyword().strip(), request.app(), null);
        ClientMatcher after = new ClientMatcher(Stream.concat(
            saved.stream().filter(rule -> !isReplacedBy(rule, candidate) && !rule.id().equals(replaces)), Stream.of(candidate)).toList());
        long gained = 0;
        long matched = 0;
        long lost = 0;
        Map<String, Long> moved = new HashMap<>();
        Set<LocalDate> days = new HashSet<>();
        Map<String, Long> places = new HashMap<>();
        for (var entry : millis.entrySet()) {
            Activity activity = entry.getKey();
            if (activity.client() != null) continue;
            Optional<ClientRule> owner = owners.get(activity);
            Optional<ClientRule> next = activity.ownerBy(after);
            if (owner.isPresent() && next.isEmpty()) lost += entry.getValue();
            if (next.filter(candidate::equals).isEmpty()) continue;
            matched += entry.getValue();
            days.addAll(dates.get(activity));
            if (activity.folder() != null) places.merge(folders.of(activity.folder()), entry.getValue(), Long::sum);
            boolean isSameClient = owner.isPresent() && owner.get().client().equalsIgnoreCase(candidate.client());
            if (isSameClient && Objects.equals(owner.get().project(), candidate.project())) continue;
            gained += entry.getValue();
            if (!isSameClient) owner.ifPresent(rule -> moved.merge(rule.client(), entry.getValue(), Long::sum));
        }
        return new ClientRulePreview(request.keyword(), gained / 1000, sum(moved) / 1000,
            largestFirst(moved).map(Map.Entry::getKey).toList(), matched / 1000, lost / 1000, days.size(),
            largestFirst(places).map(Map.Entry::getKey).toList());
    }

    /** The parts of a time that no client has and that no billed period of this client closes. */
    public List<ClientBlockRequest> openRanges(Instant from, Instant to, String client, String project) {
        Function<Activity, Optional<ClientRule>> ownerOf = owners.now();
        List<ClientBlockRequest> open = new ArrayList<>();
        for (Span span : activities.spans(activities.load(from, to), from, to, to)) {
            if (ownerOf.apply(span.activity()).isPresent() || span.activity().isBilled(ClientNames.clean(client), project)) continue;
            ClientBlockRequest last = open.isEmpty() ? null : open.getLast();
            boolean continues = last != null && last.to().equals(span.from());
            if (continues) open.removeLast();
            open.add(new ClientBlockRequest(continues ? last.from() : span.from(), span.to(), client, project));
        }
        return open;
    }

    private static boolean isReplacedBy(ClientRule rule, ClientRule candidate) {
        return rule.keyword().equalsIgnoreCase(candidate.keyword())
            && Objects.requireNonNullElse(rule.app(), "").equalsIgnoreCase(Objects.requireNonNullElse(candidate.app(), ""));
    }

    static Optional<ClientRule> ownerOf(Activity activity, ClientMatcher matcher) {
        return activity.client() != null
            ? Optional.of(new ClientRule(null, activity.client(), activity.project(), null, null, null))
            : activity.ownerBy(matcher);
    }

    private static long sum(Map<?, Long> millis) {
        return millis.values().stream().mapToLong(Long::longValue).sum();
    }

    private static <K> Stream<Map.Entry<K, Long>> largestFirst(Map<K, Long> millis) {
        return millis.entrySet().stream().sorted(Map.Entry.<K, Long>comparingByValue().reversed());
    }
}
