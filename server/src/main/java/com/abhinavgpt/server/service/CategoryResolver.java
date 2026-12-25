package com.abhinavgpt.server.service;

import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.entity.BrowserEvent;
import com.abhinavgpt.server.entity.CategoryMapping;
import com.abhinavgpt.server.entity.DomainCategoryMapping;
import com.abhinavgpt.server.entity.CategoryThreshold;
import org.springframework.core.annotation.Order;
import org.springframework.transaction.event.TransactionalEventListener;
import org.springframework.data.relational.core.mapping.event.AfterDeleteEvent;
import org.springframework.data.relational.core.mapping.event.AfterSaveEvent;
import org.springframework.data.relational.core.mapping.event.RelationalEvent;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import com.abhinavgpt.server.entity.TrackingRule;
import com.abhinavgpt.server.repository.CategoryMappingRepository;
import com.abhinavgpt.server.repository.CategoryThresholdRepository;
import com.abhinavgpt.server.repository.DomainCategoryMappingRepository;
import com.abhinavgpt.server.repository.TrackingRuleRepository;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;

import java.time.Duration;
import java.time.Instant;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Consumer;
import java.util.function.Supplier;

/**
 * Resolves a bundle id or domain to a category, with TTL-based in-memory caching.
 * Also serves per-category idle thresholds used by the merge algorithm.
 *
 * Thread safety: each cache is held behind a volatile snapshot that bundles
 * the data and its load timestamp. Readers always see a consistent pair, and
 * a stale snapshot is replaced atomically by a fresh one.
 */
@Service
public class CategoryResolver {

    private static final Duration CACHE_TTL = Duration.ofMinutes(5);
    private static final String DEFAULT_CATEGORY = "Other";
    private static final Pattern WEB_APP = Pattern.compile("^(?:brave|chrome|chromium|msedge)-(.+?)__");
    private static final Set<Class<?>> CACHED_ENTITIES = Set.of(
        CategoryMapping.class, DomainCategoryMapping.class, CategoryThreshold.class, TrackingRule.class);
    private static final String BROWSER_CATEGORY = "Browsing";
    private static final Set<String> BROWSERS = Set.of(
        "firefox", "zen", "librewolf", "chromium", "google-chrome", "brave-browser", "brave-origin", "microsoft-edge",
        "vivaldi-stable", "mullvad browser", "com.google.chrome", "com.google.chrome.canary", "com.brave.browser",
        "com.apple.safari", "company.thebrowser.browser", "com.vivaldi.vivaldi", "com.operasoftware.opera",
        "org.chromium.chromium");
    /** Every other browser of the Chromium family calls itself Chrome. */
    private static final List<String> NAMED_BROWSERS = List.of("brave", "edge", "firefox", "mullvad", "librewolf", "zen", "safari");
    private static final String CHROME = "chrome";
    private static final Pattern NAME_OF_A_BROWSER = Pattern.compile("(?:^|[^a-z])(?:browser|brave|chrome|chromium|edge|firefox|mullvad|librewolf|zen|safari|vivaldi|opera)(?:[^a-z]|$)");
    private static final int DEFAULT_IDLE_THRESHOLD_SECONDS = 300; // 5 min fallback

    private record Snapshot<V>(Map<String, V> data, Instant loadedAt) {
        boolean isFresh() {
            return loadedAt != null && Instant.now().isBefore(loadedAt.plus(CACHE_TTL));
        }
    }

    private final CategoryMappingRepository bundleRepo;
    private final DomainCategoryMappingRepository domainRepo;
    private final CategoryThresholdRepository thresholdRepo;
    private final TrackingRuleRepository ruleRepo;

    private final AtomicLong changes = new AtomicLong();
    private volatile Snapshot<String> bundles;
    private volatile Snapshot<String> domains;
    private volatile Snapshot<Integer> thresholds;
    private volatile Snapshot<String> ruleOverrides;

    @Autowired
    public CategoryResolver(CategoryMappingRepository bundleRepo,
                            DomainCategoryMappingRepository domainRepo,
                            CategoryThresholdRepository thresholdRepo,
                            TrackingRuleRepository ruleRepo) {
        this.bundleRepo = bundleRepo;
        this.domainRepo = domainRepo;
        this.thresholdRepo = thresholdRepo;
        this.ruleRepo = ruleRepo;
    }

    /** Legacy 3-arg ctor retained for existing tests that don't care about rules. */
    public CategoryResolver(CategoryMappingRepository bundleRepo,
                            DomainCategoryMappingRepository domainRepo,
                            CategoryThresholdRepository thresholdRepo) {
        this(bundleRepo, domainRepo, thresholdRepo, null);
    }

    public String categoryForBundle(String bundleId) {
        if (bundleId == null) return DEFAULT_CATEGORY;
        String override = ruleOverride("macos", bundleId);
        if (override != null) return override;
        String category = bundleMap().get(bundleId);
        if (category != null) return category;
        Matcher webApp = WEB_APP.matcher(bundleId);
        return webApp.find() ? knownWebsiteCategory(webApp.group(1)).orElse(DEFAULT_CATEGORY) : DEFAULT_CATEGORY;
    }

    @Order(1)
    @TransactionalEventListener(classes = {AfterSaveEvent.class, AfterDeleteEvent.class}, fallbackExecution = true)
    public void reloadAfterChange(RelationalEvent<?> event) {
        if (CACHED_ENTITIES.contains(event.getType())) {
            changes.incrementAndGet();
            bundles = null;
            domains = null;
            thresholds = null;
            ruleOverrides = null;
        }
    }

    public String categoryForDomain(String domain) {
        return domain == null ? BROWSER_CATEGORY : knownWebsiteCategory(domain).orElse(BROWSER_CATEGORY);
    }

    private Optional<String> knownWebsiteCategory(String domain) {
        String override = ruleOverride("browser", domain);
        if (override != null) return Optional.of(override);
        Map<String, String> cache = domainMap();
        String cat = cache.get(domain);
        if (cat != null) return Optional.of(cat);
        // Strip one subdomain level: "www.github.com" → "github.com"
        int dot = domain.indexOf('.');
        if (dot > 0 && domain.indexOf('.', dot + 1) > 0) {
            cat = cache.get(domain.substring(dot + 1));
            if (cat != null) return Optional.of(cat);
            return Optional.ofNullable(ruleOverride("browser", domain.substring(dot + 1)));
        }
        return Optional.empty();
    }

    private String ruleOverride(String source, String key) {
        if (ruleRepo == null || key == null) return null;
        Map<String, String> overrides = ruleOverridesMap();
        return overrides.get(source + ":" + key.toLowerCase());
    }

    public static boolean isWebApp(String bundleId) {
        return bundleId != null && WEB_APP.matcher(bundleId).find();
    }

    public boolean isBrowserBundle(String bundleId) {
        if (bundleId == null) return false;
        return BROWSERS.contains(bundleId.toLowerCase(Locale.ROOT)) || BROWSER_CATEGORY.equals(categoryForBundle(bundleId));
    }

    /** The owner can put any app into the category of browsers, and only a browser has pages. */
    private boolean hasPages(String bundleId) {
        if (!isBrowserBundle(bundleId)) return false;
        String id = bundleId.toLowerCase(Locale.ROOT);
        return BROWSERS.contains(id) || isWebApp(id) || NAME_OF_A_BROWSER.matcher(id).find();
    }

    /** The pages of the browser in this session. An extension that does not know its browser can speak for each one. A private window has none. */
    List<BrowserEvent> pagesOf(AppSession session, List<BrowserEvent> pages) {
        if (pages.isEmpty() || session.isPrivateWindow() || !hasPages(session.getBundleId())) return List.of();
        String browser = browserOf(session.getBundleId());
        return pages.stream().filter(page -> isFrom(browser, page)).toList();
    }

    /** An old extension sends no version and calls Brave "chrome". */
    private static boolean isFrom(String browser, BrowserEvent page) {
        if (page.getBrowser() == null || page.getBrowser().isBlank() || page.getBrowser().equals("unknown")) return true;
        String name = browserOf(page.getBrowser());
        return name.equals(browser) || name.equals(CHROME) && browser.equals("brave") && page.getVersion() == null;
    }

    private static String browserOf(String name) {
        String own = (isWebApp(name) ? name.substring(0, name.indexOf('-')) : name).toLowerCase(Locale.ROOT);
        return NAMED_BROWSERS.stream().filter(own::contains).findFirst().orElse(CHROME);
    }

    /**
     * Idle threshold in seconds for a given category. Falls back to the
     * default if the category has no explicit configuration.
     */
    public long idleThresholdSeconds(String category) {
        if (category == null) return DEFAULT_IDLE_THRESHOLD_SECONDS;
        return thresholdMap().getOrDefault(category, DEFAULT_IDLE_THRESHOLD_SECONDS);
    }

    // ── Snapshot loading ──

    private Map<String, String> bundleMap() {
        Snapshot<String> snap = bundles;
        if (snap == null || !snap.isFresh()) {
            snap = loadSnapshot(() -> {
                Map<String, String> fresh = new HashMap<>();
                bundleRepo.findAll().forEach(m -> fresh.put(m.getBundleId(), m.getCategory()));
                return fresh;
            }, loaded -> bundles = loaded);
        }
        return snap.data();
    }

    private Map<String, String> domainMap() {
        Snapshot<String> snap = domains;
        if (snap == null || !snap.isFresh()) {
            snap = loadSnapshot(() -> {
                Map<String, String> fresh = new HashMap<>();
                domainRepo.findAll().forEach(m -> fresh.put(m.getDomain(), m.getCategory()));
                return fresh;
            }, loaded -> domains = loaded);
        }
        return snap.data();
    }

    private Map<String, String> ruleOverridesMap() {
        Snapshot<String> snap = ruleOverrides;
        if (snap == null || !snap.isFresh()) {
            snap = loadSnapshot(() -> {
                Map<String, String> fresh = new HashMap<>();
                if (ruleRepo != null) {
                    for (TrackingRule r : ruleRepo.findAll()) {
                        if (r.getSource() != null && r.getAppName() != null && r.getCategory() != null) {
                            fresh.put(r.getSource() + ":" + r.getAppName().toLowerCase(), r.getCategory());
                        }
                    }
                }
                return fresh;
            }, loaded -> ruleOverrides = loaded);
        }
        return snap.data();
    }

    private Map<String, Integer> thresholdMap() {
        Snapshot<Integer> snap = thresholds;
        if (snap == null || !snap.isFresh()) {
            snap = loadSnapshot(() -> {
                Map<String, Integer> fresh = new HashMap<>();
                thresholdRepo.findAll().forEach(t ->
                    fresh.put(t.getCategory(), t.getIdleThresholdSeconds()));
                return fresh;
            }, loaded -> thresholds = loaded);
        }
        return snap.data();
    }

    private <V> Snapshot<V> loadSnapshot(Supplier<Map<String, V>> loader, Consumer<Snapshot<V>> keep) {
        long before = changes.get();
        Snapshot<V> loaded = new Snapshot<>(loader.get(), Instant.now());
        keep.accept(loaded);
        if (changes.get() != before) keep.accept(null);
        return loaded;
    }
}
