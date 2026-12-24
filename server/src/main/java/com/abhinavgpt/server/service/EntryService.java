package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ClientBlockRequest;
import com.abhinavgpt.server.dto.EntryRequest;
import com.abhinavgpt.server.dto.EntryUndo;
import com.abhinavgpt.server.dto.TimeRange;
import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.entity.Exclusion;
import com.abhinavgpt.server.repository.AppSessionRepository;
import org.springframework.data.jdbc.core.JdbcAggregateOperations;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;

/** Time that no device recorded. It fills only time without recorded work, so nothing counts twice. */
@Service
public class EntryService {

    private static final Duration LONGEST = Duration.ofHours(24);
    private static final int MAX_TITLE = 200;

    private final AppSessionRepository sessions;
    private final ClientBlockService blocks;
    private final ExclusionService exclusions;
    private final JdbcAggregateOperations database;

    public EntryService(AppSessionRepository sessions, ClientBlockService blocks, ExclusionService exclusions, JdbcAggregateOperations database) {
        this.exclusions = exclusions;
        this.database = database;
        this.sessions = sessions;
        this.blocks = blocks;
    }

    @Transactional
    public EntryUndo add(EntryRequest request, Instant now) {
        check(request, now);
        blocks.rejectIfBilled(request.from(), request.to(), request.client(), request.project());
        List<AppSession> known = overlapping(request.from(), request.to(), null);
        List<TimeRange> gaps = freeGaps(request, known, now);
        List<TimeRange> breaks = cutBreaks(request, known);
        List<Long> ids = new ArrayList<>();
        List<ClientBlockRequest> undo = new ArrayList<>();
        for (TimeRange gap : gaps) {
            ids.add(sessions.save(offlineWork(request.title().strip(), gap.from(), gap.to())).getId());
            undo.add(new ClientBlockRequest(gap.from(), gap.to(), null, null));
            if (request.client() != null) undo.addAll(blocks.assign(List.of(ownedBy(request, gap))));
        }
        return new EntryUndo(ids, breaks, undo, null);
    }

    @Transactional
    public EntryUndo change(long id, EntryRequest request, Instant now) {
        check(request, now);
        AppSession old = findOpen(id);
        TimeRange before = timeOf(old);
        TimeRange after = new TimeRange(request.from(), request.to());
        blocks.rejectIfBilled(after.from(), after.to(), request.client(), request.project());
        List<TimeRange> breaks = List.of();
        if (!after.equals(before)) {
            List<AppSession> known = overlapping(after.from(), after.to(), id);
            List<TimeRange> gaps = freeGaps(request, known, now);
            if (gaps.size() > 1) throw conflict("A part of this time already has recorded work");
            after = gaps.getFirst();
            breaks = cutBreaks(request, known);
        }
        replace(id, offlineWork(request.title().strip(), after.from(), after.to()));
        List<ClientBlockRequest> undo = new ArrayList<>(List.of(cleared(before), cleared(after)));
        undo.addAll(blocks.assign(List.copyOf(undo)));
        if (request.client() != null) blocks.assign(List.of(ownedBy(request, after)));
        return new EntryUndo(List.of(), breaks, undo, List.of(entryOf(old)));
    }

    @Transactional
    public EntryUndo delete(long id) {
        AppSession old = findOpen(id);
        List<ClientBlockRequest> undo = new ArrayList<>(List.of(cleared(timeOf(old))));
        undo.addAll(blocks.assign(List.copyOf(undo)));
        sessions.delete(old);
        return new EntryUndo(List.of(), List.of(), undo, List.of(entryOf(old)));
    }

    @Transactional
    public void undo(EntryUndo undo) {
        check(undo);
        for (long id : undo.ids()) {
            if (sessions.existsById(id)) sessions.delete(findOpen(id));
        }
        if (undo.entries() != null) undo.entries().forEach(this::putBack);
        for (TimeRange range : undo.breaks()) {
            sessions.findSessionsOverlapping(range.from(), range.to()).stream()
                .filter(session -> "idle".equals(session.getKind()) && session.getEndedAt() != null
                    && !session.getStartedAt().isBefore(range.from()) && !session.getEndedAt().isAfter(range.to()))
                .forEach(sessions::delete);
            sessions.save(AppSession.idleBlock(range.from(), range.to()));
        }
        if (!undo.blocks().isEmpty()) blocks.assign(undo.blocks());
    }

    private void putBack(EntryUndo.Entry entry) {
        boolean isTaken = overlapping(entry.from(), entry.to(), entry.id()).stream().anyMatch(session -> !"idle".equals(session.getKind())
            && (session.getEndedAt() == null || session.getEndedAt().isAfter(entry.from())));
        if (isTaken) throw conflict("This time already has recorded work");
        rejectIfFixed(new TimeRange(entry.from(), entry.to()));
        replace(entry.id(), offlineWork(entry.title(), entry.from(), entry.to()));
    }

    /** Deletes and inserts, so the days of the old and of the new time are computed again. */
    private void replace(long id, AppSession work) {
        if (sessions.existsById(id)) sessions.delete(findOpen(id));
        work.setId(id);
        database.insert(work);
    }

    /** Added time that is neither billed nor excluded where it is now. */
    private AppSession findOpen(long id) {
        AppSession entry = sessions.findById(id).filter(session -> BreakService.OFFLINE_ID.equals(session.getBundleId()))
            .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "no added time with id " + id));
        rejectIfFixed(timeOf(entry));
        return entry;
    }

    private static TimeRange timeOf(AppSession entry) {
        return new TimeRange(entry.getStartedAt(), entry.getEndedAt());
    }

    private void rejectIfFixed(TimeRange time) {
        blocks.rejectIfBilled(time.from(), time.to(), null, null);
        exclusions.rejectIfExcluded(time.from(), time.to());
    }

    private List<AppSession> overlapping(Instant from, Instant to, Long except) {
        return sessions.findSessionsOverlapping(from, to).stream()
            .filter(session -> !session.getId().equals(except))
            .sorted(Comparator.comparing(AppSession::getStartedAt)).toList();
    }

    private List<TimeRange> cutBreaks(EntryRequest request, List<AppSession> known) {
        List<TimeRange> breaks = new ArrayList<>();
        for (AppSession idle : known) {
            if (!"idle".equals(idle.getKind()) || idle.getEndedAt() == null) continue;
            breaks.add(new TimeRange(idle.getStartedAt(), idle.getEndedAt()));
            sessions.delete(idle);
            keepBreak(idle.getStartedAt(), request.from());
            keepBreak(request.to(), idle.getEndedAt());
        }
        return breaks;
    }

    private void keepBreak(Instant from, Instant to) {
        if (from.isBefore(to)) sessions.save(AppSession.idleBlock(from, to));
    }

    private List<TimeRange> freeGaps(EntryRequest request, List<AppSession> known, Instant now) {
        List<TimeRange> gaps = gaps(request, known, now);
        long free = gaps.stream().mapToLong(gap -> Duration.between(gap.from(), gap.to()).toMinutes()).sum();
        long taken = Duration.between(request.from(), request.to()).toMinutes() - free;
        if (free == 0 || taken > 0 && !Boolean.TRUE.equals(request.fillGaps())) {
            throw conflict(free == 0 ? "All of this time already has recorded work"
                : taken + " min of this time already has recorded work. " + free + " min is free.");
        }
        return gaps;
    }

    private List<TimeRange> gaps(EntryRequest request, List<AppSession> known, Instant now) {
        List<TimeRange> gaps = new ArrayList<>();
        Instant at = request.from();
        for (AppSession session : known) {
            if ("idle".equals(session.getKind())) continue;
            if (session.getStartedAt().isAfter(at)) gaps.add(new TimeRange(at, session.getStartedAt()));
            Instant end = session.getEndedAt() == null ? now : session.getEndedAt();
            if (end.isAfter(at)) at = end;
        }
        if (at.isBefore(request.to())) gaps.add(new TimeRange(at, request.to()));
        List<Exclusion> excluded = exclusions.overlapping(request.from(), request.to());
        return gaps.stream().flatMap(gap -> ActivityTimeService.countedParts(gap.from(), gap.to(), excluded).stream())
            .filter(gap -> Duration.between(gap.from(), gap.to()).toMinutes() >= 1).toList();
    }

    private static AppSession offlineWork(String title, Instant from, Instant to) {
        AppSession work = new AppSession(BreakService.OFFLINE_APP, BreakService.OFFLINE_ID, title, from);
        work.setEndedAt(to);
        return work;
    }

    private static ClientBlockRequest ownedBy(EntryRequest request, TimeRange time) {
        return new ClientBlockRequest(time.from(), time.to(), request.client(), request.project());
    }

    private static ClientBlockRequest cleared(TimeRange time) {
        return new ClientBlockRequest(time.from(), time.to(), null, null);
    }

    private static EntryUndo.Entry entryOf(AppSession work) {
        return new EntryUndo.Entry(work.getId(), work.getWindowTitle(), work.getStartedAt(), work.getEndedAt());
    }

    private static ResponseStatusException conflict(String message) {
        return new ResponseStatusException(HttpStatus.CONFLICT, message);
    }

    private static void check(EntryUndo undo) {
        boolean isWrong = undo.ids() == null || undo.breaks() == null || undo.blocks() == null || undo.ids().contains(null)
            || undo.breaks().stream().anyMatch(range -> range == null || !isOrdered(range.from(), range.to()))
            || undo.entries() != null && undo.entries().stream().anyMatch(entry -> entry == null || !isOrdered(entry.from(), entry.to())
                || entry.title() == null || entry.title().isBlank() || entry.title().length() > MAX_TITLE);
        if (isWrong) throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "send the answer of the change that you take back");
    }

    private static boolean isOrdered(Instant from, Instant to) {
        return from != null && to != null && from.isBefore(to);
    }

    private static void check(EntryRequest request, Instant now) {
        String problem = request.title() == null || request.title().isBlank() ? "Say what you did"
            : request.title().length() > MAX_TITLE ? "The text must have at most " + MAX_TITLE + " characters"
            : !isOrdered(request.from(), request.to()) ? "The start must be before the end"
            : request.to().isAfter(now) ? "The end is in the future"
            : Duration.between(request.from(), request.to()).compareTo(LONGEST) > 0 ? "One entry can have at most 24 hours" : null;
        if (problem != null) throw new ResponseStatusException(HttpStatus.BAD_REQUEST, problem);
    }
}
