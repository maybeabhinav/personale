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
import org.springframework.http.HttpStatus;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.time.Duration;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.Optional;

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
    private static final Duration SHORTEST_MAX = Duration.ofMinutes(5);
    /** The longest guess for a tracker that reports a window only once. */
    private static final Duration UNKNOWN_END = Duration.ofMinutes(5);
    private static final long DEDUPE_WINDOW_SECONDS = 2;
    private static final long MIN_AWAY_SECONDS = 60;

    private final Instant listeningSince = Instant.now();
    /** Null until the first event after a server start. */
    private volatile Instant lastEventAt;

    private Instant cappedEnd(AppSession session, Instant proposedEnd) {
        if (proposedEnd.isBefore(session.getStartedAt())) return session.getStartedAt();
        return isTooLong(session, proposedEnd) ? lastSeen(session, proposedEnd, null) : proposedEnd;
    }

    /** The last sign of life of the tracker in this session: its start, a new title, or what the tracker noted before it crashed. */
    private Instant lastSeen(AppSession session, Instant until, Instant aliveAt) {
        Instant start = session.getStartedAt();
        if (session.getMaxSeconds() == null) return ClientBlockService.earliest(until, start.plus(UNKNOWN_END));
        Instant title = titleEvents.findLast(session.getBundleId(), start, until).orElse(start);
        return aliveAt == null || aliveAt.isAfter(until) ? title : ClientBlockService.latest(title, aliveAt);
    }

    /** Nothing goes on after the next recorded event. */
    private Instant beforeNext(AppSession session, Instant end) {
        return repository.findNextStart(session.getStartedAt()).filter(end::isAfter).orElse(end);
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
            : Duration.between(orphan.getStartedAt(), now).compareTo(YOUNG_SESSION) >= 0).ifPresent(orphan -> guessEnd(orphan, now));
    }

    /** Ends a session whose tracker crashed or sleeps. */
    @Scheduled(fixedDelay = 60_000, initialDelay = 60_000)
    @Transactional
    public void capStaleActiveSessions() {
        Instant now = Instant.now();
        if (lastEventAt != null && lastEventAt.isAfter(now.minus(Duration.ofMinutes(1)))) return;
        repository.findActiveSession().filter(active -> active.getEndedAt() == null && isTooLong(active, now)).ifPresent(active -> guessEnd(active, now));
    }

    /** What the tracker sends later about this session wins. */
    private void guessEnd(AppSession session, Instant now) {
        session.setEndedAt(beforeNext(session, lastSeen(session, now, null)));
        session.setEndGuessed(true);
        repository.save(session);
        log.warn("The end of {} (started {}) is not known, ended at {}", session.getAppName(), session.getStartedAt(), session.getEndedAt());
    }

    /** A tracker that reports a window only once cannot say that a guess was too short. */
    private void end(AppSession session, Instant proposedEnd) {
        Instant end = cappedEnd(session, proposedEnd);
        if (session.isEndGuessed() && session.getMaxSeconds() == null) end = ClientBlockService.earliest(end, session.getEndedAt());
        session.setEndedAt(beforeNext(session, end));
        session.setEndGuessed(false);
        repository.save(session);
    }

    /**
     * The tracker learns some minutes later that the last input was before the session, so what it reported since then does not count.
     * It names the session that it closes. A close without a name for a tracked session comes from a tracker that has just started after a crash.
     */
    @Transactional
    public void closeActiveSession(Instant closedAt, String bundleId, Instant sessionStartedAt, Instant aliveAt) {
        repository.findActiveSession().ifPresent(active -> {
            boolean isNamed = bundleId != null && sessionStartedAt != null;
            if (isNamed && !(bundleId.equals(active.getBundleId()) && sessionStartedAt.equals(active.getStartedAt()))) {
                log.info("Rejecting stale close for {} (started {}), active is {} (started {})",
                    bundleId, sessionStartedAt, active.getBundleId(), active.getStartedAt());
                repository.findGuessedBefore(closedAt).filter(late -> bundleId.equals(late.getBundleId()) && sessionStartedAt.equals(late.getStartedAt()))
                    .ifPresent(late -> end(late, closedAt));
                return;
            }
            if (closedAt.isBefore(active.getStartedAt())) {
                if (sessionStartedAt == null) return;
                repository.findTrackedBetween(closedAt, active.getStartedAt()).forEach(earlier -> end(earlier, closedAt));
            }
            boolean isUnknown = !isNamed && active.getMaxSeconds() != null;
            end(active, isUnknown ? lastSeen(active, closedAt, aliveAt) : closedAt);
            log.info("Closed active session: {} at {}", active.getAppName(), active.getEndedAt());
        });
    }

    /** Only the parts that no away time covers yet. Away time that became offline work is still the same away time. */
    @Transactional
    public void recordIdleBlock(Instant start, Instant end, boolean isPause) {
        repository.findActiveSession().filter(session -> session.isEndGuessed() && session.getStartedAt().isBefore(start) && session.getEndedAt().isAfter(start))
            .ifPresent(session -> end(session, start));
        Instant at = start;
        for (AppSession known : repository.findSessionsOverlapping(start, end)) {
            if (!BreakService.isBreak(known) || known.getEndedAt() == null) continue;
            saveIdle(at, known.getStartedAt(), isPause);
            at = ClientBlockService.latest(at, known.getEndedAt());
        }
        saveIdle(at, end, isPause);
    }

    private void saveIdle(Instant start, Instant end, boolean isPause) {
        if (Duration.between(start, end).getSeconds() < MIN_AWAY_SECONDS) return;
        AppSession idle = AppSession.idleBlock(start, end);
        if (isPause) idle.setPause(ShortPauseService.OPEN);
        repository.save(idle);
    }

    @Transactional
    public void saveTitleChange(TitleChangeEvent event) {
        if (event.bundleId() == null || event.bundleId().isBlank() || event.timestamp() == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "bundleId and timestamp are required");
        }
        Instant at = Instant.parse(event.timestamp());
        if (titlePolicy.hidesApp(event.appName(), event.bundleId())) return;
        titleEvents.save(new TitleEvent(null, event.bundleId(), event.windowTitle(), event.enrichedContext(), event.threadId(), at));
    }

    /** The same event sent twice counts once, except for a single action on another device: the tracker opens it again when the next action comes. */
    @Transactional
    public AppSession saveEvent(AppSwitchEvent event) {
        Instant eventTime = Instant.parse(event.timestamp());
        checkLongest(event.maxSeconds());
        var existing = repository.findActiveSession();
        Optional<AppSession> point = existing.isEmpty() ? repository.findLastPoint(event.bundleId(), eventTime) : Optional.empty();
        if (point.isPresent()) return goOn(point.get());
        if (repository.hasSession(event.bundleId(), eventTime)) return existing.orElse(null);
        if (existing.isPresent()) {
            AppSession active = existing.get();
            boolean sameBundleId = event.bundleId() != null && event.bundleId().equals(active.getBundleId());
            boolean isSameWindow = sameBundleId && event.isPrivate() == active.isPrivateWindow();
            boolean tooClose = Math.abs(Duration.between(active.getStartedAt(), eventTime).getSeconds()) <= DEDUPE_WINDOW_SECONDS;
            if (isSameWindow && tooClose) return active;
            boolean isLate = eventTime.isBefore(active.getStartedAt());
            if (isLate) return saveLate(event, eventTime);
            end(active, eventTime);
        }
        boolean isOver = event.maxSeconds() != null && repository.findNextStart(eventTime).filter(next -> !next.isAfter(Instant.now())).isPresent();
        if (isOver) return saveLate(event, eventTime);

        return repository.save(sessionOf(event, eventTime));
    }

    /** The next action on another device came soon enough, so the time since the action before counts. */
    private AppSession goOn(AppSession point) {
        point.setEndedAt(null);
        return repository.save(point);
    }

    /** An event from before the newest session ends where the next one begins. When that is too long, the end is a guess until the next late event tells it. */
    private AppSession saveLate(AppSwitchEvent event, Instant eventTime) {
        repository.findGuessedBefore(eventTime).ifPresent(before -> end(before, eventTime));
        AppSession session = sessionOf(event, eventTime);
        Instant next = repository.findNextStart(eventTime).orElse(eventTime);
        end(session, next);
        if (!isTooLong(session, next)) return session;
        session.setEndGuessed(true);
        return repository.save(session);
    }

    private AppSession sessionOf(AppSwitchEvent event, Instant eventTime) {
        boolean hideTitle = event.isPrivate() || titlePolicy.hidesApp(event.appName(), event.bundleId());
        AppSession session = new AppSession(event.appName(), event.bundleId(), hideTitle ? null : event.windowTitle(), eventTime);
        session.setEnrichedContext(hideTitle ? null : event.enrichedContext());
        session.setThreadId(hideTitle ? null : event.threadId());
        session.setMaxSeconds(event.maxSeconds());
        session.setPrivateWindow(event.isPrivate());
        return session;
    }

    private static void checkLongest(Integer maxSeconds) {
        if (maxSeconds != null && (maxSeconds < SHORTEST_MAX.toSeconds() || maxSeconds > MAX_ACTIVE_SESSION.toSeconds())) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                "maxSeconds must be " + SHORTEST_MAX.toSeconds() + " to " + MAX_ACTIVE_SESSION.toSeconds());
        }
    }
}
