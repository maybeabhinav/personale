package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.Suggestion;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.ClientProfileRepository;
import com.abhinavgpt.server.service.ActivityTimeService.Activity;
import org.springframework.stereotype.Component;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.Function;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import java.util.stream.Stream;

/** Which client got the same kind of work in the last weeks, by the exact assignments and rules of now. */
@Component
class ClientSuggestions {

    private static final int DAYS = 60;
    private static final int MAX_KNOWN = 8;
    private static final int MIN_WORD = 4;
    private static final int MIN_DAYS_IF_GENERAL = 2;
    private static final long MIN_MILLIS = 15 * 60 * 1000;
    private static final Pattern BETWEEN_WORDS = Pattern.compile("[^\\p{L}\\p{N}]+");
    private static final Pattern NUMBER = Pattern.compile("\\d+");

    private enum Kind {
        REPOSITORY, FOLDER, TITLE, WORD, SITE;

        /** A general folder like ~/Downloads and a single word can fit several clients. */
        boolean isGeneral() {
            return this == FOLDER || this == WORD;
        }
    }

    private record Key(Kind kind, String app, String value) {
        String why() {
            return kind.name().toLowerCase(Locale.ROOT) + " " + value;
        }
    }

    private record Owner(String client, String project) {}

    private record Window(LocalDate last, ZoneId zone, int dayStartHour) {}

    private static final class Time {
        private long millis;
        /** One bit per day, because the window is shorter than 64 days. */
        private long days;

        void add(long moreDays, long moreMillis) {
            days |= moreDays;
            millis += moreMillis;
        }
    }

    private record Evidence(Map<Key, Map<Optional<Owner>, Time>> found) {
        Evidence() {
            this(new HashMap<>());
        }

        void add(LocalDate day, Map<Activity, Long> activities, Function<Activity, Optional<ClientRule>> ownerOf) {
            long bit = 1L << day.toEpochDay() % 64;
            activities.forEach((activity, millis) -> {
                Optional<Owner> owner = ownerOf.apply(activity).map(rule -> new Owner(rule.client(), rule.project()));
                keysOf(activity).forEach(key -> found.computeIfAbsent(key, k -> new HashMap<>())
                    .computeIfAbsent(owner, o -> new Time()).add(bit, millis));
            });
        }
    }

    /** The evidence of the days before stays while the days and the rules are the same objects, and the answers while the last day is it too. */
    private record Known(List<Map<Activity, Long>> days, Function<Activity, Optional<ClientRule>> ownerOf, Evidence before,
                         Map<Activity, Long> lastDay, Evidence last, Map<Activity, Optional<Suggestion>> answers) {
        boolean isFor(List<Map<Activity, Long>> wanted, Function<Activity, Optional<ClientRule>> owners) {
            if (ownerOf != owners || days.size() != wanted.size()) return false;
            for (int i = 0; i < days.size(); i++) if (days.get(i) != wanted.get(i)) return false;
            return true;
        }

        Optional<Suggestion> of(Activity activity) {
            return answers.computeIfAbsent(activity, key -> suggest(key, List.of(before, last)));
        }
    }

    private final ActivityTimeService activities;
    private final ClientProfileRepository profiles;
    private final FolderNames folders;
    private final Map<Window, Known> known = new ConcurrentHashMap<>();

    ClientSuggestions(ActivityTimeService activities, ClientProfileRepository profiles, FolderNames folders) {
        this.folders = folders;
        this.activities = activities;
        this.profiles = profiles;
    }

    /** Looks at the given last day and the weeks before it. It reads them only when somebody asks for a suggestion. */
    Function<Activity, Suggestion> until(LocalDate last, Map<Activity, Long> lastDay, ZoneId zone, Instant now, int dayStartHour,
                                         Function<Activity, Optional<ClientRule>> ownerOf) {
        return new Function<>() {
            private Known evidence;
            private Set<String> archived;

            @Override
            public Suggestion apply(Activity activity) {
                if (evidence == null) {
                    evidence = evidence(new Window(last, zone, dayStartHour), lastDay, now, ownerOf);
                    archived = profiles.findArchived();
                }
                return evidence.of(activity).filter(found -> !activity.isBilled(found.client(), found.project()) && !archived.contains(found.client()))
                    .map(found -> activity.folder() == null ? found : withName(found, activity.folder())).orElse(null);
            }
        };
    }

    private Suggestion withName(Suggestion found, ProjectFolder folder) {
        String why = (folder.repository() == null ? "folder " : "repo ") + folders.of(folder);
        return new Suggestion(found.client(), found.project(), why, found.days(), found.seconds());
    }

    private Known evidence(Window window, Map<Activity, Long> lastDay, Instant now, Function<Activity, Optional<ClientRule>> ownerOf) {
        Map<LocalDate, Map<Activity, Long>> days = activities.millisPerDay(window.last().minusDays(DAYS - 1), window.last().minusDays(1),
            window.zone(), now, window.dayStartHour());
        List<Map<Activity, Long>> earlier = List.copyOf(days.values());
        Known saved = known.get(window);
        boolean isSame = saved != null && saved.isFor(earlier, ownerOf);
        if (isSame && saved.lastDay() == lastDay) return saved;
        Evidence before = isSame ? saved.before() : new Evidence();
        if (!isSame) days.forEach((day, recorded) -> before.add(day, recorded, ownerOf));
        Evidence last = new Evidence();
        last.add(window.last(), lastDay, ownerOf);
        Known fresh = new Known(earlier, ownerOf, before, lastDay, last, new ConcurrentHashMap<>());
        if (known.size() >= MAX_KNOWN) known.clear();
        known.put(window, fresh);
        return fresh;
    }

    /** The first kind of evidence that names a client decides. Two words that name two clients decide nothing. */
    private static Optional<Suggestion> suggest(Activity activity, List<Evidence> evidence) {
        Map<Kind, List<Suggestion>> found = keysOf(activity).stream().collect(Collectors.groupingBy(Key::kind,
            Collectors.flatMapping(key -> clientOf(key, evidence).stream(), Collectors.toList())));
        List<Suggestion> best = Stream.of(Kind.values()).map(kind -> found.getOrDefault(kind, List.of())).filter(list -> !list.isEmpty())
            .findFirst().orElse(List.of());
        return best.stream().map(Suggestion::client).distinct().count() == 1
            ? best.stream().max((a, b) -> Long.compare(a.seconds(), b.seconds())) : Optional.empty();
    }

    /** One client must have nine tenths of the time that has a client, and half of all time. */
    private static Optional<Suggestion> clientOf(Key key, List<Evidence> evidence) {
        Map<Optional<Owner>, Time> times = new HashMap<>();
        evidence.forEach(part -> part.found().getOrDefault(key, Map.of())
            .forEach((owner, time) -> times.computeIfAbsent(owner, o -> new Time()).add(time.days, time.millis)));
        long all = times.values().stream().mapToLong(time -> time.millis).sum();
        long open = times.getOrDefault(Optional.<Owner>empty(), new Time()).millis;
        Map<String, Time> clients = new HashMap<>();
        times.forEach((owner, time) -> owner.ifPresent(o -> clients.computeIfAbsent(o.client(), c -> new Time()).add(time.days, time.millis)));
        return clients.entrySet().stream()
            .filter(client -> client.getValue().millis >= MIN_MILLIS && isMost(client.getValue().millis, all - open) && client.getValue().millis * 2 >= all)
            .filter(client -> !key.kind().isGeneral() || Long.bitCount(client.getValue().days) >= MIN_DAYS_IF_GENERAL)
            .findFirst().map(client -> {
                String project = times.entrySet().stream().filter(time -> time.getKey().filter(o -> o.client().equals(client.getKey())).isPresent()
                    && isMost(time.getValue().millis, client.getValue().millis)).findFirst().flatMap(Map.Entry::getKey).map(Owner::project).orElse(null);
                return new Suggestion(client.getKey(), project, key.why(), Long.bitCount(client.getValue().days), client.getValue().millis / 1000);
            });
    }

    private static boolean isMost(long part, long whole) {
        return part * 10 >= whole * 9;
    }

    /** A known folder says more than the title of its window, which is often only the name of the shell. */
    private static List<Key> keysOf(Activity activity) {
        ProjectFolder folder = activity.folder();
        if (folder != null) return List.of(new Key(folder.repository() == null ? Kind.FOLDER : Kind.REPOSITORY, null, folder.root()));
        List<Key> keys = new ArrayList<>();
        String app = Objects.requireNonNullElse(activity.appName(), "");
        String title = Objects.requireNonNullElse(activity.pageTitle() != null ? activity.pageTitle() : activity.title(), "").strip();
        if (!title.isEmpty()) keys.add(new Key(Kind.TITLE, app, title));
        Set<String> appWords = wordsOf(app);
        wordsOf(title).stream().filter(word -> !appWords.contains(word)).forEach(word -> keys.add(new Key(Kind.WORD, null, word)));
        String site = activity.domain() != null ? activity.domain() : CategoryResolver.isWebApp(activity.bundleId()) ? app : null;
        if (site != null) keys.add(new Key(Kind.SITE, null, site));
        return keys;
    }

    private static Set<String> wordsOf(String text) {
        return BETWEEN_WORDS.splitAsStream(text.toLowerCase(Locale.ROOT))
            .filter(word -> word.length() >= MIN_WORD && !NUMBER.matcher(word).matches()).collect(Collectors.toSet());
    }
}
