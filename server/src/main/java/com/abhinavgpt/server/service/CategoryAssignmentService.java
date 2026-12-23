package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.CategoryAssignment;
import com.abhinavgpt.server.dto.TitleRecordingRequest.Kind;
import com.abhinavgpt.server.entity.CategoryMapping;
import com.abhinavgpt.server.entity.DomainCategoryMapping;
import com.abhinavgpt.server.repository.CategoryMappingRepository;
import com.abhinavgpt.server.repository.CategoryThresholdRepository;
import com.abhinavgpt.server.repository.DomainCategoryMappingRepository;
import com.abhinavgpt.server.repository.TrackingRuleRepository;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.util.List;
import java.util.Locale;

@Service
public class CategoryAssignmentService {

    private final CategoryThresholdRepository categories;
    private final CategoryMappingRepository apps;
    private final DomainCategoryMappingRepository websites;
    private final TrackingRuleRepository rules;

    public CategoryAssignmentService(CategoryThresholdRepository categories, CategoryMappingRepository apps,
                                     DomainCategoryMappingRepository websites, TrackingRuleRepository rules) {
        this.categories = categories;
        this.apps = apps;
        this.websites = websites;
        this.rules = rules;
    }

    @Transactional
    public void assign(List<CategoryAssignment> assignments) {
        assignments.forEach(this::assign);
    }

    private void assign(CategoryAssignment request) {
        if (request.kind() == null || request.name() == null || request.name().isBlank()
            || request.category() == null || !categories.existsById(request.category())) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "kind, name and an existing category are required");
        }
        String name = request.name().strip();
        String source = request.kind() == Kind.app ? "macos" : "browser";
        rules.findFirstBySourceAndAppNameIgnoreCase(source, name).ifPresent(rule -> {
            rule.setCategory(request.category());
            rules.save(rule);
        });
        if (request.kind() == Kind.app) {
            CategoryMapping mapping = apps.findByBundleId(name).orElseGet(() -> new CategoryMapping(name, null));
            mapping.setCategory(request.category());
            apps.save(mapping);
        } else {
            String domain = name.toLowerCase(Locale.ROOT);
            DomainCategoryMapping mapping = websites.findByDomain(domain)
                .orElseGet(() -> new DomainCategoryMapping(domain, null));
            mapping.setCategory(request.category());
            websites.save(mapping);
        }
    }
}
