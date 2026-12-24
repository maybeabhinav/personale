package com.abhinavgpt.server.service;

import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.ClientRuleRepository;
import com.abhinavgpt.server.service.ActivityTimeService.Activity;
import org.springframework.stereotype.Component;

import java.util.List;
import java.util.Map;
import java.util.Set;

/** Who owns an activity by the rules of now. An answer is used again only while the stored rules are equal. */
@Component
class ClientOwners {

    private record Known(List<ClientRule> rules, Map<String, Set<Activity>> titles, Owners owners) {}

    private final ClientRuleRepository rules;
    private final ThreadTitles threads;
    private volatile Known last = new Known(List.of(), Map.of(), new Owners(List.of(), Map.of()));

    ClientOwners(ClientRuleRepository rules, ThreadTitles threads) {
        this.threads = threads;
        this.rules = rules;
    }

    /** The same object as long as the rules and the clients of the threads are the same. */
    Owners now() {
        List<ClientRule> saved = rules.findAllSorted();
        Map<String, Set<Activity>> titles = threads.all();
        Known known = last;
        if (known.titles() == titles && known.rules().equals(saved)) return known.owners();
        Owners fresh = new Owners(saved, titles);
        Owners owners = fresh.isSameAs(known.owners()) ? known.owners() : fresh;
        last = new Known(saved, titles, owners);
        return owners;
    }

    Owners by(List<ClientRule> other) {
        return new Owners(other, threads.all());
    }
}
