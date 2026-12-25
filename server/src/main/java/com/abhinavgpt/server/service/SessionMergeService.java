package com.abhinavgpt.server.service;

import com.abhinavgpt.server.domain.AppUsage;
import com.abhinavgpt.server.domain.MergedBlock;
import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.service.ActivityTimeService.Activity;
import com.abhinavgpt.server.service.ActivityTimeService.Span;
import org.springframework.stereotype.Service;

import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/**
 * Builds focus blocks from the spans of the recorded time. The algorithm:
 *   1. Join the spans of each session and resolve its category.
 *      Browser sessions pick the dominant domain category (GitHub-heavy
 *      session becomes "Code", not "Browsing").
 *   2. Merge adjacent blocks of the same category if the gap between them
 *      fits inside the *category's* idle threshold (M4 — thinking pauses
 *      in Code don't split a session).
 *   3. Absorb blocks shorter than MERGE_THRESHOLD into a neighbor, re-merge.
 */
@Service
public class SessionMergeService {

    /** Blocks shorter than this are absorbed into their neighbor. */
    private static final long MERGE_THRESHOLD_SECONDS = 300; // 5 min

    private final CategoryResolver categoryResolver;
    private final ActivityTimeService activities;

    public SessionMergeService(CategoryResolver categoryResolver,
                               ActivityTimeService activities) {
        this.categoryResolver = categoryResolver;
        this.activities = activities;
    }

    /** The spans of the recorded time in order. A break has no activity. */
    public List<MergedBlock> buildMergedBlocks(List<Span> spans) {
        List<Span> breaks = spans.stream().filter(span -> span.activity() == null && secondsOf(span.from(), span.to()) > 0).toList();
        List<MergedBlock> raw = visits(spans).stream().map(this::toInitialBlock).filter(block -> block.seconds() > 0).toList();

        if (raw.size() <= 1) return raw;

        List<MergedBlock> merged = mergeAdjacentSameCategory(raw, breaks);
        merged = absorbSmallBlocks(merged);
        return mergeAdjacentSameCategory(merged, breaks);
    }

    // ── Block construction ──

    /** The spans of one session that follow each other without a gap. */
    private static List<List<Span>> visits(List<Span> spans) {
        List<List<Span>> visits = new ArrayList<>();
        for (Span span : spans) {
            if (span.activity() == null) continue;
            Span last = visits.isEmpty() ? null : visits.getLast().getLast();
            boolean goesOn = last != null && Objects.equals(last.sessionId(), span.sessionId()) && last.to().equals(span.from());
            if (!goesOn) visits.add(new ArrayList<>());
            visits.getLast().add(span);
        }
        return visits;
    }

    /** A browser session has the category of the sites that it showed for the longest time. */
    private MergedBlock toInitialBlock(List<Span> visit) {
        Map<String, Long> byCategory = new LinkedHashMap<>();
        visit.forEach(span -> byCategory.merge(activities.categoryOf(span.activity()), Duration.between(span.from(), span.to()).toMillis(), Long::sum));
        String category = longest(byCategory);
        Instant start = visit.getFirst().from();
        Instant end = visit.getLast().to();
        Activity activity = visit.getFirst().activity();
        AppUsage usage = new AppUsage(activity.appName(), activity.bundleId(), category, start, end, secondsOf(start, end));
        return new MergedBlock(category, start, end, usage.seconds(), activity.appName(), List.of(usage));
    }

    private static long secondsOf(Instant from, Instant to) {
        return Duration.between(from, to).getSeconds();
    }

    // ── Merging ──

    private List<MergedBlock> mergeAdjacentSameCategory(List<MergedBlock> blocks,
                                                        List<Span> breaks) {
        if (blocks.isEmpty()) return blocks;
        List<MergedBlock> result = new ArrayList<>();
        MergedBlock current = blocks.getFirst();
        for (int i = 1; i < blocks.size(); i++) {
            MergedBlock next = blocks.get(i);
            long gap = Duration.between(current.end(), next.start()).getSeconds();
            long threshold = categoryResolver.idleThresholdSeconds(current.category());
            if (next.category().equals(current.category())
                && gap < threshold
                && !hasIdleInGap(current.end(), next.start(), breaks)) {
                List<AppUsage> combined = new ArrayList<>(current.constituents());
                combined.addAll(next.constituents());
                current = new MergedBlock(
                    current.category(), current.start(), next.end(),
                    current.seconds() + next.seconds(), current.label(), combined);
            } else {
                result.add(current);
                current = next;
            }
        }
        result.add(current);
        return result;
    }

    private boolean hasIdleInGap(Instant gapStart, Instant gapEnd, List<Span> breaks) {
        for (Span idle : breaks) {
            if (!idle.from().isAfter(gapEnd) && !idle.to().isBefore(gapStart)) {
                return true;
            }
        }
        return false;
    }

    private List<MergedBlock> absorbSmallBlocks(List<MergedBlock> blocks) {
        if (blocks.size() <= 1) return blocks;
        List<MergedBlock> result = new ArrayList<>(blocks);
        boolean changed = true;
        while (changed) {
            changed = false;
            for (int i = 0; i < result.size(); i++) {
                MergedBlock block = result.get(i);
                if (block.seconds() >= MERGE_THRESHOLD_SECONDS || result.size() <= 1) continue;

                int target = findAbsorbTarget(result, i);
                if (target == -1) continue;

                MergedBlock neighbor = result.get(target);
                Instant mergedStart = neighbor.start().isBefore(block.start()) ? neighbor.start() : block.start();
                Instant mergedEnd = neighbor.end().isAfter(block.end()) ? neighbor.end() : block.end();
                List<AppUsage> combined = new ArrayList<>(neighbor.constituents());
                combined.addAll(block.constituents());
                String dominant = dominantCategory(combined);
                result.set(target, new MergedBlock(
                    dominant, mergedStart, mergedEnd,
                    neighbor.seconds() + block.seconds(), neighbor.label(), combined));
                result.remove(i);
                changed = true;
                break;
            }
        }
        return result;
    }

    /**
     * Look for a neighbor whose gap to this block is within the idle threshold
     * of *either* the block's category or the neighbor's. Using either side's
     * threshold means a brief Code blip next to a long Reading block still gets
     * absorbed instead of stranding as a tiny isolated block.
     */
    private int findAbsorbTarget(List<MergedBlock> blocks, int index) {
        MergedBlock block = blocks.get(index);
        if (index > 0) {
            MergedBlock prev = blocks.get(index - 1);
            long gap = Duration.between(prev.end(), block.start()).getSeconds();
            long threshold = Math.max(
                categoryResolver.idleThresholdSeconds(prev.category()),
                categoryResolver.idleThresholdSeconds(block.category()));
            if (gap < threshold) return index - 1;
        }
        if (index + 1 < blocks.size()) {
            MergedBlock next = blocks.get(index + 1);
            long gap = Duration.between(block.end(), next.start()).getSeconds();
            long threshold = Math.max(
                categoryResolver.idleThresholdSeconds(block.category()),
                categoryResolver.idleThresholdSeconds(next.category()));
            if (gap < threshold) return index + 1;
        }
        return -1;
    }

    private String dominantCategory(List<AppUsage> constituents) {
        Map<String, Long> byCategory = new LinkedHashMap<>();
        for (AppUsage u : constituents) {
            byCategory.merge(u.category(), u.seconds(), Long::sum);
        }
        return longest(byCategory);
    }

    private static String longest(Map<String, Long> byCategory) {
        return byCategory.entrySet().stream().max(Map.Entry.comparingByValue()).map(Map.Entry::getKey).orElse("Other");
    }

    // ── Day boundary helpers ──

    static Instant effectiveStart(AppSession session, Instant startOfDay) {
        return session.getStartedAt().isBefore(startOfDay) ? startOfDay : session.getStartedAt();
    }

    static Instant effectiveEnd(AppSession session, Instant endOfDay, Instant now) {
        Instant end = session.getEndedAt() != null ? session.getEndedAt() : now;
        return end.isAfter(endOfDay) ? endOfDay : end;
    }
}
