package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.*;
import com.abhinavgpt.server.entity.SessionReview;
import com.abhinavgpt.server.repository.SessionReviewRepository;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.stream.Collectors;

/**
 * Builds editable "review blocks" over top of the auto-merged focus sessions
 * from StatsService.getFocusSessions. Keys are sha256 hashes of
 * (date, startTime, endTime, category) — stable as long as merge boundaries
 * don't shift. User-edited fields + status live in session_reviews.
 */
@Service
public class SessionReviewService {

    private final StatsService statsService;
    private final SessionReviewRepository repo;
    private final ClientBlockService blocks;

    public SessionReviewService(StatsService statsService, SessionReviewRepository repo, ClientBlockService blocks) {
        this.blocks = blocks;
        this.statsService = statsService;
        this.repo = repo;
    }

    public List<SessionReviewResponse> listForDate(LocalDate date, ZoneId zone,
                                                   Instant now, int dayStartHour,
                                                   String statusFilter) {
        List<FocusSessionEntry> blocks = statsService.getFocusSessions(date, zone, now, dayStartHour);
        Map<FocusSessionEntry, SessionReview> reviews = match(blocks, repo.findByBlockDate(date), date, dayStartHour);

        List<SessionReviewResponse> out = new ArrayList<>();
        for (FocusSessionEntry block : blocks) {
            String key = blockKey(date, block.startTime(), block.endTime(), block.name());
            SessionReview stored_ = reviews.get(block);
            String status = stored_ != null ? stored_.getStatus() : "pending";
            if (statusFilter != null && !statusFilter.equalsIgnoreCase("all")
                && !statusFilter.equalsIgnoreCase(status)) continue;
            out.add(toResponse(key, date, block, stored_));
        }
        return out;
    }

    /** The written titles of the sessions of each day that has one. */
    Map<LocalDate, Map<FocusSessionEntry, String>> titles(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        Map<LocalDate, List<SessionReview>> reviews = repo.findByBlockDateBetween(from, to).stream()
            .collect(Collectors.groupingBy(SessionReview::getBlockDate, LinkedHashMap::new, Collectors.toList()));
        reviews.values().removeIf(day -> day.stream().noneMatch(SessionReviewService::hasTitle));
        Map<LocalDate, Map<FocusSessionEntry, String>> days = new LinkedHashMap<>();
        statsService.getFocusSessions(List.copyOf(reviews.keySet()), zone, now, dayStartHour).forEach((date, sessions) -> {
            Map<FocusSessionEntry, String> titles = new HashMap<>();
            match(sessions, reviews.get(date), date, dayStartHour).forEach((session, review) -> {
                if (hasTitle(review)) titles.put(session, review.getTitle());
            });
            days.put(date, titles);
        });
        return days;
    }

    private static boolean hasTitle(SessionReview review) {
        return review.getTitle() != null && !review.getTitle().isBlank();
    }

    public SessionReviewResponse update(String key, SessionReviewUpdateRequest req,
                                         LocalDate date, ZoneId zone, Instant now,
                                         int dayStartHour) {
        FocusSessionEntry block = findBlock(key, date, zone, now, dayStartHour);
        SessionReview r = rowFor(date, block, statsService.getFocusSessions(date, zone, now, dayStartHour), dayStartHour);
        if (req.title() != null && !req.title().equals(Objects.requireNonNullElse(r.getTitle(), ""))) {
            blocks.rejectIfBilled(block.startedAt(), block.endedAt(), null, null);
            r.setTitle(req.title());
        }
        if (req.description() != null) r.setDescription(req.description());
        if (req.task() != null) r.setTask(req.task());
        if (req.project() != null) r.setProject(req.project());
        if (req.client() != null) r.setClient(req.client());
        if (req.category() != null) r.setOverrideCategory(req.category().isBlank() ? null : req.category());
        r.setUpdatedAt(Instant.now());
        SessionReview saved = repo.save(r);
        saved.markPersisted();
        return toResponse(saved.getBlockKey(), date, block, saved);
    }

    public SessionReviewResponse setStatus(String key, String status,
                                            LocalDate date, ZoneId zone, Instant now,
                                            int dayStartHour) {
        if (!java.util.Set.of("pending", "approved", "rejected").contains(status)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                "status must be pending|approved|rejected");
        }
        FocusSessionEntry block = findBlock(key, date, zone, now, dayStartHour);
        SessionReview r = rowFor(date, block, statsService.getFocusSessions(date, zone, now, dayStartHour), dayStartHour);
        r.setStatus(status);
        r.setUpdatedAt(Instant.now());
        SessionReview saved = repo.save(r);
        saved.markPersisted();
        return toResponse(saved.getBlockKey(), date, block, saved);
    }

    /** Store AI-generated title/description. Called by SessionInsightService. */
    public SessionReview upsertAiInsight(String key, LocalDate date, FocusSessionEntry block,
                                          String aiTitle, String aiDescription, String model) {
        SessionReview r = rowFor(date, block, List.of(block), 0);
        r.setAiTitle(aiTitle);
        r.setAiDescription(aiDescription);
        r.setAiModel(model);
        r.setAiGeneratedAt(Instant.now());
        r.setUpdatedAt(Instant.now());
        // If user hasn't edited a title/desc yet, promote AI values as the draft.
        if (!hasTitle(r) && !isBilled(block)) r.setTitle(aiTitle);
        if (r.getDescription() == null || r.getDescription().isBlank()) r.setDescription(aiDescription);
        SessionReview saved = repo.save(r);
        saved.markPersisted();
        return saved;
    }

    /** The title of billed time is a line of its statement, so it cannot change. */
    public boolean isBilled(FocusSessionEntry block) {
        return blocks.isBilled(block.startedAt(), block.endedAt());
    }

    public FocusSessionEntry findBlock(String key, LocalDate date, ZoneId zone, Instant now,
                                        int dayStartHour) {
        List<FocusSessionEntry> blocks = statsService.getFocusSessions(date, zone, now, dayStartHour);
        for (FocusSessionEntry b : blocks) {
            if (blockKey(date, b.startTime(), b.endTime(), b.name()).equals(key)) return b;
        }
        for (FocusSessionEntry b : blocks) {
            if (wasKeyOf(key, date, b)) return b;
        }
        throw new ResponseStatusException(HttpStatus.NOT_FOUND, "block not found for key " + key);
    }

    private static boolean wasKeyOf(String key, LocalDate date, FocusSessionEntry block) {
        LocalTime end = LocalTime.parse(block.endTime());
        for (LocalTime t = LocalTime.parse(block.startTime()); !t.equals(end); t = t.plusMinutes(1)) {
            if (blockKey(date, block.startTime(), t.toString(), block.name()).equals(key)) return true;
        }
        return false;
    }

    public static String blockKey(LocalDate date, String startTime, String endTime, String category) {
        String input = date + "|" + startTime + "|" + endTime + "|" + category;
        try {
            MessageDigest md = MessageDigest.getInstance("SHA-256");
            return HexFormat.of().formatHex(md.digest(input.getBytes(StandardCharsets.UTF_8)))
                .substring(0, 16);
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }

    private SessionReview rowFor(LocalDate date, FocusSessionEntry block, List<FocusSessionEntry> blocks, int dayStartHour) {
        String key = keyOf(date, block);
        return repo.findById(key).orElseGet(() -> {
            SessionReview earlier = match(blocks, repo.findByBlockDate(date), date, dayStartHour).get(block);
            return freshRow(key, date, block, earlier);
        });
    }

    private static String keyOf(LocalDate date, FocusSessionEntry block) {
        return blockKey(date, block.startTime(), block.endTime(), block.name());
    }

    private record Pair(FocusSessionEntry block, SessionReview review, int minutes) {}

    /** The exact session first. Then the largest shared time, so a title survives a new category or a moved start. */
    static Map<FocusSessionEntry, SessionReview> match(List<FocusSessionEntry> blocks, List<SessionReview> reviews,
                                                       LocalDate date, int dayStartHour) {
        List<Pair> pairs = new ArrayList<>();
        for (FocusSessionEntry block : blocks) {
            String key = keyOf(date, block);
            for (SessionReview review : reviews) {
                boolean isExact = key.equals(review.getBlockKey());
                int minutes = isExact ? Integer.MAX_VALUE : sharedMinutes(block, review, dayStartHour);
                if (minutes > 0) pairs.add(new Pair(block, review, minutes));
            }
        }
        pairs.sort(Comparator.comparingInt(Pair::minutes).reversed()
            .thenComparing(pair -> pair.review().getUpdatedAt(), Comparator.reverseOrder()));
        Map<FocusSessionEntry, SessionReview> matched = new HashMap<>();
        Set<String> used = new HashSet<>();
        for (Pair pair : pairs) {
            if (used.contains(pair.review().getBlockKey()) || matched.containsKey(pair.block())) continue;
            used.add(pair.review().getBlockKey());
            matched.put(pair.block(), pair.review());
        }
        return matched;
    }

    private static int sharedMinutes(FocusSessionEntry block, SessionReview review, int dayStartHour) {
        int blockStart = minuteOf(block.startTime(), dayStartHour);
        int reviewStart = minuteOf(review.getStartTime(), dayStartHour);
        int blockEnd = blockStart + Math.floorMod(minuteOf(block.endTime(), dayStartHour) - blockStart, 1440);
        int reviewEnd = reviewStart + Math.floorMod(minuteOf(review.getEndTime(), dayStartHour) - reviewStart, 1440);
        return Math.min(blockEnd, reviewEnd) - Math.max(blockStart, reviewStart);
    }

    private static int minuteOf(String time, int dayStartHour) {
        int hour = Integer.parseInt(time, 0, 2, 10);
        int minute = Integer.parseInt(time, 3, 5, 10);
        return Math.floorMod((hour - dayStartHour) * 60 + minute, 1440);
    }

    private SessionReview freshRow(String key, LocalDate date, FocusSessionEntry block, SessionReview earlier) {
        SessionReview r = new SessionReview();
        if (earlier != null) {
            r.setTitle(earlier.getTitle());
            r.setDescription(earlier.getDescription());
            r.setTask(earlier.getTask());
            r.setProject(earlier.getProject());
            r.setClient(earlier.getClient());
            r.setOverrideCategory(earlier.getOverrideCategory());
            r.setAiTitle(earlier.getAiTitle());
            r.setAiDescription(earlier.getAiDescription());
            r.setAiModel(earlier.getAiModel());
            r.setAiGeneratedAt(earlier.getAiGeneratedAt());
        }
        r.setBlockKey(key);
        r.setBlockDate(date);
        r.setStartTime(block.startTime());
        r.setEndTime(block.endTime());
        r.setCategory(block.name());
        r.setStatus("pending");
        r.setCreatedAt(Instant.now());
        r.setUpdatedAt(Instant.now());
        return r;
    }

    private SessionReviewResponse toResponse(String key, LocalDate date, FocusSessionEntry block,
                                              SessionReview stored) {
        List<AppTimeEntry> apps = block.apps().stream()
            .map(a -> new AppTimeEntry(a.appName(), a.bundleId(), a.totalSeconds()))
            .toList();
        // Effective category: user override wins over derived.
        String effectiveCategory = stored != null && stored.getOverrideCategory() != null
            ? stored.getOverrideCategory()
            : block.name();
        return new SessionReviewResponse(
            key,
            date.toString(),
            block.startTime(),
            block.endTime(),
            block.durationSeconds(),
            effectiveCategory,
            stored != null ? stored.getTitle() : null,
            stored != null ? stored.getDescription() : null,
            stored != null ? stored.getTask() : null,
            stored != null ? stored.getProject() : null,
            stored != null ? stored.getClient() : null,
            stored != null ? stored.getStatus() : "pending",
            stored != null ? stored.getAiTitle() : null,
            stored != null ? stored.getAiDescription() : null,
            stored != null && stored.getAiGeneratedAt() != null
                ? stored.getAiGeneratedAt().toString() : null,
            apps,
            block.categories(),
            block.topDomains()
        );
    }
}
