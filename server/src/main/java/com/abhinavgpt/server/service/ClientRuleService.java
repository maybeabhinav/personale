package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ClientRuleRequest;
import com.abhinavgpt.server.dto.NowChanged;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.ClientRuleRepository;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.text.Normalizer;
import java.util.List;
import java.util.Objects;
import java.util.Optional;

@Service
public class ClientRuleService {

    private static final int MAX_RULES_PER_REQUEST = 500;
    private static final int MAX_LENGTH = 200;

    private final ClientRuleRepository repo;
    private final ClientPlaces places;
    private final ThreadTitles threads;
    private final ApplicationEventPublisher events;

    ClientRuleService(ClientRuleRepository repo, ClientPlaces places, ThreadTitles threads, ApplicationEventPublisher events) {
        this.events = events;
        this.places = places;
        this.threads = threads;
        this.repo = repo;
    }

    public List<ClientRule> list() {
        return repo.findAllSorted();
    }

    @Transactional
    public List<ClientRule> save(List<ClientRuleRequest> requests, int dayStartHour) {
        if (requests.isEmpty() || requests.size() > MAX_RULES_PER_REQUEST) {
            throw badRequest("send 1 to " + MAX_RULES_PER_REQUEST + " rules");
        }
        for (ClientRuleRequest r : requests) {
            if (r == null) throw badRequest("a rule is empty");
            String keyword = required("keyword", r.keyword());
            if (keyword.length() < 2) throw badRequest("keyword needs at least 2 characters");
            ClientRule rule = new ClientRule(null, ClientNames.clean(required("client", r.client())), optional("project", r.project()), keyword,
                ClientRule.isForWords(scopeOf(r)) ? optional("app", r.app()) : null, null, r.scope(), labelOf(r));
            check(rule);
            if (rule.isFor(ClientRule.PROJECT)) places.rejectIfShared(keyword, dayStartHour);
            List<ClientRule> saved = list();
            rejectIfRefused(rule, saved, null);
            if (coveredBy(rule, saved).isPresent()) continue;
            repo.upsert(rule.client(), rule.project(), rule.keyword(), rule.app(), rule.scope(), rule.label());
        }
        events.publishEvent(new NowChanged());
        return list();
    }

    private static String scopeOf(ClientRuleRequest request) {
        String scope = request.scope();
        if (ClientRule.isForWords(scope) || scope.equals(ClientRule.PROJECT) || scope.equals(ClientRule.THREAD)) return scope;
        throw badRequest("scope must be " + ClientRule.PROJECT + ", " + ClientRule.THREAD + ", " + ClientRule.NEVER + " or " + ClientRule.FALLBACK);
    }

    static void check(ClientRule rule) {
        if (rule.isFor(ClientRule.NEVER) && !(ClientNames.NOT_CLIENT_WORK.equals(rule.client()) && rule.keyword().equalsIgnoreCase(rule.app()))) {
            throw badRequest("scope " + ClientRule.NEVER + " needs the client " + ClientNames.NOT_CLIENT_WORK + " and the same name as keyword and app");
        }
    }

    private String labelOf(ClientRuleRequest request) {
        return ClientRule.THREAD.equals(request.scope()) ? threads.lastOf(request.keyword().trim()) : null;
    }

    /** A word rule counts for the project with this name too, so a second rule for the same client is not needed. */
    static Optional<ClientRule> coveredBy(ClientRule rule, List<ClientRule> saved) {
        return saved.stream().filter(other -> !ClientRule.isForWords(rule.scope()) && ClientRule.isForWords(other.scope()) && isSame(other, rule)).findFirst();
    }

    /** A new rule takes the place of a rule of its kind, but words and a whole project of two clients never replace each other. A changed rule takes the place of no other rule. */
    static Optional<ClientRule> refusedBy(ClientRule rule, List<ClientRule> saved, Long replaces) {
        if (replaces != null) return saved.stream().filter(other -> !other.id().equals(replaces) && isSame(other, rule)).findFirst();
        return coveredBy(rule, saved).filter(other -> !other.client().equals(rule.client()) || !Objects.equals(other.project(), rule.project()))
            .or(() -> saved.stream().filter(other -> ClientRule.isForWords(rule.scope()) && !ClientRule.isForWords(other.scope()) && isSame(other, rule) && !other.client().equals(rule.client())).findFirst());
    }

    private static void rejectIfRefused(ClientRule rule, List<ClientRule> saved, Long replaces) {
        refusedBy(rule, saved, replaces).ifPresent(other -> {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "“" + rule.keyword() + "” already counts for " + other.client());
        });
    }

    /** A rule keeps its scope, but a rule for words can become one for an app that is never client work, and back. */
    static String scopeAfter(ClientRule old, ClientRuleRequest request) {
        if (!ClientRule.isForWords(old.scope()) || old.isFor(ClientRule.FALLBACK)) return old.scope();
        return ClientRule.NEVER.equals(request.scope()) ? ClientRule.NEVER : null;
    }

    @Transactional
    public ClientRule replace(Long id, ClientRuleRequest request, int dayStartHour) {
        ClientRule old = repo.findById(id)
            .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "rule not found"));
        String scope = scopeAfter(old, request);
        ClientRule rule = new ClientRule(id, ClientNames.clean(required("client", request.client())), optional("project", request.project()),
            required("keyword", request.keyword()), ClientRule.isForWords(scope) ? optional("app", request.app()) : null, old.createdAt(), scope,
            old.isFor(ClientRule.THREAD) ? threads.lastOf(request.keyword().trim()) : null);
        if (rule.keyword().length() < 2) throw badRequest("keyword needs at least 2 characters");
        check(rule);
        if (rule.isFor(ClientRule.PROJECT) && !rule.keyword().equalsIgnoreCase(old.keyword())) places.rejectIfShared(rule.keyword(), dayStartHour);
        rejectIfRefused(rule, list(), id);
        return repo.save(rule);
    }

    static boolean isSame(ClientRule a, ClientRule b) {
        return a.keyword().equalsIgnoreCase(b.keyword())
            && Objects.requireNonNullElse(a.app(), "").equalsIgnoreCase(Objects.requireNonNullElse(b.app(), ""));
    }

    public void delete(Long id) {
        if (!repo.existsById(id)) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "rule not found");
        }
        repo.deleteById(id);
    }

    private static String required(String field, String value) {
        String clean = optional(field, value);
        if (clean == null) throw badRequest(field + " is required");
        return clean;
    }

    private static String optional(String field, String value) {
        if (value == null || value.isBlank()) return null;
        if (value.length() > MAX_LENGTH) throw badRequest(field + " is longer than " + MAX_LENGTH);
        return Normalizer.normalize(value.trim(), Normalizer.Form.NFC);
    }

    private static ResponseStatusException badRequest(String message) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, message);
    }
}
