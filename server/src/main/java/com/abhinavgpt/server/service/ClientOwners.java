package com.abhinavgpt.server.service;

import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.ClientRuleRepository;
import com.abhinavgpt.server.service.ActivityTimeService.Activity;
import org.springframework.stereotype.Component;

import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.Function;

/** Who owns an activity by the rules of now. An answer is used again only while the stored rules are equal. */
@Component
class ClientOwners {

    private static final int MAX_KNOWN = 40_000;

    private record Known(List<ClientRule> rules, ClientMatcher matcher, Map<Activity, Optional<ClientRule>> owners)
        implements Function<Activity, Optional<ClientRule>> {
        @Override
        public Optional<ClientRule> apply(Activity activity) {
            Optional<ClientRule> known = owners.get(activity);
            if (known != null) return known;
            if (owners.size() >= MAX_KNOWN) owners.clear();
            Optional<ClientRule> owner = ClientReportService.ownerOf(activity, matcher);
            owners.put(activity, owner);
            return owner;
        }
    }

    private final ClientRuleRepository rules;
    private volatile Known last = new Known(List.of(), new ClientMatcher(List.of()), new ConcurrentHashMap<>());

    ClientOwners(ClientRuleRepository rules) {
        this.rules = rules;
    }

    /** The same object as long as the rules are the same. */
    Function<Activity, Optional<ClientRule>> now() {
        List<ClientRule> saved = rules.findAllSorted();
        Known known = last;
        if (!known.rules().equals(saved)) {
            known = new Known(saved, new ClientMatcher(saved), new ConcurrentHashMap<>());
            last = known;
        }
        return known;
    }
}
