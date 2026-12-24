package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ClientBlockRequest;
import com.abhinavgpt.server.dto.PomodoroSessionResponse;
import com.abhinavgpt.server.dto.PomodoroStartRequest;
import com.abhinavgpt.server.dto.TimeRange;
import com.abhinavgpt.server.entity.PomodoroSession;
import com.abhinavgpt.server.repository.ClientWorkRepository;
import com.abhinavgpt.server.repository.PomodoroGivenRepository;
import com.abhinavgpt.server.repository.PomodoroSessionRepository;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.HttpStatus;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.Optional;

@Service
public class PomodoroService {

    private static final int MAX_SECONDS = 12 * 3600;

    private final PomodoroSessionRepository repo;
    private final PomodoroGivenRepository givenTime;
    private final ClientReportService reports;
    private final ClientBlockService blocks;
    private final ClientWorkRepository work;

    public PomodoroService(PomodoroSessionRepository repo, PomodoroGivenRepository givenTime, ClientReportService reports, ClientBlockService blocks,
                           ClientWorkRepository work) {
        this.work = work;
        this.repo = repo;
        this.givenTime = givenTime;
        this.reports = reports;
        this.blocks = blocks;
    }

    @Transactional
    public PomodoroSessionResponse start(PomodoroStartRequest req) {
        String goal = req.goal() == null || req.goal().isBlank()
            ? "Untitled session" : req.goal().trim();
        int target = req.targetSeconds() != null && req.targetSeconds() > 0
            ? req.targetSeconds() : 25 * 60;
        if (target > MAX_SECONDS) throw tooLong();
        if (req.client() != null && req.client().length() > ClientNames.MAX_LENGTH) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "the client name is too long");
        }
        stillRunning();
        PomodoroSession s = new PomodoroSession(goal, now(), target);
        s.setClient(req.client() == null || req.client().isBlank() ? null : req.client().trim());
        try {
            return toResponse(repo.save(s));
        } catch (DataIntegrityViolationException alreadyRunning) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "a focus session is already running");
        }
    }

    @Transactional
    public PomodoroSessionResponse extend(Long id, int minutes) {
        PomodoroSession session = repo.lock(id).filter(PomodoroService::isRunning).orElseThrow(
            () -> new ResponseStatusException(HttpStatus.NOT_FOUND, "no running session with this id"));
        if (minutes < 1 || minutes > (MAX_SECONDS - session.getTargetSeconds()) / 60) throw tooLong();
        session.setTargetSeconds(session.getTargetSeconds() + minutes * 60);
        return toResponse(repo.save(session));
    }

    /** A session that has ended already keeps its end. The app and the server can end it at the same moment. */
    @Transactional
    public PomodoroSessionResponse end(Long id, boolean discard) {
        PomodoroSession s = repo.lock(id).orElseThrow(
            () -> new ResponseStatusException(HttpStatus.NOT_FOUND, "session not found"));
        if (!isRunning(s)) return discard ? discardEnded(s) : toResponse(s);
        Instant now = now();
        Instant end = plannedEnd(s).isBefore(now) ? plannedEnd(s) : now;
        if (!discard) return complete(s, end);
        if (s.getClient() != null) leaveToWork(new TimeRange(s.getStartedAt(), end));
        return close(s, end, "discarded");
    }

    /** The running session, whatever day it started on. */
    @Transactional
    public Optional<PomodoroSessionResponse> active() {
        return stillRunning().map(this::toResponse);
    }

    /** Ends the session whose time is over. No app needs to run for this. */
    @Scheduled(fixedDelay = 20_000, initialDelay = 5_000)
    @Transactional
    public void endFinished() {
        stillRunning();
    }

    private Optional<PomodoroSession> stillRunning() {
        Optional<PomodoroSession> running = repo.lockRunning();
        if (running.isEmpty() || plannedEnd(running.get()).isAfter(now())) return running;
        complete(running.get(), plannedEnd(running.get()));
        return Optional.empty();
    }

    @Transactional
    public List<PomodoroSessionResponse> list(LocalDate date, ZoneId zone, int dayStartHour) {
        return startedBetween(date, date, zone, dayStartHour);
    }

    /** The sessions of several days, the oldest first. */
    @Transactional
    public List<PomodoroSessionResponse> list(LocalDate from, LocalDate to, ZoneId zone, int dayStartHour) {
        ActivityTimeService.checkRange(from, to);
        return startedBetween(from, to, zone, dayStartHour).reversed();
    }

    private List<PomodoroSessionResponse> startedBetween(LocalDate from, LocalDate to, ZoneId zone, int dayStartHour) {
        stillRunning();
        return repo.findByStartedAtBetween(ActivityTimeService.startOf(from, zone, dayStartHour),
            ActivityTimeService.startOf(to.plusDays(1), zone, dayStartHour)).stream().map(this::toResponse).toList();
    }

    /** The start of the running session that will give its open time to a client. */
    @Transactional
    public Optional<Instant> clientTimeSince() {
        return stillRunning().filter(session -> session.getClient() != null).map(PomodoroSession::getStartedAt);
    }

    private PomodoroSessionResponse complete(PomodoroSession session, Instant end) {
        if (session.getClient() != null) {
            givenTime.save(session.getId(), blocks.give(() -> reports.openRanges(session.getStartedAt(), end, session.getClient(), null)));
        }
        return close(session, end, "completed");
    }

    private PomodoroSessionResponse discardEnded(PomodoroSession session) {
        blocks.takeBack(given(session)).forEach(part -> leaveToWork(new TimeRange(part.from(), part.to())));
        givenTime.delete(session.getId());
        return close(session, session.getEndedAt(), "discarded");
    }

    /** Work that ended left the time of the session open. Without the session that time is the time of the work. */
    private void leaveToWork(TimeRange time) {
        for (ClientWorkRepository.Ended ended : work.findEndedDuring(time)) {
            time.shared(new TimeRange(ended.startedAt(), ended.endedAt())).ifPresent(part -> work.addGiven(ended.id(),
                blocks.give(() -> reports.openRanges(part.from(), part.to(), ended.client(), ended.project()))));
        }
    }

    private PomodoroSessionResponse close(PomodoroSession session, Instant end, String status) {
        session.setEndedAt(end);
        session.setStatus(status);
        return toResponse(repo.save(session));
    }

    private List<ClientBlockRequest> given(PomodoroSession session) {
        if (isRunning(session) || session.getClient() == null) return List.of();
        return givenTime.find(session.getId()).stream().map(range -> new ClientBlockRequest(range.from(), range.to(), session.getClient(), null)).toList();
    }

    private static boolean isRunning(PomodoroSession session) {
        return "running".equals(session.getStatus());
    }

    private static Instant plannedEnd(PomodoroSession session) {
        return session.getStartedAt().plusSeconds(session.getTargetSeconds());
    }

    /** As exact as the database keeps it, so an answer names the same time as the stored range. */
    static Instant now() {
        return Instant.now().truncatedTo(ChronoUnit.MICROS);
    }

    private static ResponseStatusException tooLong() {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, "a focus session can have at most 12 hours");
    }

    private PomodoroSessionResponse toResponse(PomodoroSession s) {
        int duration = s.getEndedAt() != null
            ? (int) Duration.between(s.getStartedAt(), s.getEndedAt()).getSeconds()
            : (int) Duration.between(s.getStartedAt(), Instant.now()).getSeconds();
        return new PomodoroSessionResponse(
            s.getId(), s.getGoal(),
            s.getStartedAt().toString(),
            s.getEndedAt() != null ? s.getEndedAt().toString() : null,
            s.getTargetSeconds(),
            Math.max(0, duration),
            s.getStatus(),
            s.getClient(),
            given(s)
        );
    }
}
