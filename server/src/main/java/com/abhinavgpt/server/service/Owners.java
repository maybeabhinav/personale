package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.Evidence.Choice;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.service.ActivityTimeService.Activity;

import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.Function;

/** Who owns an activity: an exact time first, then the rules, then the client that the rules gave to the same thread under another title, then the fallback rules. Time in Personale that has none of them is not client work. */
final class Owners implements Function<Activity, Optional<ClientRule>> {

    private static final int MAX_KNOWN = 40_000;
    private static final Set<String> PERSONALE = Set.of("personale", "personale-app", "abhinavgpt.personale");
    private static final Optional<ClientRule> NOT_CLIENT_WORK =
        Optional.of(new ClientRule(null, ClientNames.NOT_CLIENT_WORK, null, null, null, null, ClientRule.PERSONALE, null));

    private final List<ClientRule> rules;
    private final ClientMatcher matcher;
    private final ClientMatcher fallback;
    private final Map<String, ClientRule> threads = new HashMap<>();
    private final Map<Activity, List<ClientRule>> known = new ConcurrentHashMap<>();

    Owners(List<ClientRule> rules, Map<String, Set<Activity>> titles) {
        this.rules = rules;
        this.matcher = new ClientMatcher(rules.stream().filter(rule -> !rule.isFor(ClientRule.FALLBACK)).toList());
        this.fallback = new ClientMatcher(rules.stream().filter(rule -> rule.isFor(ClientRule.FALLBACK)).toList());
        titles.forEach((thread, names) -> clientOf(names).ifPresent(rule -> threads.put(thread, rule)));
    }

    boolean isSameAs(Owners other) {
        return rules.equals(other.rules) && threads.equals(other.threads);
    }

    @Override
    public Optional<ClientRule> apply(Activity activity) {
        List<ClientRule> found = find(activity);
        return found.isEmpty() && activity.bundleId() != null && PERSONALE.contains(activity.bundleId()) ? NOT_CLIENT_WORK : single(found);
    }

    /** Without the default for Personale itself, which gives way to everything that the owner says. */
    Optional<ClientRule> decided(Activity activity) {
        return single(find(activity));
    }

    private static Optional<ClientRule> single(List<ClientRule> found) {
        return found.size() == 1 ? Optional.of(found.getFirst()) : Optional.empty();
    }

    /** The rules of the clients that match, so none of them gets the time. */
    List<Choice> choices(Activity activity) {
        List<ClientRule> found = find(activity);
        return found.size() < 2 ? List.of() : found.stream().map(Owners::choiceOf).toList();
    }

    /** Both go to the same client and project, or both wait for a choice between the same rules. */
    boolean agree(Activity a, Activity b) {
        List<ClientRule> one = find(a);
        List<ClientRule> other = find(b);
        return one.equals(other) || one.size() == 1 && other.size() == 1 && one.getFirst().client().equals(other.getFirst().client())
            && Objects.equals(one.getFirst().project(), other.getFirst().project());
    }

    boolean isUnknown(Activity activity) {
        return find(activity).isEmpty();
    }

    static Choice choiceOf(ClientRule rule) {
        return new Choice(rule.client(), rule.project(), rule.keyword(), rule.id());
    }

    List<ClientRule> almost(Activity activity) {
        return matcher.almost(activity.names());
    }

    private List<ClientRule> find(Activity activity) {
        List<ClientRule> saved = known.get(activity);
        if (saved != null) return saved;
        if (known.size() >= MAX_KNOWN) known.clear();
        List<ClientRule> found = decide(activity);
        known.put(activity, found);
        return found;
    }

    private List<ClientRule> decide(Activity activity) {
        if (activity.client() != null) return List.of(new ClientRule(null, activity.client(), activity.project(), null, null, null));
        List<ClientRule> found = matcher.match(activity);
        if (found.isEmpty() && activity.threadId() != null && threads.containsKey(activity.threadId())) found = List.of(threads.get(activity.threadId()));
        if (found.isEmpty() && almost(activity).isEmpty()) found = fallback.match(activity);
        return found.size() == 1 && !activity.isOpenFor(found.getFirst()) ? List.of() : found;
    }

    /** Only when all titles that match name one client. */
    private Optional<ClientRule> clientOf(Set<Activity> names) {
        List<ClientRule> found = names.stream().map(matcher::match).filter(rules -> rules.size() == 1).map(List::getFirst).distinct().toList();
        if (found.isEmpty() || found.stream().map(ClientRule::client).distinct().count() > 1) return Optional.empty();
        ClientRule rule = found.getFirst();
        boolean isOneProject = found.stream().map(ClientRule::project).distinct().count() == 1;
        return Optional.of(new ClientRule(rule.id(), rule.client(), isOneProject ? rule.project() : null, rule.keyword(), rule.app(), rule.createdAt(),
            ClientRule.THREAD, null));
    }
}
