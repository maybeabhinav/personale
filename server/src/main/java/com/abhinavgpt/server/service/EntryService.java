package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ClientBlockRequest;
import com.abhinavgpt.server.dto.EntryRequest;
import com.abhinavgpt.server.dto.EntryUndo;
import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.repository.AppSessionRepository;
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

    public EntryService(AppSessionRepository sessions, ClientBlockService blocks) {
        this.sessions = sessions;
        this.blocks = blocks;
    }

    @Transactional
    public EntryUndo add(EntryRequest request, Instant now) {
        check(request, now);
        blocks.rejectIfBilled(request.from(), request.to(), request.client(), request.project());
        List<AppSession> known = sessions.findSessionsOverlapping(request.from(), request.to()).stream()
            .sorted(Comparator.comparing(AppSession::getStartedAt)).toList();
        List<EntryUndo.Range> gaps = gaps(request, known, now);
        long free = gaps.stream().mapToLong(gap -> Duration.between(gap.from(), gap.to()).toMinutes()).sum();
        long taken = Duration.between(request.from(), request.to()).toMinutes() - free;
        if (free == 0 || taken > 0 && !request.fillGaps()) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, free == 0 ? "All of this time already has recorded work"
                : taken + " min of this time already has recorded work. " + free + " min is free.");
        }
        List<Long> ids = new ArrayList<>();
        List<EntryUndo.Range> breaks = new ArrayList<>();
        for (AppSession idle : known) {
            if (!"idle".equals(idle.getKind()) || idle.getEndedAt() == null) continue;
            breaks.add(new EntryUndo.Range(idle.getStartedAt(), idle.getEndedAt()));
            sessions.delete(idle);
            keepBreak(idle.getStartedAt(), request.from());
            keepBreak(request.to(), idle.getEndedAt());
        }
        List<ClientBlockRequest> undo = new ArrayList<>();
        for (EntryUndo.Range gap : gaps) {
            AppSession work = new AppSession(BreakService.OFFLINE_APP, BreakService.OFFLINE_ID, request.title().strip(), gap.from());
            work.setEndedAt(gap.to());
            ids.add(sessions.save(work).getId());
            undo.add(new ClientBlockRequest(gap.from(), gap.to(), null, null));
            if (request.client() != null) {
                undo.addAll(blocks.assign(List.of(new ClientBlockRequest(gap.from(), gap.to(), request.client(), request.project()))));
            }
        }
        return new EntryUndo(ids, breaks, undo);
    }

    @Transactional
    public void undo(EntryUndo entry) {
        for (long id : entry.ids()) {
            sessions.findById(id).filter(session -> BreakService.OFFLINE_ID.equals(session.getBundleId())).ifPresent(sessions::delete);
        }
        for (EntryUndo.Range range : entry.breaks()) {
            sessions.findSessionsOverlapping(range.from(), range.to()).stream()
                .filter(session -> "idle".equals(session.getKind()) && session.getEndedAt() != null
                    && !session.getStartedAt().isBefore(range.from()) && !session.getEndedAt().isAfter(range.to()))
                .forEach(sessions::delete);
            sessions.save(AppSession.idleBlock(range.from(), range.to()));
        }
        if (!entry.blocks().isEmpty()) blocks.assign(entry.blocks());
    }

    private void keepBreak(Instant from, Instant to) {
        if (from.isBefore(to)) sessions.save(AppSession.idleBlock(from, to));
    }

    private static List<EntryUndo.Range> gaps(EntryRequest request, List<AppSession> known, Instant now) {
        List<EntryUndo.Range> gaps = new ArrayList<>();
        Instant at = request.from();
        for (AppSession session : known) {
            if ("idle".equals(session.getKind())) continue;
            if (session.getStartedAt().isAfter(at)) gaps.add(new EntryUndo.Range(at, session.getStartedAt()));
            Instant end = session.getEndedAt() == null ? now : session.getEndedAt();
            if (end.isAfter(at)) at = end;
        }
        if (at.isBefore(request.to())) gaps.add(new EntryUndo.Range(at, request.to()));
        return gaps.stream().filter(gap -> Duration.between(gap.from(), gap.to()).toMinutes() >= 1).toList();
    }

    private static void check(EntryRequest request, Instant now) {
        String problem = request.title() == null || request.title().isBlank() ? "Say what you did"
            : request.title().length() > MAX_TITLE ? "The text must have at most " + MAX_TITLE + " characters"
            : request.from() == null || request.to() == null || !request.from().isBefore(request.to()) ? "The start must be before the end"
            : request.to().isAfter(now) ? "The end is in the future"
            : Duration.between(request.from(), request.to()).compareTo(LONGEST) > 0 ? "One entry can have at most 24 hours" : null;
        if (problem != null) throw new ResponseStatusException(HttpStatus.BAD_REQUEST, problem);
    }
}
