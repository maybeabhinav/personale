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

    /** A session without a longest time comes from a tracker that sends nothing while a window stays in front. */
    private static final Duration MAX_ACTIVE_SESSION = Duration.ofHours(4);
    private static final Duration YOUNG_SESSION = Duration.ofMinutes(15);
    /** The length of a session whose end nobody knows, so a crash adds at most this time. */
    private static final Duration UNKNOWN_END = Duration.ofMinutes(5);
    private static final long DEDUPE_WINDOW_SECONDS = 2;
    private static final long MIN_AWAY_SECONDS = 60;

    private final Instant listeningSince = Instant.now();
    /** Null until the first event after a server start. */
    private volatile Instant lastEventAt;

    private static Instant cappedEnd(AppSession session, Instant proposedEnd) {
        if (proposedEnd.isBefore(session.getStartedAt())) return session.getStartedAt();
        return isTooLong(session, proposedEnd) ? unknownEnd(session) : proposedEnd;
    }

    private static Instant unknownEnd(AppSession session) {
        return session.getStartedAt().plus(UNKNOWN_END);
    }

    private static boolean isTooLong(AppSession session, Instant end) {
        Duration longest = session.getMaxSeconds() == null ? MAX_ACTIVE_SESSION : Duration.ofSeconds(session.getMaxSeconds());
        return Duration.between(session.getStartedAt(), end).compareTo(longest) > 0;
    }

    /** Called after the commit, so an event that was not stored does not count. */
    public void heard() {
        lastEventAt = Instant.now();
    }

    /** While the server was down it could hear nothing, so the silence starts with the server at the earliest. */
    public TrackingState state(Instant now) {
        Instant last = lastEventAt != null ? lastEventAt : repository.findLastTrackerEvent().orElse(null);
        boolean isOpen = repository.readActiveSession().isPresent();
        if (last == null) return new TrackingState(null, null, isOpen);
        Instant silentSince = last.isAfter(listeningSince) ? last : listeningSince;
        return new TrackingState(last.truncatedTo(ChronoUnit.MILLIS), Math.max(0, Duration.between(silentSince, now).getSeconds()), isOpen);
    }

    @PostConstruct
    public void closeOrphanedSessions() {
        Instant now = Instant.now();
        repository.readActiveSession().filter(orphan -> orphan.getMaxSeconds() != null ? isTooLong(orphan, now)
            : Duration.between(orphan.getStartedAt(), now).compareTo(YOUNG_SESSION) >= 0).ifPresent(this::guessEnd);
    }

    /** Ends a session whose tracker crashed or sleeps. */
    @Scheduled(fixedDelay = 60_000, initialDelay = 60_000)
    @Transactional
    public void capStaleActiveSessions() {
        Instant now = Instant.now();
        if (lastEventAt != null && lastEventAt.isAfter(now.minus(Duration.ofMinutes(1)))) return;
        repository.findActiveSession().filter(active -> active.getEndedAt() == null && isTooLong(active, now)).ifPresent(this::guessEnd);
    }

    /** What the Linux tracker sends later about this session is exact and wins. */
    private void guessEnd(AppSession session) {
        session.setEndedAt(unknownEnd(session));
        session.setEndGuessed(session.getMaxSeconds() != null);
        repository.save(session);
        log.warn("The end of {} (started {}) is not known, ended at {}", session.getAppName(), session.getStartedAt(), session.getEndedAt());
    }

    /** Time that was added after a guessed end stays as it is. */
    private void end(AppSession session, Instant proposedEnd) {
        Instant end = cappedEnd(session, proposedEnd);
        session.setEndedAt(session.isEndGuessed() ? repository.findNextStart(session.getStartedAt()).filter(end::isAfter).orElse(end) : end);
        session.setEndGuessed(false);
        repository.save(session);
    }

    /**
     * The tracker learns some minutes later that the last input was before the session, so what it reported since then does not count.
     * It names the session that it closes. A close without a name for a tracked session comes from a tracker that has just started after a crash.
     */
    @Transactional
    public void closeActiveSession(Instant closedAt, String bundleId, Instant sessionStartedAt) {
        repository.findActiveSession().ifPresent(active -> {
            boolean isNamed = bundleId != null && sessionStartedAt != null;
            if (isNamed && !(bundleId.equals(active.getBundleId()) && sessionStartedAt.equals(active.getStartedAt()))) {
                log.info("Rejecting stale close for {} (started {}), active is {} (started {})",
                    bundleId, sessionStartedAt, active.getBundleId(), active.getStartedAt());
                return;
            }
            if (closedAt.isBefore(active.getStartedAt())) {
                if (sessionStartedAt == null) return;
                repository.findTrackedBetween(closedAt, active.getStartedAt()).forEach(earlier -> end(earlier, closedAt));
            }
            boolean isUnknown = !isNamed && active.getMaxSeconds() != null && closedAt.isAfter(unknownEnd(active));
            end(active, isUnknown ? unknownEnd(active) : closedAt);
            log.info("Closed active session: {} at {}", active.getAppName(), active.getEndedAt());
        });
    }

    /** Only the parts that no away time covers yet. Away time that became offline work is still the same away time. */
    @Transactional
    public void recordIdleBlock(Instant start, Instant end) {
        Instant at = start;
        for (AppSession known : repository.findSessionsOverlapping(start, end)) {
            if (!BreakService.isBreak(known) || known.getEndedAt() == null) continue;
            saveIdle(at, known.getStartedAt());
            at = ClientBlockService.latest(at, known.getEndedAt());
        }
        saveIdle(at, end);
    }

    private void saveIdle(Instant start, Instant end) {
        if (Duration.between(start, end).getSeconds() >= MIN_AWAY_SECONDS) repository.save(AppSession.idleBlock(start, end));
    }

    @Transactional
    public void saveTitleChange(TitleChangeEvent event) {
        if (event.bundleId() == null || event.bundleId().isBlank() || event.timestamp() == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "bundleId and timestamp are required");
        }
        Instant at = Instant.parse(event.timestamp());
        if (titlePolicy.hidesApp(event.appName(), event.bundleId())) return;
        titleEvents.save(new TitleEvent(null, event.bundleId(), event.windowTitle(), event.enrichedContext(), at));
    }

    /** The same event sent twice counts once. */
    @Transactional
    public AppSession saveEvent(AppSwitchEvent event) {
        Instant eventTime = Instant.parse(event.timestamp());
        checkLongest(event.maxSeconds());
        var existing = repository.findActiveSession();
        if (repository.hasSession(event.bundleId(), eventTime)) return existing.orElse(null);
        if (existing.isPresent()) {
            AppSession active = existing.get();
            boolean sameBundleId = event.bundleId() != null && event.bundleId().equals(active.getBundleId());
            boolean tooClose = Math.abs(Duration.between(active.getStartedAt(), eventTime).getSeconds()) <= DEDUPE_WINDOW_SECONDS;
            if (sameBundleId && tooClose) return active;
            end(active, eventTime);
        }

        boolean hideTitle = titlePolicy.hidesApp(event.appName(), event.bundleId());
        AppSession session = new AppSession(event.appName(), event.bundleId(), hideTitle ? null : event.windowTitle(), eventTime);
        session.setEnrichedContext(hideTitle ? null : event.enrichedContext());
        session.setMaxSeconds(event.maxSeconds());
        try {
            return repository.save(session);
        } catch (DuplicateKeyException e) {
            log.warn("Concurrent active session detected, closing and retrying: {}", event.appName());
            repository.findActiveSession().ifPresent(stale -> end(stale, eventTime));
            return repository.save(session);
        }
    }

    private static void checkLongest(Integer maxSeconds) {
        if (maxSeconds != null && (maxSeconds < UNKNOWN_END.toSeconds() || maxSeconds > MAX_ACTIVE_SESSION.toSeconds())) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                "maxSeconds must be " + UNKNOWN_END.toSeconds() + " to " + MAX_ACTIVE_SESSION.toSeconds());
        }
    }
}
