package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ClientRuleRequest;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.ClientRuleRepository;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.text.Normalizer;
import java.util.List;

@Service
public class ClientRuleService {

    private static final int MAX_RULES_PER_REQUEST = 500;
    private static final int MAX_LENGTH = 200;

    private final ClientRuleRepository repo;

    public ClientRuleService(ClientRuleRepository repo) {
        this.repo = repo;
    }

    public List<ClientRule> list() {
        return repo.findAllSorted();
    }

    @Transactional
    public List<ClientRule> save(List<ClientRuleRequest> requests) {
        if (requests.isEmpty() || requests.size() > MAX_RULES_PER_REQUEST) {
            throw badRequest("send 1 to " + MAX_RULES_PER_REQUEST + " rules");
        }
        for (ClientRuleRequest r : requests) {
            if (r == null) throw badRequest("a rule is empty");
            String keyword = required("keyword", r.keyword());
            if (keyword.length() < 2) throw badRequest("keyword needs at least 2 characters");
            repo.upsert(required("client", r.client()), optional("project", r.project()),
                keyword, optional("app", r.app()));
        }
        return list();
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
