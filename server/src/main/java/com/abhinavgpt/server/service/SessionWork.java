package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.FocusSessionEntry;
import com.abhinavgpt.server.dto.SessionAbout;
import com.abhinavgpt.server.dto.SessionAbout.Work;
import com.abhinavgpt.server.dto.SessionAppBreakdown;
import com.abhinavgpt.server.dto.TimeRange;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.service.ActivityTimeService.Activity;
import com.abhinavgpt.server.service.ActivityTimeService.Span;
import org.springframework.stereotype.Service;

import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.function.Function;
import java.util.regex.Pattern;
import java.util.stream.Stream;

/** Says what each session was about, by the rules of now, and how long each site was in front. */
@Service
public class SessionWork {

    /** A path, the prompt of a shell, or a single word without a separator, like the name of a program. */
    private static final Pattern SAYS_NOTHING = Pattern.compile("(?s)[~/].*|[\\w.-]+@[\\w.-]+(:.*)?|-?[^\\s/._:\\\\-]*|\\P{L}*");

    private static final int MAX_DOMAINS = 8;

    private final ActivityTimeService activities;
    private final ClientOwners owners;
    private final FolderNames folders;
    private final CategoryResolver categories;

    SessionWork(ActivityTimeService activities, ClientOwners owners, FolderNames folders, CategoryResolver categories) {
        this.categories = categories;
        this.activities = activities;
        this.owners = owners;
        this.folders = folders;
    }

    public List<SessionAbout> name(List<FocusSessionEntry> sessions, LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        if (sessions.isEmpty()) return List.of();
        Owners ownerOf = owners.now();
        List<Span> spans = activities.spansPerDay(List.of(date), zone, now, dayStartHour).get(date);
        return sessions.stream().map(session -> {
            Map<Activity, Long> millis = millisIn(session, spans);
            return new SessionAbout(session.withTopDomains(domainsIn(millis)), workIn(millis, ownerOf));
        }).toList();
    }

    private static Map<Activity, Long> millisIn(FocusSessionEntry session, List<Span> spans) {
        TimeRange time = new TimeRange(session.startedAt(), session.endedAt());
        Map<Activity, Long> millis = new LinkedHashMap<>();
        for (Span span : spans) {
            if (!span.from().isBefore(time.to())) break;
            if (span.activity() != null && span.to().isAfter(time.from())) time.shared(new TimeRange(span.from(), span.to()))
                .ifPresent(part -> millis.merge(span.activity(), Duration.between(part.from(), part.to()).toMillis(), Long::sum));
        }
        return millis;
    }

    private List<SessionAppBreakdown.DomainTime> domainsIn(Map<Activity, Long> millis) {
        return largestFirst(millis, activity -> Optional.ofNullable(activity.domain())).limit(MAX_DOMAINS)
            .map(domain -> new SessionAppBreakdown.DomainTime(domain.getKey(), categories.categoryForDomain(domain.getKey()), domain.getValue() / 1000)).toList();
    }

    /** Unassigned time is an owner like a client. */
    private Work workIn(Map<Activity, Long> millis, Owners ownerOf) {
        if (millis.isEmpty()) return null;
        Map<Activity, Long> ofClient = longestPart(millis, activity -> ownerOf.apply(activity).map(ClientRule::client));
        Map<Activity, Long> own = longestPart(ofClient, activity -> ownerOf.apply(activity).map(ClientRule::project));
        return ownerOf.apply(own.keySet().iterator().next()).map(owner -> work(owner.client(), owner.project(), null, titleIn(own)))
            .orElseGet(() -> openWorkIn(own));
    }

    private Work openWorkIn(Map<Activity, Long> millis) {
        Optional<String> name = longest(millis, this::nameOf);
        if (name.isEmpty()) return longest(millis, Optional::of).map(app -> new Work(null, null, null, app.appName(), app.bundleId(), app.domain(), null)).orElseThrow();
        Map<Activity, Long> named = partOf(millis, this::nameOf, name);
        return work(null, null, placeOf(named.keySet().iterator().next()), titleIn(named));
    }

    private static Work work(String client, String project, String place, Optional<Activity> title) {
        return new Work(client, project, place, title.map(Activity::appName).orElse(null), title.map(Activity::bundleId).orElse(null),
            title.map(Activity::domain).orElse(null), title.map(Activity::detail).orElse(null));
    }

    private static Optional<Activity> titleIn(Map<Activity, Long> millis) {
        return longest(millis, activity -> Optional.of(activity).filter(SessionWork::saysSomething));
    }

    /** The folder or project, else the title. Empty when neither tells the work. */
    private Optional<String> nameOf(Activity activity) {
        return Optional.ofNullable(placeOf(activity)).or(() -> Optional.of(activity).filter(SessionWork::saysSomething).map(Activity::detail));
    }

    private String placeOf(Activity activity) {
        ProjectFolder folder = activity.folder();
        if (folder == null) return activity.threadProject();
        return folder.repository() == null && ProjectFolder.isCommon(ClientMatcher.fold(folder.root())) ? null : folders.of(folder);
    }

    private static boolean saysSomething(Activity activity) {
        String title = activity.pageTitle() != null ? activity.pageTitle() : activity.title();
        return title != null && !title.strip().equalsIgnoreCase(activity.appName()) && !title.strip().equalsIgnoreCase(activity.bundleId())
            && !ShortPauseService.TITLE.equals(title) && !SAYS_NOTHING.matcher(title.strip()).matches();
    }

    private static <T> Map<Activity, Long> longestPart(Map<Activity, Long> millis, Function<Activity, T> group) {
        return partOf(millis, group, longest(millis, activity -> Optional.of(group.apply(activity))).orElseThrow());
    }

    private static <T> Map<Activity, Long> partOf(Map<Activity, Long> millis, Function<Activity, T> group, T wanted) {
        Map<Activity, Long> part = new LinkedHashMap<>(millis);
        part.keySet().removeIf(activity -> !group.apply(activity).equals(wanted));
        return part;
    }

    /** The first in the session when two are equal. */
    private static <T> Optional<T> longest(Map<Activity, Long> millis, Function<Activity, Optional<T>> group) {
        return largestFirst(millis, group).findFirst().map(Map.Entry::getKey);
    }

    private static <T> Stream<Map.Entry<T, Long>> largestFirst(Map<Activity, Long> millis, Function<Activity, Optional<T>> group) {
        Map<T, Long> sums = new LinkedHashMap<>();
        millis.forEach((activity, time) -> group.apply(activity).ifPresent(key -> sums.merge(key, time, Long::sum)));
        return sums.entrySet().stream().sorted(Map.Entry.<T, Long>comparingByValue().reversed());
    }
}
