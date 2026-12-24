package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ClientBlockRequest;
import com.abhinavgpt.server.dto.ClientWork;
import com.abhinavgpt.server.dto.ClientWorkRequest;
import com.abhinavgpt.server.dto.TimeRange;
import com.abhinavgpt.server.repository.ClientWorkRepository;
import com.abhinavgpt.server.repository.ClientWorkRepository.Running;
import org.springframework.http.HttpStatus;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.List;
import java.util.Objects;
import java.util.Optional;

/** "I work for this client now". The client gets the open time as exact blocks when the work ends, so until then every report follows the rules only. */
@Service
public class ClientWorkService {

    private static final int MAX_NAME = 200;

    private final ClientWorkRepository work;
    private final PomodoroService focus;
    private final ClientReportService reports;
    private final ClientBlockService blocks;

    public ClientWorkService(ClientWorkRepository work, PomodoroService focus, ClientReportService reports, ClientBlockService blocks) {
        this.work = work;
        this.focus = focus;
        this.reports = reports;
        this.blocks = blocks;
    }

    @Transactional
    public Optional<ClientWork> running() {
        return stillRunning().map(running -> new ClientWork(running.client(), running.project(), running.startedAt(), null));
    }

    @Transactional
    public ClientWork start(ClientWorkRequest request, ZoneId zone) {
        String client = ClientProfileService.clean(request.client());
        String project = ClientProfileService.clean(request.project());
        if (client == null || client.length() > MAX_NAME || project != null && project.length() > MAX_NAME) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "send a client, and names of at most " + MAX_NAME + " characters");
        }
        Instant now = PomodoroService.now();
        ClientWork.Ended ended = work.lock().map(running -> end(running, now)).orElse(null);
        Running started = new Running(ClientNames.clean(client), project, now,
            nextDayStart(now, zone, Math.clamp(Objects.requireNonNullElse(request.dayStartHour(), 0), 0, 23)));
        if (!work.start(started)) throw new ResponseStatusException(HttpStatus.CONFLICT, "Work for a client has just started");
        return new ClientWork(started.client(), started.project(), started.startedAt(), ended);
    }

    @Transactional
    public ClientWork.Ended end() {
        return work.lock().map(running -> end(running, PomodoroService.now()))
            .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "No work for a client is running"));
    }

    @Scheduled(fixedDelay = 20_000, initialDelay = 5_000)
    @Transactional
    public void endFinished() {
        stillRunning();
    }

    private Optional<Running> stillRunning() {
        Instant now = PomodoroService.now();
        Optional<Running> running = work.lock();
        if (running.isEmpty() || running.get().endsAt().isAfter(now)) return running;
        end(running.get(), now);
        return Optional.empty();
    }

    private ClientWork.Ended end(Running running, Instant now) {
        work.delete();
        Instant end = earliest(now, running.endsAt());
        Instant openUntil = focus.clientTimeSince().map(start -> earliest(start, end)).orElse(end);
        List<ClientBlockRequest> given = running.startedAt().isBefore(openUntil)
            ? blocks.give(reports.openRanges(running.startedAt(), openUntil, running.client(), running.project())) : List.of();
        long millis = given.stream().mapToLong(range -> Duration.between(range.from(), range.to()).toMillis()).sum();
        return new ClientWork.Ended(running.client(), running.project(), running.startedAt(), end, millis / 1000,
            given.stream().map(range -> new TimeRange(range.from(), range.to())).toList());
    }

    private static Instant nextDayStart(Instant now, ZoneId zone, int dayStartHour) {
        LocalDate date = LocalDate.ofInstant(now, zone);
        Instant today = ActivityTimeService.startOf(date, zone, dayStartHour);
        return today.isAfter(now) ? today : ActivityTimeService.startOf(date.plusDays(1), zone, dayStartHour);
    }

    private static Instant earliest(Instant a, Instant b) {
        return a.isBefore(b) ? a : b;
    }
}
