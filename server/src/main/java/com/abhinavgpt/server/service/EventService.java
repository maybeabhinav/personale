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

    /**
     * A session that would be too long misses an event, which can still come late, so its end stays a guess.
     * A tracker that reports a window only once cannot say that a guess was too short.
     */
    private void end(AppSession session, Instant proposedEnd) {
        Instant end = ClientBlockService.latest(session.getStartedAt(), beforeNext(session, proposedEnd));
        boolean isTooLong = isTooLong(session, end);
        if (isTooLong) end = lastSeen(session, end, null);
        if (session.isEndGuessed() && session.getMaxSeconds() == null) end = ClientBlockService.earliest(end, session.getEndedAt());
        if (end.equals(session.getEndedAt()) && session.isEndGuessed() == isTooLong) return;
        session.setEndedAt(end);
        session.setEndGuessed(isTooLong);
        repository.save(session);
    }

    /**
     * A close without a name ends a session of a tracker that crashed, at its last sign of life. Without that sign the end is a guess.
     * A close of a session whose start was refused is refused too, so the tracker keeps both and sends them again in order.
     */
    @Transactional
    public void closeActiveSession(Instant closedAt, String bundleId, Instant sessionStartedAt, Instant aliveAt) {
        if (bundleId != null && sessionStartedAt != null) {
            close(repository.findSession(bundleId, sessionStartedAt).orElseThrow(
                () -> new ResponseStatusException(HttpStatus.BAD_REQUEST, "no session of " + bundleId + " started at " + sessionStartedAt)), closedAt);
            return;
        }
        repository.findActiveSession().filter(session -> !closedAt.isBefore(session.getStartedAt())).ifPresent(session -> {
            boolean isOpen = session.getEndedAt() == null;
            if (session.getMaxSeconds() == null) end(session, closedAt);
            else if (aliveAt == null && isOpen) guessEnd(session, closedAt);
            else if (aliveAt != null && (isOpen || repository.findNextStart(session.getStartedAt()).isEmpty())) end(session, lastSeen(session, closedAt, aliveAt));
        });
    }

    /**
     * The tracker learns some minutes later that the last input was before the session, so what it reported since then does not count.
     * A single action on another device can still get the time up to the next one, which can come late. Only an away time from there ends it.
     */
    private void close(AppSession named, Instant closedAt) {
        if (ActivityTimeService.isRemote(named) && closedAt.equals(named.getStartedAt())) {
            if (named.getEndedAt() != null) return;
            named.setEndedAt(closedAt);
            named.setEndGuessed(true);
            repository.save(named);
            return;
        }
        if (closedAt.isBefore(named.getStartedAt())) {
            repository.findTrackedBetween(closedAt, named.getStartedAt()).forEach(earlier -> end(earlier, closedAt));
        }
        end(named, closedAt);
        log.info("Closed session: {} at {}", named.getAppName(), named.getEndedAt());
    }

    /** Only the parts that no away time covers yet. Away time that became offline work is still the same away time. */
    @Transactional
    public void recordIdleBlock(Instant start, Instant end, boolean isPause) {
        repository.findActiveSession().filter(session -> session.isEndGuessed() && session.getStartedAt().isBefore(start) && session.getEndedAt().isAfter(start))
            .ifPresent(session -> end(session, start));
        repository.findTrackedFrom(start).forEach(session -> end(session, start));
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
        if (titlePolicy.hidesApp(event.appName(), event.bundleId()) || titleEvents.isKnown(event.bundleId(), event.windowTitle(), at)) return;
        titleEvents.save(new TitleEvent(null, event.bundleId(), event.windowTitle(), event.enrichedContext(), event.threadId(), at));
    }

    /** The same event sent twice counts once, except for a single action on another device: the tracker opens it again when the next action comes. */
    @Transactional
    public AppSession saveEvent(AppSwitchEvent event) {
        Instant eventTime = Instant.parse(event.timestamp());
        checkLongest(event.maxSeconds());
        var existing = repository.findActiveSession();
        Optional<AppSession> known = repository.findSession(event.bundleId(), eventTime);
        if (known.isPresent()) return repeated(known.get());
        if (existing.isPresent()) {
            AppSession active = existing.get();
            boolean sameBundleId = event.bundleId() != null && event.bundleId().equals(active.getBundleId());
            boolean isSameWindow = sameBundleId && event.isPrivate() == active.isPrivateWindow();
            boolean tooClose = Math.abs(Duration.between(active.getStartedAt(), eventTime).getSeconds()) <= DEDUPE_WINDOW_SECONDS;
            if (isSameWindow && tooClose && event.maxSeconds() == null) return active;
            boolean isLate = eventTime.isBefore(active.getStartedAt());
            if (isLate) return saveLate(event, eventTime);
            end(active, eventTime);
        }
        boolean isOver = event.maxSeconds() != null && repository.findNextStart(eventTime).filter(next -> !next.isAfter(Instant.now())).isPresent();
        if (isOver) return saveLate(event, eventTime);

        return repository.save(sessionOf(event, eventTime));
    }

    /** The next action on another device came soon enough, so the time since the action before counts. When that is late, the next event ends it. */
    private AppSession repeated(AppSession known) {
        Instant start = known.getStartedAt();
        if (!ActivityTimeService.isRemote(known) || !start.equals(known.getEndedAt())) {
            repository.findGuessedBefore(start).ifPresent(before -> end(before, start));
            return known;
        }
        boolean isLate = repository.readActiveSession().isPresent() || repository.findNextStart(start).isPresent();
        known.setEndGuessed(isLate);
        if (!isLate) known.setEndedAt(null);
        return repository.save(known);
    }

    /** An event from before the newest session ends where the next one begins. When that is too long, the end is a guess until the next late event tells it. */
    private AppSession saveLate(AppSwitchEvent event, Instant eventTime) {
        repository.findGuessedBefore(eventTime).ifPresent(before -> end(before, eventTime));
        AppSession session = sessionOf(event, eventTime);
        end(session, repository.findNextStart(eventTime).orElse(eventTime));
        if (!ActivityTimeService.isRemote(session)) return session;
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
