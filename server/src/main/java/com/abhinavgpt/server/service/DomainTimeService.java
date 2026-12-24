package com.abhinavgpt.server.service;

import com.abhinavgpt.server.domain.DomainUsage;
import com.abhinavgpt.server.dto.TimeRange;
import com.abhinavgpt.server.entity.BrowserEvent;
import org.springframework.stereotype.Service;

import java.time.Duration;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Pure time-allocation logic for browser events within a time window.
 * Each event is credited the time until the next event (or the window end).
 */
@Service
public class DomainTimeService {

    private final CategoryResolver categoryResolver;

    public DomainTimeService(CategoryResolver categoryResolver) {
        this.categoryResolver = categoryResolver;
    }

    /**
     * Top N domains (by actual domain name) within the counted parts of a session.
     */
    public List<DomainUsage> topDomainsInWindows(List<TimeRange> windows, List<BrowserEvent> allEvents, int limit) {
        Map<String, Long> perDomain = new LinkedHashMap<>();
        windows.forEach(window -> allocatePerDomain(window.from(), window.to(), allEvents)
            .forEach((domain, seconds) -> perDomain.merge(domain, seconds, Long::sum)));
        return perDomain.entrySet().stream()
            .sorted((a, b) -> Long.compare(b.getValue(), a.getValue()))
            .limit(limit)
            .map(e -> new DomainUsage(e.getKey(), e.getValue()))
            .toList();
    }

    /**
     * Domain → seconds map (no limit). Used by session merging to find the
     * dominant category for a browser block.
     */
    public Map<String, Long> secondsPerDomain(
            Instant start, Instant end, List<BrowserEvent> allEvents) {
        return allocatePerDomain(start, end, allEvents);
    }

    /**
     * Time split by *domain category* rather than domain — used when we want
     * a browser session's time to roll up into whatever category it was
     * actually spent on (Code, Reading, etc.) instead of the generic "Browsing".
     */
    public Map<String, Long> secondsPerDomainCategory(
            Instant start, Instant end, List<BrowserEvent> allEvents) {

        List<BrowserEvent> relevant = eventsInWindow(start, end, allEvents);
        if (relevant.isEmpty()) return Map.of();

        Map<String, Long> byCategory = new LinkedHashMap<>();
        for (int i = 0; i < relevant.size(); i++) {
            BrowserEvent event = relevant.get(i);
            Instant s = event.getTimestamp();
            Instant e = (i + 1 < relevant.size()) ? relevant.get(i + 1).getTimestamp() : end;
            long seconds = Math.max(0, Duration.between(s, e).getSeconds());
            if (seconds == 0 || event.getDomain().isEmpty()) continue;
            String cat = categoryResolver.categoryForDomain(event.getDomain());
            byCategory.merge(cat, seconds, Long::sum);
        }
        return byCategory;
    }

    // ── Internals ──

    private Map<String, Long> allocatePerDomain(
            Instant start, Instant end, List<BrowserEvent> allEvents) {

        List<BrowserEvent> relevant = eventsInWindow(start, end, allEvents);
        if (relevant.isEmpty()) return Map.of();

        Map<String, Long> perDomain = new LinkedHashMap<>();
        for (int i = 0; i < relevant.size(); i++) {
            BrowserEvent event = relevant.get(i);
            Instant s = event.getTimestamp();
            Instant e = (i + 1 < relevant.size()) ? relevant.get(i + 1).getTimestamp() : end;
            long seconds = Math.max(0, Duration.between(s, e).getSeconds());
            if (seconds == 0 || event.getDomain().isEmpty()) continue;
            perDomain.merge(event.getDomain(), seconds, Long::sum);
        }
        return perDomain;
    }

    static List<BrowserEvent> eventsInWindow(Instant start, Instant end, List<BrowserEvent> sortedEvents) {
        int first = firstAtOrAfter(start, sortedEvents);
        return sortedEvents.subList(first, Math.max(first, firstAtOrAfter(end, sortedEvents)));
    }

    private static int firstAtOrAfter(Instant instant, List<BrowserEvent> sortedEvents) {
        int low = 0;
        int high = sortedEvents.size();
        while (low < high) {
            int middle = (low + high) >>> 1;
            if (sortedEvents.get(middle).getTimestamp().isBefore(instant)) low = middle + 1;
            else high = middle;
        }
        return low;
    }
}
