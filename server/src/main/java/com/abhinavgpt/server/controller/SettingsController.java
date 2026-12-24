package com.abhinavgpt.server.controller;

import com.abhinavgpt.server.entity.CategoryMapping;
import com.abhinavgpt.server.repository.CategoryMappingRepository;
import com.abhinavgpt.server.service.BillingSwitch;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

import java.util.LinkedHashMap;
import java.util.Map;

@RestController
@RequestMapping("/api/settings")
public class SettingsController {

    private final CategoryMappingRepository categoryRepo;
    private final BillingSwitch billing;

    public SettingsController(CategoryMappingRepository categoryRepo, BillingSwitch billing) {
        this.billing = billing;
        this.categoryRepo = categoryRepo;
    }

    @GetMapping("/categories")
    public ResponseEntity<Map<String, Object>> getCategories() {
        Map<String, String> mappings = new LinkedHashMap<>();
        categoryRepo.findAll().forEach(m -> mappings.put(m.getBundleId(), m.getCategory()));
        return ResponseEntity.ok(Map.of("mappings", mappings));
    }

    public record BillingSetting(Boolean enabled) {}

    @GetMapping("/billing")
    public BillingSetting billing() {
        return new BillingSetting(billing.isOn());
    }

    @PutMapping("/billing")
    public BillingSetting turnBilling(@RequestBody BillingSetting wanted) {
        if (wanted.enabled() == null) throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "enabled is true or false");
        billing.turn(wanted.enabled());
        return billing();
    }

    public record MappingUpsertRequest(String bundleId, String category) {}

    /** Upsert a bundleId → category mapping. Used by FM auto-categorize on-device. */
    @PutMapping("/categories/mapping")
    public ResponseEntity<Map<String, String>> upsertMapping(@RequestBody MappingUpsertRequest req) {
        if (req.bundleId() == null || req.bundleId().isBlank()
            || req.category() == null || req.category().isBlank()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                "bundleId and category are required");
        }
        CategoryMapping m = categoryRepo.findByBundleId(req.bundleId())
            .orElseGet(() -> new CategoryMapping(req.bundleId(), req.category()));
        m.setCategory(req.category());
        categoryRepo.save(m);
        return ResponseEntity.ok(Map.of(
            "bundleId", req.bundleId(),
            "category", req.category()));
    }
}
