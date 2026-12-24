package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.Evidence.Place;
import com.abhinavgpt.server.dto.Suggestion;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.ClientPlaceRepository;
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
import java.util.function.Supplier;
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
    private static final Pattern LINE_BREAKS = Pattern.compile("\\R+");

    private enum Kind {
        REPOSITORY, FOLDER, THREAD, TITLE, ALMOST, PROJECT, WORD, SITE;

        /** A general folder like ~/Downloads, a project and a single word can fit several clients. */
        boolean isGeneral() {
            return this == FOLDER || this == PROJECT || this == WORD;
        }

        boolean isPlace() {
            return this == REPOSITORY || this == FOLDER || this == PROJECT;
        }
    }

    /** What a title says inside a shared folder counts only for that folder. */
    private record Key(Kind kind, String app, String folder, String value) {
        Key(Kind kind, String app, String value) {
            this(kind, app, null, value);
        }

        String why() {
            return kind == Kind.THREAD ? "same thread" : kind.name().toLowerCase(Locale.ROOT) + " " + LINE_BREAKS.matcher(value).replaceAll(" ");
        }

        boolean isGeneral() {
            return kind.isGeneral() || folder != null;
        }

        /** The folded name is this project, or the end of the path of this folder. */
        boolean isAt(String place) {
            return kind == Kind.PROJECT ? value.equals(place) : kind.isPlace() && ("/" + ClientMatcher.fold(value)).endsWith("/" + place);
        }
    }

    private record Owner(String client, String project) {}

    private record Window(LocalDate last, ZoneId zone, int dayStartHour) {}

    private static final class Time {
        private long millis;
        /** One bit per day, because the window is shorter than 64 days. */
        private long days;
        private String title;
        private boolean hasSeveralTitles;

        void add(long moreDays, long moreMillis, String oneTitle) {
            days |= moreDays;
            millis += moreMillis;
            hasSeveralTitles |= title != null && !title.equals(oneTitle);
            title = oneTitle;
        }

        void add(Time other) {
            hasSeveralTitles |= other.hasSeveralTitles;
            add(other.days, other.millis, other.title);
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
                String title = NUMBER.matcher(titleOf(activity)).replaceAll("");
                keysOf(activity).forEach(key -> found.computeIfAbsent(key, k -> new HashMap<>())
                    .computeIfAbsent(owner, o -> new Time()).add(bit, millis, title));
            });
        }
    }

    /** The evidence of the days before stays while the days and the rules are the same objects, and the answers while the last day is it too. */
    private record Known(List<Map<Activity, Long>> days, Owners ownerOf, Evidence before, Map<Activity, Long> lastDay, Evidence last,
                         Map<String, Boolean> marks, FolderNames folders, Map<Activity, Optional<Suggestion>> answers, Map<String, Map<String, Long>> places) {
        boolean isFor(List<Map<Activity, Long>> wanted, Owners owners) {
            if (ownerOf != owners || days.size() != wanted.size()) return false;
            for (int i = 0; i < days.size(); i++) if (days.get(i) != wanted.get(i)) return false;
            return true;
        }

        Optional<Suggestion> of(Activity activity) {
            return answers.computeIfAbsent(activity, this::suggest);
        }

        /** The first kind of evidence that names a client decides. Two words that name two clients decide nothing. */
        private Optional<Suggestion> suggest(Activity activity) {
            if (!ownerOf.choices(activity).isEmpty()) return Optional.empty();
            Set<String> project = activity.threadProject() == null ? Set.of() : wordsOf(activity.threadProject());
            Map<Kind, List<Suggestion>> found = keysFor(activity).stream()
                .filter(key -> key.kind().isPlace() ? !isMarked(key) : key.kind() != Kind.WORD || !project.contains(key.value()))
                .collect(Collectors.groupingBy(Key::kind,
                    Collectors.flatMapping(key -> clientOf(key, List.of(before, last)).stream(), Collectors.toList())));
            found.put(Kind.ALMOST, ownerOf.almost(activity).stream()
                .map(rule -> new Suggestion(rule.client(), rule.project(), "almost “" + rule.keyword() + "”", 0, 0)).toList());
            List<Suggestion> best = Stream.of(Kind.values()).map(kind -> found.getOrDefault(kind, List.of())).filter(list -> !list.isEmpty())
                .findFirst().orElse(List.of());
            return best.stream().map(Suggestion::client).distinct().count() == 1
                ? best.stream().max((a, b) -> Long.compare(a.seconds(), b.seconds())) : Optional.empty();
        }

        /** A known folder says more than the title of its window, which is often only the name of the shell. A shared folder says nothing alone. */
        private List<Key> keysFor(Activity activity) {
            List<Key> keys = keysOf(activity);
            return activity.folder() == null || sharedBecause(ClientMatcher.fold(folders.of(activity.folder()))) != null ? keys : keys.subList(0, 1);
        }

        /** Null when the place is not shared. The word of the owner decides, then a name like `work`, then the clients that got its time. */
        String sharedBecause(String place) {
            Boolean mark = marks.get(place);
            if (mark != null) return mark ? "owner" : null;
            if (ProjectFolder.isCommon(place)) return "name";
            Map<String, Long> clients = clientsOf(place);
            long all = clients.values().stream().mapToLong(Long::longValue).sum();
            return clients.values().stream().allMatch(millis -> !isMost(millis, all)) && all > 0 ? "clients" : null;
        }

        private boolean isMarked(Key key) {
            if (key.kind() == Kind.PROJECT && !marks.containsKey(key.value())) return ProjectFolder.isCommon(key.value());
            return marks.entrySet().stream().anyMatch(mark -> mark.getValue() && key.isAt(mark.getKey()));
        }

        Map<String, Long> clientsOf(String place) {
            return places.computeIfAbsent(place, name -> {
                Map<String, Long> clients = new HashMap<>();
                for (Evidence part : List.of(before, last)) {
                    part.found().forEach((key, times) -> {
                        if (key.isAt(name)) times.forEach((owner, time) -> owner.ifPresent(o -> clients.merge(o.client(), time.millis, Long::sum)));
                    });
                }
                return clients;
            });
        }
    }

    private final ActivityTimeService activities;
    private final ClientProfileRepository profiles;
    private final FolderNames folders;
    private final ClientPlaceRepository places;
    private final Map<Window, Known> known = new ConcurrentHashMap<>();

    ClientSuggestions(ActivityTimeService activities, ClientProfileRepository profiles, FolderNames folders, ClientPlaceRepository places) {
        this.places = places;
        this.folders = folders;
        this.activities = activities;
        this.profiles = profiles;
    }

    /** What the recorded work up to a day says. It is read only when somebody asks. */
    final class Answers {
        private final Supplier<Known> read;
        private Known known;
        private Set<String> archived;

        private Answers(Supplier<Known> read) {
            this.read = read;
        }

        private Known known() {
            if (known == null) known = read.get();
            return known;
        }

        Suggestion suggestionFor(Activity activity) {
            if (archived == null) archived = profiles.findArchived();
            return known().of(activity).filter(found -> !activity.isBilled(found.client(), found.project()) && !archived.contains(found.client()))
                .map(found -> activity.folder() != null && found.why().equals(keysOf(activity).getFirst().why()) ? withName(found, activity.folder()) : found)
                .orElse(null);
        }

        /** Null for an activity without a project and a folder. */
        String nameOf(Activity activity) {
            return activity.folder() != null ? folders.of(activity.folder()) : activity.threadProject();
        }

        Place placeOf(Activity activity) {
            String name = nameOf(activity);
            return name == null ? null : new Place(name, sharedBecause(ClientMatcher.fold(name)) != null);
        }

        String sharedBecause(String place) {
            return known().sharedBecause(place);
        }

        List<String> clientsOf(String place) {
            return known().clientsOf(place).entrySet().stream().sorted(Map.Entry.<String, Long>comparingByValue().reversed()).map(Map.Entry::getKey).toList();
        }
    }

    Answers until(LocalDate last, Map<Activity, Long> lastDay, ZoneId zone, Instant now, int dayStartHour, Owners ownerOf) {
        return new Answers(() -> evidence(new Window(last, zone, dayStartHour), lastDay, now, ownerOf));
    }

    Answers until(LocalDate last, ZoneId zone, Instant now, int dayStartHour, Owners ownerOf) {
        return new Answers(() -> evidence(new Window(last, zone, dayStartHour),
            activities.millisPerDay(last, last, zone, now, dayStartHour).get(last), now, ownerOf));
    }

    private Suggestion withName(Suggestion found, ProjectFolder folder) {
        String why = (folder.repository() == null ? "folder " : "repo ") + folders.of(folder);
        return new Suggestion(found.client(), found.project(), why, found.days(), found.seconds());
    }

    private Known evidence(Window window, Map<Activity, Long> lastDay, Instant now, Owners ownerOf) {
        Map<String, Boolean> marks = places.findShared();
        Map<LocalDate, Map<Activity, Long>> days = activities.millisPerDay(window.last().minusDays(DAYS - 1), window.last().minusDays(1),
            window.zone(), now, window.dayStartHour());
        List<Map<Activity, Long>> earlier = List.copyOf(days.values());
        Known saved = known.get(window);
        boolean isSame = saved != null && saved.isFor(earlier, ownerOf);
        if (isSame && saved.lastDay() == lastDay && saved.marks().equals(marks)) return saved;
        Evidence before = isSame ? saved.before() : new Evidence();
        if (!isSame) days.forEach((day, recorded) -> before.add(day, recorded, ownerOf));
        Evidence last = new Evidence();
        last.add(window.last(), lastDay, ownerOf);
        Known fresh = new Known(earlier, ownerOf, before, lastDay, last, marks, folders, new ConcurrentHashMap<>(), new ConcurrentHashMap<>());
        if (known.size() >= MAX_KNOWN) known.clear();
        known.put(window, fresh);
        return fresh;
    }

    /** One client must have nine tenths of the time that has a client, and half of all time. A word that comes from one title says no more than the title. */
    private static Optional<Suggestion> clientOf(Key key, List<Evidence> evidence) {
        Map<Optional<Owner>, Time> times = new HashMap<>();
        evidence.forEach(part -> part.found().getOrDefault(key, Map.of())
            .forEach((owner, time) -> times.computeIfAbsent(owner, o -> new Time()).add(time)));
        long all = times.values().stream().mapToLong(time -> time.millis).sum();
        long open = times.getOrDefault(Optional.<Owner>empty(), new Time()).millis;
        Map<String, Time> clients = new HashMap<>();
        times.forEach((owner, time) -> owner.ifPresent(o -> clients.computeIfAbsent(o.client(), c -> new Time()).add(time)));
        return clients.entrySet().stream()
            .filter(client -> client.getValue().millis >= MIN_MILLIS && isMost(client.getValue().millis, all - open) && client.getValue().millis * 2 >= all)
            .filter(client -> !key.isGeneral() || Long.bitCount(client.getValue().days) >= MIN_DAYS_IF_GENERAL)
            .filter(client -> key.kind() != Kind.WORD || client.getValue().hasSeveralTitles)
            .findFirst().map(client -> {
                String project = times.entrySet().stream().filter(time -> time.getKey().filter(o -> o.client().equals(client.getKey())).isPresent()
                    && isMost(time.getValue().millis, client.getValue().millis)).findFirst().flatMap(Map.Entry::getKey).map(Owner::project).orElse(null);
                return new Suggestion(client.getKey(), project, key.why(), Long.bitCount(client.getValue().days), client.getValue().millis / 1000);
            });
    }

    private static boolean isMost(long part, long whole) {
        return part * 10 >= whole * 9;
    }

    private static List<Key> keysOf(Activity activity) {
        if (activity.folder() != null) return keysIn(activity.folder(), activity);
        List<Key> keys = new ArrayList<>();
        String app = Objects.requireNonNullElse(activity.appName(), "");
        String title = titleOf(activity);
        if (activity.threadId() != null) keys.add(new Key(Kind.THREAD, null, activity.threadId()));
        if (!title.isEmpty()) keys.add(new Key(Kind.TITLE, app, title));
        Set<String> appWords = wordsOf(app);
        String project = activity.threadProject();
        if (project != null) keys.add(new Key(Kind.PROJECT, null, ClientMatcher.fold(project)));
        wordsOf(title).stream().filter(word -> !appWords.contains(word)).forEach(word -> keys.add(new Key(Kind.WORD, null, word)));
        String site = activity.domain() != null ? activity.domain() : CategoryResolver.isWebApp(activity.bundleId()) ? app : null;
        if (site != null) keys.add(new Key(Kind.SITE, null, site));
        return keys;
    }

    /** The place is the first evidence. A title that repeats only the path adds nothing. */
    private static List<Key> keysIn(ProjectFolder folder, Activity activity) {
        List<Key> keys = new ArrayList<>(List.of(new Key(folder.repository() == null ? Kind.FOLDER : Kind.REPOSITORY, null, folder.root())));
        if (activity.threadId() != null) keys.add(new Key(Kind.THREAD, null, activity.threadId()));
        String title = titleOf(activity);
        Set<String> words = wordsOf(title);
        words.removeAll(wordsOf(folder.path() + " " + activity.appName()));
        if (words.isEmpty()) return keys;
        keys.add(new Key(Kind.TITLE, activity.appName(), folder.root(), title));
        words.forEach(word -> keys.add(new Key(Kind.WORD, null, folder.root(), word)));
        return keys;
    }

    private static String titleOf(Activity activity) {
        return Objects.requireNonNullElse(activity.pageTitle() != null ? activity.pageTitle() : activity.title(), "").strip();
    }

    private static Set<String> wordsOf(String text) {
        return BETWEEN_WORDS.splitAsStream(text.toLowerCase(Locale.ROOT))
            .filter(word -> word.length() >= MIN_WORD && !NUMBER.matcher(word).matches()).collect(Collectors.toSet());
    }
}
