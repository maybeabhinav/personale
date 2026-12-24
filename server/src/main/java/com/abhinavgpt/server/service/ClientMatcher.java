package com.abhinavgpt.server.service;

import com.abhinavgpt.server.entity.ClientRule;

import java.text.Normalizer;
import java.util.Collection;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.function.Predicate;

public final class ClientMatcher {

    private record Entry(String keyword, String app, ClientRule rule) {}

    private final List<Entry> entries;

    public ClientMatcher(Collection<ClientRule> rules) {
        this.entries = rules.stream()
            .map(r -> new Entry(fold(r.keyword()), r.app() == null ? null : fold(r.app()), r))
            .sorted(Comparator.<Entry>comparingInt(e -> -e.keyword().length())
                .thenComparing(e -> e.app() == null)
                .thenComparing(e -> e.rule().id()))
            .toList();
    }

    /** A match in the text or in the name of the project wins against a longer one that is only in the folders around it, also when the title shows the path. */
    Optional<ClientRule> match(String text, ProjectFolder folder, Collection<String> apps) {
        String folded = fold(text);
        List<String> foldedApps = apps.stream().map(ClientMatcher::fold).toList();
        if (folder == null) return first(foldedApps, keyword -> containsWord(folded, keyword));
        String withoutPath = folded.replace(fold(folder.path()), "");
        return first(foldedApps, keyword -> containsWord(withoutPath, keyword) || folder.isNamed(keyword))
            .or(() -> first(foldedApps, keyword -> containsWord(folded, keyword) || folder.isInside(keyword)));
    }

    private Optional<ClientRule> first(List<String> apps, Predicate<String> isFound) {
        return entries.stream()
            .filter(e -> e.app() == null || apps.stream().anyMatch(a -> isSameApp(a, e.app())))
            .filter(e -> isFound.test(e.keyword()))
            .map(Entry::rule)
            .findFirst();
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
