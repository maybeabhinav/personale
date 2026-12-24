package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.AppSwitchEvent;
import com.abhinavgpt.server.dto.TitleChangeEvent;
import com.abhinavgpt.server.dto.TrackingState;
import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.entity.TitleEvent;
import com.abhinavgpt.server.repository.AppSessionRepository;
import com.abhinavgpt.server.repository.TitleEventRepository;
import jakarta.annotation.PostConstruct;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.time.Duration;
import java.time.Instant;
import java.time.temporal.ChronoUnit;

@Service
public class EventService {

    private static final Logger log = LoggerFactory.getLogger(EventService.class);
    private final AppSessionRepository repository;
    private final TitleEventRepository titleEvents;
    private final TitlePolicy titlePolicy;

    public EventService(AppSessionRepository repository, TitleEventRepository titleEvents,
                        TitlePolicy titlePolicy) {
        this.repository = repository;
        this.titleEvents = titleEvents;
        this.titlePolicy = titlePolicy;
    }

    // Cap recovered orphan sessions at this duration past their start.
    // Real focus sessions rarely exceed 4h without an app switch; anything
    // beyond is almost certainly a crashed Swift app that never closed.
    // The Linux tracker repeats an unchanged window and says how long that can take.
    private static final Duration MAX_ACTIVE_SESSION = Duration.ofHours(4);
    // Fallback duration applied to an orphan when we have no signal of real activity.
    /** The Linux tracker reports an unchanged window every 10 minutes. A younger session is still alive after a server restart. */
    private static final Duration LONGEST_SILENCE = Duration.ofMinutes(15);
    private static final Duration ORPHAN_RECOVERY_DURATION = Duration.ofMinutes(5);

    private static Instant cappedEnd(AppSession active, Instant proposedEnd) {
        if (proposedEnd.isBefore(active.getStartedAt())) return active.getStartedAt();
        return isTooLong(active, proposedEnd) ? active.getStartedAt().plus(ORPHAN_RECOVERY_DURATION) : proposedEnd;
    }

    private static boolean isTooLong(AppSession active, Instant end) {
        Duration longest = active.getMaxSeconds() == null ? MAX_ACTIVE_SESSION : Duration.ofSeconds(active.getMaxSeconds());
        return Duration.between(active.getStartedAt(), end).compareTo(longest) > 0;
    }

    /** Null until the first event after a server start. */
    private volatile Instant lastEventAt;

    public TrackingState state(Instant now) {
        Instant last = lastEventAt != null ? lastEventAt : repository.findLastTrackerEvent().orElse(null);
        return new TrackingState(last == null ? null : last.truncatedTo(ChronoUnit.MILLIS), last == null ? null : Math.max(0, Duration.between(last, now).getSeconds()),
            repository.readActiveSession().isPresent());
    }

    /** A live tracker sends what happened while the server was down, so only a session without a longest time ends here. */
    @PostConstruct
    @Transactional
    public void closeOrphanedSessions() {
        repository.findActiveSession().ifPresent(orphan -> {
            Instant now = Instant.now();
            if (orphan.getMaxSeconds() != null || Duration.between(orphan.getStartedAt(), now).compareTo(LONGEST_SILENCE) < 0) return;
            Instant end = orphan.getStartedAt().plus(ORPHAN_RECOVERY_DURATION);
            orphan.setEndedAt(end);
            repository.save(orphan);
            log.info("Closed orphaned session on startup: {} (started {}, capped at {})",
                orphan.getAppName(), orphan.getStartedAt(), end);
        });
    }

    /** Runs every 5 min. Caps an active session that is too long while no events arrive;
     *  protects against Swift AppTracker crashing/sleeping without sending close. */
    @Scheduled(fixedDelay = 5 * 60 * 1000L, initialDelay = 5 * 60 * 1000L)
    @Transactional
    public void capStaleActiveSessions() {
        Instant now = Instant.now();
        if (lastEventAt != null && lastEventAt.isAfter(now.minus(Duration.ofMinutes(1)))) return;
        repository.findActiveSession().ifPresent(active -> {
            if (!isTooLong(active, now)) return;
            Instant end = active.getStartedAt().plus(ORPHAN_RECOVERY_DURATION);
            active.setEndedAt(end);
            repository.save(active);
            log.warn("Auto-capped stale active session {} (started {}, age {}) → ended {}",
                active.getAppName(), active.getStartedAt(), Duration.between(active.getStartedAt(), now), end);
        });
    }

    /** The tracker learns some minutes later that the last input was before the session, so what it reported since then does not count. */
    @Transactional
    public void closeActiveSession(Instant closedAt, String bundleId, Instant sessionStartedAt) {
        lastEventAt = Instant.now();
        repository.findActiveSession().ifPresent(active -> {
            // If both identity fields are provided, verify they match the active session
            if (bundleId != null && sessionStartedAt != null) {
                boolean bundleMatch = bundleId.equals(active.getBundleId());
                boolean startMatch = sessionStartedAt.equals(active.getStartedAt());
                if (!bundleMatch || !startMatch) {
                    log.info("Rejecting stale close for {} (started {}) — active is {} (started {})",
                        bundleId, sessionStartedAt, active.getBundleId(), active.getStartedAt());
                    return;
                }
            }
            if (closedAt.isBefore(active.getStartedAt())) {
                if (sessionStartedAt == null) return;
                repository.findTrackedAfter(closedAt).forEach(earlier -> {
                    earlier.setEndedAt(cappedEnd(earlier, closedAt));
                    repository.save(earlier);
                });
            }
            Instant endTime = cappedEnd(active, closedAt);
            active.setEndedAt(endTime);
            repository.save(active);
            log.info("Closed active session: {} at {}", active.getAppName(), endTime);
        });
    }

    @Transactional
    public AppSession recordIdleBlock(Instant start, Instant end) {
        lastEventAt = Instant.now();
        if (Duration.between(start, end).getSeconds() < 60) {
            log.debug("Skipping idle block shorter than 60s: {} → {}", start, end);
            return null;
        }
        return repository.hasAwayTime(start) ? null : repository.save(AppSession.idleBlock(start, end));
    }

    @Transactional
    public void saveTitleChange(TitleChangeEvent event) {
        if (event.bundleId() == null || event.bundleId().isBlank() || event.timestamp() == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "bundleId and timestamp are required");
        }
        Instant at = Instant.parse(event.timestamp());
        lastEventAt = Instant.now();
        if (titlePolicy.hidesApp(event.appName(), event.bundleId())) return;
        titleEvents.save(new TitleEvent(null, event.bundleId(), event.windowTitle(), event.enrichedContext(), at));
    }

    private static final long DEDUPE_WINDOW_SECONDS = 2;

    @Transactional
    public AppSession saveEvent(AppSwitchEvent event) {
        Instant eventTime = Instant.parse(event.timestamp());
        lastEventAt = Instant.now();

        // Idempotency: skip if same bundle and timestamp within 2s of active session
        var existing = repository.findActiveSession();
        if (repository.hasSession(event.bundleId(), eventTime)) return existing.orElse(null);
        if (existing.isPresent()) {
            AppSession active = existing.get();
            boolean sameBundleId = event.bundleId() != null
                && event.bundleId().equals(active.getBundleId());
            boolean tooClose = Math.abs(
                Duration.between(active.getStartedAt(), eventTime).getSeconds()
            ) <= DEDUPE_WINDOW_SECONDS;
            if (sameBundleId && tooClose) {
                log.debug("Skipping duplicate event: {} at {} (active since {})",
                    event.appName(), eventTime, active.getStartedAt());
                return active;
            }

            // Close the currently active session, capping orphan ages so a crashed
            // tracker doesn't produce multi-day fake sessions on resume.
            Instant endTime = cappedEnd(active, eventTime);
            active.setEndedAt(endTime);
            repository.save(active);
        }

        // Open a new session — retry once if a concurrent request just inserted an active session
        boolean hideTitle = titlePolicy.hidesApp(event.appName(), event.bundleId());
        AppSession session = new AppSession(
            event.appName(),
            event.bundleId(),
            hideTitle ? null : event.windowTitle(),
            eventTime
        );
        session.setEnrichedContext(hideTitle ? null : event.enrichedContext());
        session.setMaxSeconds(event.maxSeconds());
        try {
            return repository.save(session);
        } catch (DuplicateKeyException e) {
            // Another concurrent request created an active session; close it first, then retry
            log.warn("Concurrent active session detected, closing and retrying: {}", event.appName());
            repository.findActiveSession().ifPresent(stale -> {
                Instant endTime = cappedEnd(stale, eventTime);
                stale.setEndedAt(endTime);
                repository.save(stale);
            });
            return repository.save(session);
        }
    }
}
