package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ClientBlockRequest;
import com.abhinavgpt.server.dto.EntryRequest;
import com.abhinavgpt.server.dto.EntryUndo;
import com.abhinavgpt.server.dto.TimeRange;
import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.entity.Exclusion;
import com.abhinavgpt.server.repository.AppSessionRepository;
import com.abhinavgpt.server.repository.EntryBreakRepository;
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
import java.util.stream.Stream;

/** Time that no device recorded. It fills only time without recorded work, so nothing counts twice. */
@Service
public class EntryService {

    private static final Duration LONGEST = Duration.ofHours(24);
    private static final int MAX_TITLE = 200;

    private final AppSessionRepository sessions;
    private final ClientBlockService blocks;
    private final ExclusionService exclusions;
    private final BreakService breakService;
    private final EntryBreakRepository entryBreaks;
    private final JdbcAggregateOperations database;

    public EntryService(AppSessionRepository sessions, ClientBlockService blocks, ExclusionService exclusions, BreakService breakService,
                        EntryBreakRepository entryBreaks, JdbcAggregateOperations database) {
        this.breakService = breakService;
        this.entryBreaks = entryBreaks;
        this.exclusions = exclusions;
        this.database = database;
        this.sessions = sessions;
        this.blocks = blocks;
    }

    @Transactional
    public EntryUndo add(EntryRequest request, Instant now) {
        check(request, now);
        blocks.rejectIfBilled(request.from(), request.to(), request.client(), request.project());
        List<AppSession> known = overlapping(request.from(), request.to());
        List<TimeRange> gaps = freeGaps(request, known, now);
        List<TimeRange> breaks = cutBreaks(known, gaps);
        List<Long> ids = new ArrayList<>();
        List<ClientBlockRequest> undo = new ArrayList<>();
        for (TimeRange gap : gaps) {
            long id = sessions.save(offlineWork(request.title().strip(), gap)).getId();
            entryBreaks.replace(id, BreakService.during(breaks, gap));
            ids.add(id);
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
        TimeRange wanted = new TimeRange(request.from(), request.to());
        blocks.rejectIfBilled(wanted.from(), wanted.to(), request.client(), request.project());
        remove(old);
        List<AppSession> known = overlapping(wanted.from(), wanted.to());
        List<TimeRange> gaps = wanted.equals(before) ? List.of(before) : freeGaps(request, known, now);
        if (gaps.size() > 1) throw conflict("A part of this time already has recorded work");
        TimeRange after = gaps.getFirst();
        List<TimeRange> breaks = cutBreaks(known, gaps);
        insert(id, request.title().strip(), after, breaks);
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
        remove(old);
        return new EntryUndo(List.of(), List.of(), undo, List.of(entryOf(old)));
    }

    @Transactional
    public void undo(EntryUndo undo) {
        check(undo);
        List<EntryUndo.Entry> entries = undo.entries() == null ? List.of() : undo.entries();
        List<TimeRange> changed = new ArrayList<>();
        Stream.concat(undo.ids().stream(), entries.stream().map(EntryUndo.Entry::id)).filter(sessions::existsById).map(this::findOpen).forEach(entry -> {
            changed.add(timeOf(entry));
            remove(entry);
        });
        List<ClientBlockRequest> owners = new ArrayList<>(changed.stream().map(EntryService::cleared).toList());
        undo.breaks().forEach(this::joinAgain);
        for (EntryUndo.Entry entry : entries) {
            putBack(entry);
            changed.add(new TimeRange(entry.from(), entry.to()));
        }
        undo.blocks().forEach(block -> changed.stream().flatMap(time -> time.shared(new TimeRange(block.from(), block.to())).stream())
            .forEach(part -> owners.add(new ClientBlockRequest(part.from(), part.to(), block.client(), block.project()))));
        if (!owners.isEmpty()) blocks.assign(owners);
    }

    /** One break as it was before, if no work was added in it since. */
    private void joinAgain(TimeRange whole) {
        List<AppSession> known = overlapping(whole.from(), whole.to());
        if (hasWork(known, whole)) return;
        cutBreaks(known, List.of(whole));
        keepBreak(whole.from(), whole.to());
    }

    private static boolean hasWork(List<AppSession> known, TimeRange time) {
        return known.stream().anyMatch(session -> !"idle".equals(session.getKind())
            && (session.getEndedAt() == null || session.getEndedAt().isAfter(time.from())));
    }

    private void putBack(EntryUndo.Entry entry) {
        TimeRange time = new TimeRange(entry.from(), entry.to());
        List<AppSession> known = overlapping(entry.from(), entry.to());
        if (hasWork(known, time)) throw conflict("This time already has recorded work");
        rejectIfFixed(time);
        insert(entry.id(), entry.title(), time, cutBreaks(known, List.of(time)));
    }

    /** The breaks that the entry had replaced are breaks again. */
    private void remove(AppSession entry) {
        List<TimeRange> replaced = entryBreaks.find(entry.getId());
        sessions.delete(entry);
        breakService.giveBack(replaced);
    }

    private void insert(long id, String title, TimeRange time, List<TimeRange> breaks) {
        AppSession work = offlineWork(title, time);
        work.setId(id);
        database.insert(work);
        entryBreaks.replace(id, BreakService.during(breaks, time));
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

    private List<AppSession> overlapping(Instant from, Instant to) {
        return sessions.findSessionsOverlapping(from, to).stream()
            .sorted(Comparator.comparing(AppSession::getStartedAt)).toList();
    }

    /** Cuts the breaks only where work is inserted, and answers them as they were. */
    private List<TimeRange> cutBreaks(List<AppSession> known, List<TimeRange> gaps) {
        List<TimeRange> breaks = new ArrayList<>();
        for (AppSession idle : known) {
            if (!"idle".equals(idle.getKind()) || idle.getEndedAt() == null) continue;
            TimeRange whole = timeOf(idle);
            if (gaps.stream().noneMatch(gap -> gap.shared(whole).isPresent())) continue;
            breaks.add(whole);
            sessions.delete(idle);
            Instant at = whole.from();
            for (TimeRange gap : gaps) {
                keepBreak(at, gap.from().isBefore(whole.to()) ? gap.from() : whole.to());
                if (gap.to().isAfter(at)) at = gap.to();
            }
            keepBreak(at, whole.to());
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
        for (AppSession session : ActivityTimeService.withoutOverlaps(known, request.from(), sessions)) {
            if ("idle".equals(session.getKind()) || session.getStartedAt().equals(session.getEndedAt())) continue;
            if (session.getStartedAt().isAfter(at)) gaps.add(new TimeRange(at, session.getStartedAt()));
            Instant end = session.getEndedAt() == null ? now : session.getEndedAt();
            if (end.isAfter(at)) at = end;
        }
        if (at.isBefore(request.to())) gaps.add(new TimeRange(at, request.to()));
        List<Exclusion> excluded = exclusions.overlapping(request.from(), request.to());
        return gaps.stream().flatMap(gap -> ActivityTimeService.countedParts(gap.from(), gap.to(), excluded).stream())
            .filter(gap -> Duration.between(gap.from(), gap.to()).toMinutes() >= 1).toList();
    }

    private static AppSession offlineWork(String title, TimeRange time) {
        AppSession work = new AppSession(BreakService.OFFLINE_APP, BreakService.OFFLINE_ID, title, time.from());
        work.setEndedAt(time.to());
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
            || undo.blocks().stream().anyMatch(block -> block == null || !isOrdered(block.from(), block.to()))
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
