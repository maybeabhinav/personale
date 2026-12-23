package com.abhinavgpt.server.service;

import com.abhinavgpt.server.entity.TrackingRule;
import com.abhinavgpt.server.repository.TrackingRuleRepository;
import org.springframework.stereotype.Service;

import java.util.Objects;

@Service
public class TitlePolicy {

    private final TrackingRuleRepository rules;
    private final CategoryResolver categories;

    public TitlePolicy(TrackingRuleRepository rules, CategoryResolver categories) {
        this.rules = rules;
        this.categories = categories;
    }

    public boolean hidesApp(String appName, String bundleId) {
        String name = Objects.requireNonNullElse(appName, "");
        String bundle = Objects.requireNonNullElse(bundleId, "");
        return rules.hidesAppTitles(name, bundle, categories.isBrowserBundle(bundle)) || hidesWebsite(name);
    }

    public boolean ignoresBrowser(String browser) {
        return browser != null && rules.findFirstBySourceAndAppNameIgnoreCase(TrackingRule.BROWSER_APP, browser).isPresent();
    }

    public boolean hidesWebsite(String domain) {
        return rules.hidesWebsiteTitles(domain);
    }
}
