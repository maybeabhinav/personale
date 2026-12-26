package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ClientRulePreview.Tie;
import com.abhinavgpt.server.dto.CurrentWork.Reason;
import com.abhinavgpt.server.dto.Evidence.Choice;
import com.abhinavgpt.server.dto.RuleTest;
import com.abhinavgpt.server.dto.RuleUse;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.ClientRuleRepository;
import com.abhinavgpt.server.service.ActivityTimeService.Activity;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.regex.Pattern;

/** If the rules do their work, and which one wins for a text. */
@Service
public class ClientRuleUse {

    private static final int RECENT_DAYS = 30;
    private static final int DAYS = 90;
    private static final int MAX_TEXT = 2000;
    private static final Pattern ADDRESS = Pattern.compile("(?:[a-z][a-z0-9+.-]*://)?((?:[\\p{L}\\p{N}-]+\\.)+\\p{L}{2,}|localhost)(?::\\d+)?(?:[/?#]\\S*)?",
        Pattern.CASE_INSENSITIVE);

    private static final class Use {
        private long millis;
        private LocalDate last;
        private long tied;
        private boolean hasOldTie;
        private final Set<Choice> rivals = new LinkedHashSet<>();
    }

    private final ActivityTimeService activities;
    private final ClientRuleRepository rules;
    private final ClientOwners owners;
    private final FolderNames folders;

    ClientRuleUse(ActivityTimeService activities, ClientRuleRepository rules, ClientOwners owners, FolderNames folders) {
        this.activities = activities;
        this.rules = rules;
        this.owners = owners;
        this.folders = folders;
    }

    public List<RuleUse> list(LocalDate today, ZoneId zone, Instant now, int dayStartHour) {
        Owners ownerOf = owners.now();
        Map<Long, Use> uses = new HashMap<>();
        LocalDate recent = today.minusDays(RECENT_DAYS - 1);
        activities.millisPerDay(today.minusDays(DAYS - 1), today, zone, now, dayStartHour).forEach((date, day) -> day.forEach((activity, millis) -> {
            Activity free = activity.withoutOwner();
            ownerOf.apply(free).filter(rule -> rule.id() != null).ifPresent(rule -> {
                Use use = uses.computeIfAbsent(rule.id(), id -> new Use());
                boolean isKept = activity.client() == null || activity.client().equals(rule.client());
                if (isKept) use.last = date;
                if (isKept && !date.isBefore(recent)) use.millis += millis;
            });
            if (activity.client() == null) addTie(uses, ownerOf.choices(free), millis, !date.isBefore(recent));
        }));
        return rules.findAllSorted().stream().map(rule -> useOf(rule, uses.getOrDefault(rule.id(), new Use())))
            .sorted(Comparator.comparingLong(RuleUse::seconds).reversed()).toList();
    }

    private static void addTie(Map<Long, Use> uses, List<Choice> choices, long millis, boolean isRecent) {
        for (Choice choice : choices) {
            Use use = uses.computeIfAbsent(choice.ruleId(), id -> new Use());
            use.hasOldTie |= !isRecent;
            if (!isRecent) continue;
            use.tied += millis;
            choices.stream().filter(other -> !other.equals(choice)).forEach(use.rivals::add);
        }
    }

    private static RuleUse useOf(ClientRule rule, Use use) {
        return new RuleUse(rule, use.millis / 1000, use.last, use.last == null && use.rivals.isEmpty() && !use.hasOldTie,
            use.rivals.isEmpty() ? null : new Tie(use.tied / 1000, List.copyOf(use.rivals)));
    }

    public RuleTest test(String text, String app) {
        String clean = text.strip();
        if (clean.isEmpty() || clean.length() > MAX_TEXT) throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "send a text of 1 to " + MAX_TEXT + " characters");
        List<ClientRule> saved = rules.findAllSorted();
        String context = folderOf(clean, saved);
        boolean isAddress = context == null && ADDRESS.matcher(clean).matches();
        Activity activity = context != null ? recorded(app, null, context, null, null) : isAddress ? recorded(app, null, null, siteOf(clean), clean)
            : recorded(app, clean, null, null, null);
        Owners ownerOf = owners.now();
        Optional<ClientRule> winner = ownerOf.decided(activity);
        List<Choice> choices = ownerOf.choices(activity);
        List<ClientRule> others = choices.isEmpty() ? saved.stream()
            .filter(rule -> winner.filter(best -> best.id().equals(rule.id())).isEmpty() && !new ClientMatcher(List.of(rule)).match(activity).isEmpty()).toList() : List.of();
        return new RuleTest(context != null ? "folder" : isAddress ? "address" : "title", winner.map(ClientRule::client).orElse(null),
            winner.map(ClientRule::project).orElse(null), winner.map(Reason::of).orElse(null), why(activity, winner, choices, others), choices,
            others.stream().map(Owners::choiceOf).toList());
    }

    /** A title like `project / thread` is one of T3 Code, as long as the owner names no other app. */
    private static Activity recorded(String app, String title, String context, String domain, String url) {
        boolean isThread = app == null && title != null && title.contains(" / ");
        return new Activity(app, isThread ? "t3code" : app, title, context, null, domain, null, url, null, null, Set.of());
    }

    private static String siteOf(String address) {
        var found = ADDRESS.matcher(address);
        return found.matches() ? found.group(1).toLowerCase() : null;
    }

    /** Null for a text that is neither a path nor the name of a recorded folder or of a rule for a whole project. */
    private String folderOf(String text, List<ClientRule> saved) {
        String home = System.getProperty("user.home", "");
        String path = !home.isEmpty() && (text + "/").startsWith(home + "/") ? "~" + text.substring(home.length()) : text;
        String known = folders.contextOf(path);
        if (known != null) return known;
        if (path.startsWith("~") || path.startsWith("/")) return path;
        boolean isNamed = saved.stream().anyMatch(rule -> rule.isFor(ClientRule.PROJECT) && rule.keyword().equalsIgnoreCase(path));
        return isNamed ? path.substring(path.lastIndexOf('/') + 1) + ": ~/" + path : null;
    }

    private static String why(Activity activity, Optional<ClientRule> winner, List<Choice> choices, List<ClientRule> others) {
        if (!choices.isEmpty()) return "Rules of " + choices.size() + " clients match, so nobody gets the time.";
        if (winner.isEmpty()) return "No rule matches.";
        ClientRule best = winner.get();
        List<ClientRule> rivals = new ArrayList<>(others);
        boolean hasFallback = rivals.removeIf(rule -> rule.isFor(ClientRule.FALLBACK));
        rivals.removeIf(rule -> Objects.equals(rule.scope(), best.scope()) && rule.keyword().length() < best.keyword().length());
        String name = "“" + best.keyword() + "”";
        if (best.isFor(ClientRule.NEVER)) return "All of " + name + " is not client work.";
        if (best.isFor(ClientRule.FALLBACK)) return name + " matches, and nothing names a client.";
        if (best.scope() != null) return "The rule for all of " + name + (others.isEmpty() ? " matches."
            : others.stream().anyMatch(rule -> best.scope().equals(rule.scope())) ? " names the longest part of the path." : " wins against words.");
        if (others.isEmpty()) return name + " is the only rule that matches.";
        if (hasFallback && others.stream().allMatch(rule -> rule.isFor(ClientRule.FALLBACK))) return name + " names a client. That wins against a rule for the rest.";
        if (rivals.isEmpty()) return name + " is the longest match.";
        if (rivals.stream().allMatch(rule -> rule.client().equalsIgnoreCase(best.client()))) return name + " matches first, the others name the same client.";
        if (rivals.stream().noneMatch(rule -> isWholeWord(rule, activity))) return name + " matches a whole word. That wins against a part of a word.";
        return best.app() != null && rivals.stream().allMatch(rule -> rule.app() == null && rule.keyword().length() == best.keyword().length())
            ? "The rule for the app " + best.app() + " wins against a rule for all apps." : name + " matches the name of the project. That wins against the folders around it.";
    }

    private static boolean isWholeWord(ClientRule rule, Activity activity) {
        return !new ClientMatcher(List.of(rule)).matchWholeWords(activity).isEmpty();
    }
}
