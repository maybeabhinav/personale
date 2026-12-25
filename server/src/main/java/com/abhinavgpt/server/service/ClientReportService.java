package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ActivitySpan;
import com.abhinavgpt.server.dto.AppUsageEntry;
import com.abhinavgpt.server.dto.BlockPreview;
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
import com.abhinavgpt.server.dto.Evidence;
import com.abhinavgpt.server.dto.Evidence.Choice;
import com.abhinavgpt.server.dto.NoInputTime;
import com.abhinavgpt.server.dto.TimeRange;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.ClientRuleRepository;
import com.abhinavgpt.server.repository.EntryBreakRepository;
import com.abhinavgpt.server.repository.NoInputRepository;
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
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.function.BiPredicate;
import java.util.stream.Stream;

@Service
public class ClientReportService {

    private static final int MAX_PREVIEW_RULES = 10;
    private static final int MAX_FOUND = 500;
    private static final int RETURN_DAYS = 14;
    private static final int MIN_RETURNS = 5;
    private static final long MIN_OPEN_MILLIS = 60_000;
    private static final Duration LONGEST_JOINED_GAP = Duration.ofMinutes(1);

    private record Client(String name, String project) {}

    /** The rule or the exact time that gives what is recorded now to a client, if any. The fallback has the client when nothing else gives it to one. */
    record Current(Activity activity, ClientActivity row, ClientActivity fallback, String folder, Evidence evidence, Instant since, Optional<Reason> reason) {}

    private record Unmatched(String app, String bundleId, String domain, String detail, String category, String root, String threadId) {}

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
    private final ClientPlaces places;
    private final NoInputRepository noInput;
    private final YearAhead yearAhead;

    ClientReportService(ActivityTimeService activities, ClientRuleRepository rules, ExclusionService exclusions, ClientOwners owners,
                        EntryBreakRepository entryBreaks, ClientSuggestions suggestions, FolderNames folders,
                        ClientPlaces places, NoInputRepository noInput, YearAhead yearAhead) {
        this.yearAhead = yearAhead;
        this.noInput = noInput;
        this.places = places;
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
        yearAhead.read(ActivityTimeService.dateOf(now, zone, dayStartHour), zone, dayStartHour);
        Owners ownerOf = owners.now();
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
                        activity.detail(), activities.categoryOf(activity), ProjectFolder.rootOf(activity.folder()), activity.threadId());
                    unmatched.merge(row, ms, Long::sum);
                    lastDates.put(row, date);
                    samples.put(row, activity);
                })));

        long unmatchedMillis = sum(unmatched);
        long totalMillis = sum(matched) + unmatchedMillis;
        LocalDate last = lastRecorded(days, to);
        ClientSuggestions.Answers known = suggestions.until(last, days.get(last), zone, now, dayStartHour, ownerOf);
        Map<Object, Integer> openDays = from.equals(to) && unmatchedLimit > 0 && !unmatched.isEmpty()
            ? openDays(to, zone, now, dayStartHour, known, ownerOf) : Map.of();
        return new ClientReportResponse(from.toString(), to.toString(), totalMillis / 1000,
            largestFirst(matched)
                .map(e -> new ClientTime(e.getKey().name(), e.getKey().project(), e.getValue() / 1000,
                    Math.round(e.getValue() * 1000.0 / totalMillis) / 10.0))
                .toList(),
            unmatchedMillis / 1000,
            largestFirst(unmatched).limit(unmatchedLimit)
                .map(e -> new UnmatchedActivity(e.getKey().app(), e.getKey().bundleId(), e.getKey().domain(),
                    e.getKey().detail(), e.getKey().category(), lastDates.get(e.getKey()).toString(), e.getValue() / 1000,
                    folders.of(samples.get(e.getKey()).folder()), known.suggestionFor(samples.get(e.getKey())),
                    openDays.get(sameWork(samples.get(e.getKey()), known)), evidenceFor(samples.get(e.getKey()), known, ownerOf)))
                .toList());
    }

    /** The work that had no client on most of the last days, with the number of these days. */
    private Map<Object, Integer> openDays(LocalDate last, ZoneId zone, Instant now, int dayStartHour, ClientSuggestions.Answers known, Owners ownerOf) {
        Map<Object, Integer> days = new HashMap<>();
        activities.millisPerDay(last.minusDays(RETURN_DAYS - 1), last, zone, now, dayStartHour).values().forEach(day -> {
            Map<Object, Long> open = new HashMap<>();
            day.forEach((activity, millis) -> {
                if (ownerOf.apply(activity).isEmpty()) open.merge(sameWork(activity, known), millis, Long::sum);
            });
            open.forEach((work, millis) -> {
                if (millis >= MIN_OPEN_MILLIS) days.merge(work, 1, Integer::sum);
            });
        });
        days.values().removeIf(count -> count < MIN_RETURNS);
        return days;
    }

    /** What a rule can name: the place that is not shared, then the thread, then the title without its numbers. */
    private static Object sameWork(Activity activity, ClientSuggestions.Answers known) {
        Evidence.Place place = known.placeOf(activity);
        if (place != null && !place.shared()) return ClientMatcher.fold(place.name());
        if (activity.threadId() != null) return List.of(activity.threadId());
        String title = Objects.requireNonNullElse(activity.pageTitle() != null ? activity.pageTitle() : activity.title(), "");
        return Arrays.asList(activity.appName(), activity.domain(), title.replaceAll("\\d+", ""));
    }

    /** For time that has no client yet. */
    private static Evidence evidenceFor(Activity activity, ClientSuggestions.Answers known, Owners ownerOf) {
        return new Evidence(known.placeOf(activity), activity.threadId(), choicesFor(activity, ownerOf));
    }

    private static List<Choice> choicesFor(Activity activity, Owners ownerOf) {
        List<Choice> choices = ownerOf.choices(activity);
        return choices.isEmpty() ? null : choices;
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
                one.lastDate().compareTo(other.lastDate()) > 0 ? one.lastDate() : other.lastDate(), one.billed(), one.seconds() + other.seconds(), one.scope()));
        }
        return rows.values().stream().sorted(Comparator.comparingLong(ClientActivity::seconds).reversed()).limit(limit).toList();
    }

    private List<ClientActivity> largest(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour, int limit,
                                         BiPredicate<Activity, Optional<ClientRule>> wanted) {
        Owners ownerOf = owners.now();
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
                a.project(), a.ruleId(), a.keyword(), lastDates.get(a).toString(), a.billed(), e.getValue() / 1000, a.scope());
        }).toList();
    }

    public List<ClientDay> days(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        Owners ownerOf = owners.now();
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
        Owners ownerOf = owners.now();
        Activity activity = spans.getLast().activity();
        Optional<ClientRule> owner = ownerOf.decided(activity);
        return Optional.of(new Current(activity, rowOf(activity, owner), rowOf(activity, ownerOf.apply(activity)), folders.of(activity.folder()),
            new Evidence(null, activity.threadId(), choicesFor(activity, ownerOf)), sinceWhen(spans, ownerOf), owner.map(Reason::of)));
    }

    private static Instant sinceWhen(List<Span> spans, Owners ownerOf) {
        int first = spans.size() - 1;
        while (first > 0 && continues(spans.get(first - 1), spans.get(first), ownerOf)) first--;
        return spans.get(first).from();
    }

    private static boolean continues(Span last, Span next, Owners ownerOf) {
        return sameRow(last.activity(), next.activity(), ownerOf) && Duration.between(last.to(), next.from()).compareTo(LONGEST_JOINED_GAP) < 0;
    }

    private ClientActivity rowOf(Activity activity, Optional<ClientRule> owner) {
        return new ClientActivity(activity.appName(), activity.bundleId(), activity.domain(), activity.detail(),
            activities.categoryOf(activity), owner.map(ClientRule::client).orElse(null),
            owner.map(ClientRule::project).orElse(null), owner.map(ClientRule::id).orElse(null),
            owner.map(ClientRule::keyword).orElse(null), null,
            owner.filter(rule -> activity.isBilled(rule.client(), rule.project())).isPresent(), 0,
            owner.map(ClientRule::scope).orElse(null));
    }

    private void eachDay(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour, EachActivity each) {
        activities.millisPerDay(from, to, zone, now, dayStartHour)
            .forEach((date, millis) -> millis.forEach((activity, ms) -> each.accept(date, activity, ms)));
    }

    public List<ActivitySpan> log(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        Owners ownerOf = owners.now();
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
        ClientSuggestions.Answers known = suggestions.until(date, dayOf(spans, date, zone, now, dayStartHour), zone, now, dayStartHour, ownerOf);
        List<NoInputRepository.Stored> untouched = noInput.findOverlapping(ActivityTimeService.startOf(date, zone, dayStartHour),
            ActivityTimeService.startOf(date.plusDays(1), zone, dayStartHour));
        activities.points(date, zone, now, dayStartHour).forEach(point -> joined.add(new LogRow(point, 0)));
        List<ActivitySpan> log = joined.stream().map(row -> {
            Span span = row.span();
            Activity a = span.activity();
            long seconds = row.millis() / 1000;
            if (a == null) return new ActivitySpan(time.format(span.from()), span.from(), span.to(), true, null, null, null, null, null, null, null, false, span.sessionId(), seconds, null, null, null, null, null, null, null, null, null);
            Optional<ClientRule> owner = ownerOf.apply(a);
            return new ActivitySpan(time.format(span.from()), span.from(), span.to(), false, a.appName(), a.bundleId(), a.domain(), a.detail(),
                activities.categoryOf(a), owner.map(ClientRule::client).orElse(null), owner.map(ClientRule::project).orElse(null), a.client() != null,
                isOffline(a) ? span.sessionId() : null, seconds, isOffline(a) ? entryOf(span, entries.get(span.sessionId())) : null, null,
                a.isBilled() ? true : null, folders.of(a.folder()), owner.isPresent() ? null : known.suggestionFor(a),
                owner.isPresent() ? new Evidence(null, a.threadId(), null) : evidenceFor(a, known, ownerOf), owner.map(Reason::of).orElse(null),
                span.from().equals(span.to()) ? true : null, partsIn(span, untouched));
        }).toList();
        Stream<ActivitySpan> excluded = exclusions.during(ActivityTimeService.startOf(date, zone, dayStartHour),
                ActivityTimeService.startOf(date.plusDays(1), zone, dayStartHour), now).stream()
            .map(stretch -> new ActivitySpan(time.format(stretch.from()), stretch.from(), stretch.to(), false, null, null, null, stretch.whole().reason(),
                null, null, null, false, null, stretch.seconds(), null,
                new ActivitySpan.Exclusion(true, stretch.whole().id(), stretch.whole().startedAt(), stretch.whole().endedAt()), null, null, null, null, null, null, null));
        return Stream.concat(log.stream(), excluded).sorted(Comparator.comparing(ActivitySpan::from)).toList();
    }

    /** A closed day is known already. The day that is still open would need another read. */
    private Map<Activity, Long> dayOf(List<Span> spans, LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        return ActivityTimeService.startOf(date.plusDays(1), zone, dayStartHour).isAfter(now)
            ? ActivityTimeService.millisPerActivity(spans.stream().filter(span -> span.activity() != null).toList())
            : activities.millisPerDay(date, date, zone, now, dayStartHour).get(date);
    }

    private static List<NoInputTime.Part> partsIn(Span span, List<NoInputRepository.Stored> untouched) {
        return untouched.stream().flatMap(time -> new TimeRange(time.startedAt(), time.endedAt()).shared(new TimeRange(span.from(), span.to())).stream()
            .map(part -> new NoInputTime.Part(time.id(), part.from(), part.to(), time.answer()))).toList();
    }

    private static ActivitySpan.Entry entryOf(Span span, EntryBreakRepository.Entry entry) {
        return entry == null ? new ActivitySpan.Entry(span.sessionId(), span.from(), span.to(), null)
            : new ActivitySpan.Entry(entry.id(), entry.from(), entry.to(), entry.fromBreak() ? true : null);
    }

    private static boolean isOffline(Activity activity) {
        return BreakService.OFFLINE_ID.equals(activity.bundleId());
    }

    /** Windows with the same title can work in different folders and at different addresses. */
    private static boolean sameRow(Activity a, Activity b, Owners ownerOf) {
        if (a == null || b == null) return false;
        return Objects.equals(a.bundleId(), b.bundleId()) && Objects.equals(a.appName(), b.appName())
            && Objects.equals(a.detail(), b.detail()) && Objects.equals(a.client(), b.client()) && Objects.equals(a.project(), b.project())
            && a.isBilled() == b.isBilled() && !isOffline(a) && ProjectFolder.isSame(a.folder(), b.folder())
            && Objects.equals(a.threadId(), b.threadId()) && ownerOf.agree(a, b);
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
        Owners before = owners.now();
        Map<Activity, Long> millis = new HashMap<>();
        Map<Activity, Set<LocalDate>> dates = new HashMap<>();
        int shift = Math.clamp(request.dayStartHour(), 0, 23);
        eachDay(request.from(), request.to(), zone, now, shift, (date, activity, ms) -> {
            millis.merge(activity, ms, Long::sum);
            dates.computeIfAbsent(activity, key -> new HashSet<>()).add(date);
        });
        return request.rules().stream().map(rule -> preview(rule, request.replaces(), saved, millis, dates, before,
            ClientRule.PROJECT.equals(rule.scope()) ? places.shared(rule.keyword(), request.to(), zone, now, shift) : null)).toList();
    }

    private ClientRulePreview preview(ClientRuleRequest request, Long replaces, List<ClientRule> saved, Map<Activity, Long> millis,
                                      Map<Activity, Set<LocalDate>> dates, Owners before, ClientRulePreview.Shared shared) {
        String scope = saved.stream().filter(rule -> rule.id().equals(replaces)).findFirst().map(rule -> ClientRuleService.scopeAfter(rule, request)).orElse(request.scope());
        ClientRule wanted = new ClientRule(Long.MAX_VALUE, ClientNames.clean(request.client()), request.project(),
            request.keyword().strip(), ClientRule.isForWords(scope) ? request.app() : null, null, scope, null);
        ClientRuleService.check(wanted);
        Optional<ClientRule> refused = ClientRuleService.refusedBy(wanted, saved, replaces);
        Optional<ClientRule> covered = replaces == null && refused.isEmpty() ? ClientRuleService.coveredBy(wanted, saved) : Optional.empty();
        ClientRule candidate = covered.orElse(wanted);
        Owners after = covered.isPresent() ? before : owners.by(Stream.concat(
            saved.stream().filter(rule -> !ClientRuleService.isSame(rule, wanted) && !rule.id().equals(replaces)), Stream.of(wanted)).toList());
        long gained = 0;
        long matched = 0;
        long lost = 0;
        long tied = 0;
        Map<String, Long> moved = new HashMap<>();
        Set<LocalDate> days = new HashSet<>();
        Map<String, Long> folderTimes = new HashMap<>();
        Set<Choice> rivals = new LinkedHashSet<>();
        for (var entry : millis.entrySet()) {
            Activity activity = entry.getKey();
            if (activity.client() != null) continue;
            Optional<ClientRule> owner = before.decided(activity);
            Optional<ClientRule> next = after.decided(activity);
            if (owner.isPresent() && next.isEmpty()) lost += entry.getValue();
            List<Choice> choices = after.choices(activity);
            if (choices.stream().anyMatch(choice -> choice.ruleId().equals(candidate.id()))) {
                tied += entry.getValue();
                choices.stream().filter(choice -> !choice.ruleId().equals(candidate.id())).forEach(rivals::add);
            }
            if (next.filter(rule -> candidate.id().equals(rule.id())).isEmpty()) continue;
            matched += entry.getValue();
            days.addAll(dates.get(activity));
            if (activity.folder() != null) folderTimes.merge(folders.of(activity.folder()), entry.getValue(), Long::sum);
            boolean isSameClient = owner.isPresent() && owner.get().client().equalsIgnoreCase(candidate.client());
            if (isSameClient && Objects.equals(owner.get().project(), next.get().project())) continue;
            gained += entry.getValue();
            if (!isSameClient) owner.ifPresent(rule -> moved.merge(rule.client(), entry.getValue(), Long::sum));
        }
        return new ClientRulePreview(request.keyword(), gained / 1000, sum(moved) / 1000,
            largestFirst(moved).map(Map.Entry::getKey).toList(), matched / 1000, lost / 1000, days.size(),
            largestFirst(folderTimes).map(Map.Entry::getKey).toList(),
            rivals.isEmpty() ? null : new ClientRulePreview.Tie(tied / 1000, List.copyOf(rivals)), shared,
            refused.map(Owners::choiceOf).orElse(null));
    }

    /** What another client has in this range now, by a rule, a project, a thread or an exact time. */
    public BlockPreview previewBlock(ClientBlockRequest request) {
        ClientBlockService.check(request);
        Owners ownerOf = owners.now();
        long millis = 0;
        List<BlockPreview.Conflict> conflicts = new ArrayList<>();
        for (Span span : activities.spans(activities.load(request.from(), request.to()), request.from(), request.to(), request.to())) {
            millis += Duration.between(span.from(), span.to()).toMillis();
            Optional<ClientRule> owner = request.client() == null ? Optional.empty()
                : ownerOf.decided(span.activity()).filter(rule -> !rule.client().equalsIgnoreCase(ClientNames.clean(request.client())));
            if (owner.isPresent()) addConflict(conflicts, span, owner.get());
        }
        return new BlockPreview(millis / 1000, conflicts, without(conflicts, request));
    }

    private static void addConflict(List<BlockPreview.Conflict> conflicts, Span span, ClientRule owner) {
        BlockPreview.Conflict last = conflicts.isEmpty() ? null : conflicts.getLast();
        Reason reason = Reason.of(owner);
        boolean continues = last != null && last.to().equals(span.from()) && last.client().equals(owner.client())
            && Objects.equals(last.project(), owner.project()) && last.reason().equals(reason);
        if (continues) conflicts.removeLast();
        Instant from = continues ? last.from() : span.from();
        conflicts.add(new BlockPreview.Conflict(from, span.to(), owner.client(), owner.project(), continues ? last.app() : span.activity().appName(),
            continues ? last.detail() : span.activity().detail(), Duration.between(from, span.to()).toSeconds(), reason));
    }

    private static List<ClientBlockRequest> without(List<BlockPreview.Conflict> conflicts, ClientBlockRequest whole) {
        List<ClientBlockRequest> parts = new ArrayList<>();
        Instant at = whole.from();
        for (BlockPreview.Conflict conflict : conflicts) {
            if (at.isBefore(conflict.from())) parts.add(new ClientBlockRequest(at, conflict.from(), whole.client(), whole.project()));
            at = conflict.to();
        }
        if (at.isBefore(whole.to())) parts.add(new ClientBlockRequest(at, whole.to(), whole.client(), whole.project()));
        return parts;
    }

    /** The parts of a time that no client has and that no billed period of this client closes. */
    public List<ClientBlockRequest> openRanges(Instant from, Instant to, String client, String project) {
        Owners ownerOf = owners.now();
        List<ClientBlockRequest> open = new ArrayList<>();
        for (Span span : activities.spans(activities.load(from, to), from, to, to)) {
            if (ownerOf.decided(span.activity()).isPresent() || span.activity().isBilled(ClientNames.clean(client), project)) continue;
            ClientBlockRequest last = open.isEmpty() ? null : open.getLast();
            boolean continues = last != null && last.to().equals(span.from());
            if (continues) open.removeLast();
            open.add(new ClientBlockRequest(continues ? last.from() : span.from(), span.to(), client, project));
        }
        return open;
    }

    private static long sum(Map<?, Long> millis) {
        return millis.values().stream().mapToLong(Long::longValue).sum();
    }

    private static <K> Stream<Map.Entry<K, Long>> largestFirst(Map<K, Long> millis) {
        return millis.entrySet().stream().sorted(Map.Entry.<K, Long>comparingByValue().reversed());
    }
}
