package com.abhinavgpt.server.service;

import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.service.ActivityTimeService.Activity;

import java.text.Normalizer;
import java.util.ArrayList;
import java.util.Collection;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.function.Predicate;
import java.util.regex.Pattern;

/** The thread that the user named wins, then the project or folder that the user named, then words. */
public final class ClientMatcher {

    private static final Pattern CAMEL_CASE = Pattern.compile("(?<=\\p{Ll})(?=\\p{Lu})");
    private static final Pattern BETWEEN_WORDS = Pattern.compile("[^\\p{L}\\p{N}]+");
    private static final int SHORTEST_ALMOST = 6;

    private record Entry(String keyword, String app, ClientRule rule) {
        boolean isAsGoodAs(Entry other) {
            return !isWholeApp() && !other.isWholeApp() && keyword.length() == other.keyword.length() && (app == null) == (other.app == null);
        }

        boolean isWholeApp() {
            return isNeverClientWork(rule);
        }
    }

    private final List<Entry> words;
    private final List<Entry> places;
    private final Map<String, ClientRule> threads = new HashMap<>();

    public ClientMatcher(Collection<ClientRule> rules) {
        List<Entry> entries = rules.stream()
            .map(r -> new Entry(fold(r.keyword()), r.app() == null ? null : fold(r.app()), r))
            .sorted(Comparator.comparing((Entry e) -> !e.isWholeApp()).thenComparing(e -> -e.keyword().length())
                .thenComparing(e -> e.app() == null)
                .thenComparing(e -> e.rule().id()))
            .toList();
        words = entries.stream().filter(e -> e.rule().scope() == null).toList();
        places = entries.stream().filter(e -> e.rule().isFor(ClientRule.PROJECT)).toList();
        rules.stream().filter(r -> r.isFor(ClientRule.THREAD)).forEach(r -> threads.put(r.keyword(), r));
    }

    /** The owner said this of a whole app or website, so no word in its titles changes it. */
    static boolean isNeverClientWork(ClientRule rule) {
        return rule.scope() == null && rule.app() != null && rule.app().equalsIgnoreCase(rule.keyword()) && ClientNames.NOT_CLIENT_WORK.equals(rule.client());
    }

    /** The rule that decides, or one rule of each client when several match equally well. */
    List<ClientRule> match(Activity activity) {
        ClientRule thread = activity.threadId() == null ? null : threads.get(activity.threadId());
        if (thread != null) return List.of(thread);
        List<ClientRule> place = first(places, List.of(), "", activity::isIn);
        if (!place.isEmpty()) return place;
        List<ClientRule> exact = matchWholeWords(activity);
        return exact.isEmpty() ? matchParts(activity.names(), activity.apps()) : exact;
    }

    List<ClientRule> matchWholeWords(Activity activity) {
        ProjectFolder folder = activity.folder();
        return match(folder == null ? activity.text() : activity.textWithoutContext(), folder, activity.apps());
    }

    /** A match in the text or in the name of the project wins against a longer one that is only in the folders around it, also when the title shows the path. */
    List<ClientRule> match(String text, ProjectFolder folder, Collection<String> apps) {
        String folded = fold(text);
        if (folder == null) return first(words, apps, folded, keyword -> containsWord(folded, keyword));
        String withoutPath = folded.replace(fold(folder.path()), "");
        List<ClientRule> named = first(words, apps, withoutPath + "\n" + folder.name(), keyword -> containsWord(withoutPath, keyword) || folder.isNamed(keyword));
        return named.isEmpty() ? first(words, apps, "", keyword -> containsWord(folded, keyword) || folder.isInside(keyword)) : named;
    }

    /** `telegram` is a word of `TelegramDesktop`. */
    List<ClientRule> matchParts(String names, Collection<String> apps) {
        String parts = fold(CAMEL_CASE.matcher(names).replaceAll(" "));
        return first(words, apps, parts, keyword -> containsWord(parts, keyword));
    }

    /** The longest keyword wins. In the names of a window a shorter one of another client counts too, if it stands there outside of the longer ones. */
    private static List<ClientRule> first(List<Entry> entries, Collection<String> apps, String names, Predicate<String> isFound) {
        List<String> foldedApps = apps.stream().map(ClientMatcher::fold).toList();
        List<Entry> best = new ArrayList<>();
        String rest = names;
        for (Entry entry : entries) {
            boolean isRival = best.isEmpty() || entry.isAsGoodAs(best.getFirst())
                || entry.app() == null && best.getFirst().app() == null && containsWord(rest, entry.keyword());
            if (!isRival) continue;
            boolean isKnown = best.stream().anyMatch(other -> other.rule().client().equalsIgnoreCase(entry.rule().client()));
            boolean isApp = entry.app() == null || foldedApps.stream().anyMatch(app -> isSameApp(app, entry.app()));
            if (!isApp || !isFound.test(entry.keyword())) continue;
            if (!isKnown) best.add(entry);
            for (String part : entry.keyword().split("/")) rest = part.isEmpty() ? rest : rest.replace(part, "\n");
        }
        return best.stream().map(Entry::rule).toList();
    }

    /** One rule of each client whose keyword differs from the text in one letter. */
    List<ClientRule> almost(String names) {
        List<String> found = wordsOf(names);
        Map<String, ClientRule> rules = new HashMap<>();
        for (Entry entry : words) {
            List<String> parts = wordsOf(entry.keyword());
            String wanted = String.join(" ", parts);
            if (wanted.chars().filter(Character::isLetter).count() < SHORTEST_ALMOST) continue;
            for (int at = 0; at + parts.size() <= found.size(); at++) {
                if (isAlmost(String.join(" ", found.subList(at, at + parts.size())), wanted)) rules.putIfAbsent(entry.rule().client(), entry.rule());
            }
        }
        return List.copyOf(rules.values());
    }

    private static List<String> wordsOf(String text) {
        return BETWEEN_WORDS.splitAsStream(fold(text)).filter(word -> !word.isEmpty()).toList();
    }

    /** At most one letter is added, missing or different. */
    static boolean isAlmost(String a, String b) {
        if (a.length() > b.length()) return isAlmost(b, a);
        if (b.length() - a.length() > 1) return false;
        int same = 0;
        while (same < a.length() && a.charAt(same) == b.charAt(same)) same++;
        return a.length() == b.length() ? same == a.length() || a.substring(same + 1).equals(b.substring(same + 1))
            : a.substring(same).equals(b.substring(same + 1));
    }

    private static boolean isSameApp(String app, String wanted) {
        return app.equals(wanted) || app.endsWith("." + wanted);
    }

    static boolean containsWord(String text, String word) {
        for (int at = text.indexOf(word); at >= 0; at = text.indexOf(word, at + 1)) {
            int end = at + word.length();
            boolean startsClean = at == 0 || !Character.isLetterOrDigit(text.codePointBefore(at));
            boolean endsClean = end == text.length() || !Character.isLetterOrDigit(text.codePointAt(end));
            if (startsClean && endsClean) return true;
        }
        return false;
    }

    static String fold(String value) {
        return Normalizer.normalize(value, Normalizer.Form.NFC).toLowerCase(Locale.ROOT);
    }
}
