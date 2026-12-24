package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.BreakRequest;
import com.abhinavgpt.server.dto.ClientBlockRequest;
import com.abhinavgpt.server.dto.TimeRange;
import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.repository.AppSessionRepository;
import com.abhinavgpt.server.repository.EntryBreakRepository;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.time.Instant;
import java.util.List;
import java.util.Optional;

@Service
public class BreakService {

    static final String OFFLINE_APP = "Offline work";
    static final String OFFLINE_ID = "offline";
    private static final int MAX_TITLE = 200;

    private final AppSessionRepository sessions;
    private final ClientBlockService blocks;
    private final ExclusionService exclusions;
    private final EntryBreakRepository entryBreaks;

    public BreakService(AppSessionRepository sessions, ClientBlockService blocks, ExclusionService exclusions, EntryBreakRepository entryBreaks) {
        this.entryBreaks = entryBreaks;
        this.sessions = sessions;
        this.blocks = blocks;
        this.exclusions = exclusions;
    }

    @Transactional
    public List<ClientBlockRequest> describe(long id, BreakRequest request) {
        describe(id, request.title(), request.from(), request.to());
        return request.blocks() == null || request.blocks().isEmpty() ? List.of() : blocks.assign(request.blocks());
    }

    private void describe(long id, String title, Instant from, Instant to) {
        AppSession session = sessions.findById(id).filter(BreakService::isBreak).or(() -> breakAround(from, to))
            .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "no break with id " + id));
        if (session.getEndedAt() == null) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "this break has not ended yet");
        }
        String text = title == null ? "" : title.strip();
        if (text.length() > MAX_TITLE) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "title must have at most " + MAX_TITLE + " characters");
        }
        Instant start = from == null || from.isBefore(session.getStartedAt()) ? session.getStartedAt() : from;
        Instant end = to == null || to.isAfter(session.getEndedAt()) ? session.getEndedAt() : to;
        if (!start.isBefore(end)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "the start must be before the end, inside the break");
        }
        blocks.rejectIfBilled(start, end, null, null);
        exclusions.rejectIfExcluded(start, end);
        List<TimeRange> away = "idle".equals(session.getKind()) ? List.of(new TimeRange(session.getStartedAt(), session.getEndedAt()))
            : entryBreaks.find(session.getId());
        keepRest(session, session.getStartedAt(), start, away);
        keepRest(session, end, session.getEndedAt(), away);
        session.setStartedAt(start);
        session.setEndedAt(end);
        boolean isWork = !text.isEmpty();
        session.setKind(isWork ? "active" : "idle");
        session.setAppName(isWork ? OFFLINE_APP : "Away");
        session.setBundleId(isWork ? OFFLINE_ID : null);
        session.setWindowTitle(isWork ? text : null);
        if (!isWork) joinTouchingBreaks(session);
        sessions.save(session);
        entryBreaks.replace(session.getId(), isWork ? during(away, new TimeRange(start, end)) : List.of());
    }

    static List<TimeRange> during(List<TimeRange> ranges, TimeRange time) {
        return ranges.stream().flatMap(range -> range.shared(time).stream()).toList();
    }

    /** Only where nothing is recorded now. */
    void giveBack(List<TimeRange> breaks) {
        for (TimeRange range : breaks) {
            Instant at = range.from();
            for (AppSession known : sessions.findSessionsOverlapping(range.from(), range.to())) {
                giveBack(at, known.getStartedAt());
                at = known.getEndedAt() == null ? range.to() : ClientBlockService.latest(at, known.getEndedAt());
            }
            giveBack(at, range.to());
        }
    }

    /** Joined with the breaks beside it, as one break was cut in parts. */
    private void giveBack(Instant from, Instant to) {
        if (!from.isBefore(to)) return;
        AppSession idle = AppSession.idleBlock(from, to);
        joinTouchingBreaks(idle);
        sessions.save(idle);
    }

    private Optional<AppSession> breakAround(Instant from, Instant to) {
        if (from == null || to == null) return Optional.empty();
        return sessions.findSessionsOverlapping(from, to).stream().filter(session -> isBreak(session)
            && !session.getStartedAt().isAfter(from) && session.getEndedAt() != null && !session.getEndedAt().isBefore(to)).findFirst();
    }

    private void keepRest(AppSession session, Instant from, Instant to, List<TimeRange> away) {
        if (!from.isBefore(to)) return;
        AppSession rest = AppSession.idleBlock(from, to);
        rest.setKind(session.getKind());
        rest.setAppName(session.getAppName());
        rest.setBundleId(session.getBundleId());
        rest.setWindowTitle(session.getWindowTitle());
        sessions.save(rest);
        if (OFFLINE_ID.equals(rest.getBundleId())) entryBreaks.replace(rest.getId(), during(away, new TimeRange(from, to)));
    }

    private void joinTouchingBreaks(AppSession session) {
        for (AppSession other : sessions.findSessionsOverlapping(session.getStartedAt(), session.getEndedAt().plusMillis(1))) {
            if (!"idle".equals(other.getKind()) || other.getId().equals(session.getId()) || other.getEndedAt() == null) continue;
            if (other.getEndedAt().equals(session.getStartedAt())) session.setStartedAt(other.getStartedAt());
            else if (other.getStartedAt().equals(session.getEndedAt())) session.setEndedAt(other.getEndedAt());
            else continue;
            sessions.delete(other);
        }
    }

    static boolean isBreak(AppSession session) {
        return "idle".equals(session.getKind()) || OFFLINE_ID.equals(session.getBundleId());
    }
}
