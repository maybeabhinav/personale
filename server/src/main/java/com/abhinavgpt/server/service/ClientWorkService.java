package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ClientActivity;
import com.abhinavgpt.server.dto.ClientBlockRequest;
import com.abhinavgpt.server.dto.ClientWork;
import com.abhinavgpt.server.dto.ClientWorkRequest;
import com.abhinavgpt.server.dto.CurrentWork;
import com.abhinavgpt.server.dto.CurrentWork.Reason;
import com.abhinavgpt.server.dto.PomodoroSessionResponse;
import com.abhinavgpt.server.dto.TimeRange;
import com.abhinavgpt.server.repository.ClientWorkRepository;
import com.abhinavgpt.server.repository.ClientWorkRepository.Ended;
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

    public CurrentWork current(Instant now, Instant lastEventAt) {
        Optional<ClientWork> running = running();
        Optional<ClientReportService.Current> current = reports.current(now);
        Reason reason = current.flatMap(c -> c.reason().or(() -> focus.active().map(PomodoroSessionResponse::client)
                .filter(client -> !c.activity().isBilled(client, null)).map(client -> Reason.of(Reason.Kind.focus)))
            .or(() -> running.filter(w -> !c.activity().isBilled(w.client(), w.project())).map(w -> Reason.of(Reason.Kind.work)))).orElse(null);
        ClientActivity row = current.map(c -> reason == null ? c.fallback() : c.row())
            .orElse(new ClientActivity(null, null, null, null, null, null, null, null, null, null, false, 0, null));
        return new CurrentWork(row, current.map(ClientReportService.Current::folder).orElse(null),
            current.map(ClientReportService.Current::evidence).orElse(null), reason == null && row.client() != null ? Reason.of(Reason.Kind.personale) : reason, current.map(ClientReportService.Current::since).orElse(null), lastEventAt, running.orElse(null));
    }

    @Transactional
    public ClientWork start(ClientWorkRequest request, ZoneId zone) {
        String client = ClientProfileService.clean(request.client());
        String project = ClientProfileService.clean(request.project());
        if (client == null || client.length() > ClientNames.MAX_LENGTH || project != null && project.length() > ClientNames.MAX_LENGTH) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "send a client, and names of at most " + ClientNames.MAX_LENGTH + " characters");
        }
        Instant now = PomodoroService.now();
        ClientWork.Ended ended = work.lock().map(running -> end(running, now)).orElse(null);
        Running started = new Running(ClientNames.clean(client), project, now,
            nextDayStart(now, zone, Math.clamp(Objects.requireNonNullElse(request.dayStartHour(), 0), 0, 23)));
        run(started);
        return new ClientWork(started.client(), started.project(), started.startedAt(), ended);
    }

    @Transactional
    public ClientWork.Ended end() {
        return work.lock().map(running -> end(running, PomodoroService.now()))
            .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "No work for a client is running"));
    }

    @Transactional
    public Optional<ClientWork.Ended> last() {
        stillRunning();
        return work.findLastEnded().map(this::answerOf);
    }

    @Transactional
    public List<ClientBlockRequest> undo(long id) {
        List<ClientBlockRequest> cleared = blocks.takeBack(givenBy(find(id)));
        work.undo(id);
        return cleared;
    }

    /** As if the work had never ended. Work whose day is over ends again at once, so nothing runs after it. */
    @Transactional
    public Optional<ClientWork> resume(long id) {
        stillRunning().ifPresent(running -> {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Work for " + running.client() + " is running. End it first.");
        });
        Ended ended = find(id);
        blocks.takeBack(givenBy(ended));
        work.deleteEnded(id);
        run(new Running(ended.client(), ended.project(), ended.startedAt(), ended.endsAt()));
        return running();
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

    private void run(Running started) {
        if (!work.start(started)) throw new ResponseStatusException(HttpStatus.CONFLICT, "Work for a client has just started");
    }

    private ClientWork.Ended end(Running running, Instant now) {
        work.delete();
        Instant end = ClientBlockService.earliest(now, running.endsAt());
        Instant openUntil = focus.clientTimeSince().map(start -> ClientBlockService.earliest(start, end)).orElse(end);
        long id = work.addEnded(running, end);
        if (running.startedAt().isBefore(openUntil)) {
            work.addGiven(id, blocks.give(() -> reports.openRanges(running.startedAt(), openUntil, running.client(), running.project())));
        }
        return answerOf(find(id));
    }

    private Ended find(long id) {
        return work.findEnded(id).orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "no ended work with id " + id));
    }

    private List<ClientBlockRequest> givenBy(Ended ended) {
        return work.findGiven(ended.id()).stream().map(range -> new ClientBlockRequest(range.from(), range.to(), ended.client(), ended.project())).toList();
    }

    private ClientWork.Ended answerOf(Ended ended) {
        List<TimeRange> given = work.findGiven(ended.id());
        long millis = given.stream().mapToLong(range -> Duration.between(range.from(), range.to()).toMillis()).sum();
        return new ClientWork.Ended(ended.id(), ended.client(), ended.project(), ended.startedAt(), ended.endedAt(), millis / 1000, given,
            !ended.endedAt().isBefore(ended.endsAt()));
    }

    private static Instant nextDayStart(Instant now, ZoneId zone, int dayStartHour) {
        LocalDate date = LocalDate.ofInstant(now, zone);
        Instant today = ActivityTimeService.startOf(date, zone, dayStartHour);
        return today.isAfter(now) ? today : ActivityTimeService.startOf(date.plusDays(1), zone, dayStartHour);
    }
}
