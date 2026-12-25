package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.BreakRequest;
import com.abhinavgpt.server.dto.ClientBlockRequest;
import com.abhinavgpt.server.dto.ShortPauses;
import com.abhinavgpt.server.dto.ShortPauses.Answer;
import com.abhinavgpt.server.dto.ShortPauses.Part;
import com.abhinavgpt.server.dto.ShortPauses.Side;
import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.AppSessionRepository;
import com.abhinavgpt.server.service.ActivityTimeService.Span;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.stream.Stream;

/** Pauses at the computer that are too short for a question of their own. Only the owner can say that one was work. */
@Service
public class ShortPauseService {

    static final String TITLE = "Short pause";
    static final String OPEN = "open";
    private static final String KEPT = "kept";
    private static final String WORK = "work";
    private static final String BREAK = "break";
    private static final Duration SHORTEST = Duration.ofMinutes(3);
    private static final Duration LONGEST = Duration.ofMinutes(10);
    private static final Duration LONGEST_LOOK = Duration.ofSeconds(10);
    private static final int MAX_ANSWERS = 500;

    private final AppSessionRepository sessions;
    private final ActivityTimeService activities;
    private final ClientOwners owners;
    private final BreakService breaks;
    private final ClientBlockService blocks;

    ShortPauseService(AppSessionRepository sessions, ActivityTimeService activities, ClientOwners owners, BreakService breaks, ClientBlockService blocks) {
        this.sessions = sessions;
        this.activities = activities;
        this.owners = owners;
        this.breaks = breaks;
        this.blocks = blocks;
    }

    public List<ShortPauses> list(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        ActivityTimeService.checkRange(from, to);
        Map<LocalDate, List<AppSession>> pauses = new LinkedHashMap<>();
        sessions.findOpenPauses(ActivityTimeService.startOf(from, zone, dayStartHour), ActivityTimeService.startOf(to.plusDays(1), zone, dayStartHour)).stream()
            .filter(ShortPauseService::isShort)
            .forEach(pause -> pauses.computeIfAbsent(ActivityTimeService.dateOf(pause.getStartedAt(), zone, dayStartHour), date -> new ArrayList<>()).add(pause));
        if (pauses.isEmpty()) return List.of();
        Owners ownerOf = owners.now();
        Map<LocalDate, List<Span>> spans = activities.spansPerDay(List.copyOf(pauses.keySet()), zone, now, dayStartHour);
        return pauses.entrySet().stream().map(day -> {
            List<Part> parts = day.getValue().stream().flatMap(pause -> partOf(pause, spans.get(day.getKey()), ownerOf).stream()).toList();
            return new ShortPauses(day.getKey(), parts.size(), parts.stream().mapToLong(Part::seconds).sum(), parts);
        }).filter(day -> day.count() > 0).toList();
    }

    private static boolean isShort(AppSession pause) {
        Duration length = Duration.between(pause.getStartedAt(), pause.getEndedAt());
        return length.compareTo(SHORTEST) >= 0 && length.compareTo(LONGEST) < 0;
    }

    /** Empty when no counted time touches the pause on both sides, or when that time is billed or not client work. */
    private static Optional<Part> partOf(AppSession pause, List<Span> spans, Owners ownerOf) {
        List<Span> work = spans.stream().filter(span -> span.activity() != null).toList();
        Optional<Span> before = work.stream().filter(span -> isAt(span.to(), pause.getStartedAt())).reduce((first, last) -> last);
        Optional<Span> after = work.stream().filter(span -> isAt(span.from(), pause.getEndedAt())).findFirst();
        if (before.isEmpty() || after.isEmpty()) return Optional.empty();
        Side one = sideOf(before.get(), ownerOf);
        Side other = sideOf(after.get(), ownerOf);
        boolean isSame = one.client() != null && one.client().equals(other.client()) && Objects.equals(one.project(), other.project());
        if (Stream.of(one, other).allMatch(side -> ClientNames.NOT_CLIENT_WORK.equals(side.client()))) return Optional.empty();
        if (isSame && before.get().activity().isBilled(one.client(), one.project())) return Optional.empty();
        return Optional.of(new Part(pause.getId(), pause.getStartedAt(), pause.getEndedAt(), Duration.between(pause.getStartedAt(), pause.getEndedAt()).toSeconds(),
            isSame ? one.client() : null, isSame ? one.project() : null, one, other));
    }

    private static boolean isAt(Instant edge, Instant wanted) {
        return Duration.between(edge, wanted).abs().compareTo(LONGEST_LOOK) <= 0;
    }

    private static Side sideOf(Span span, Owners ownerOf) {
        Optional<ClientRule> owner = ownerOf.apply(span.activity());
        return new Side(span.activity().appName(), span.activity().detail(), owner.map(ClientRule::client).orElse(null), owner.map(ClientRule::project).orElse(null));
    }

    /** All or nothing. It returns the answers from before, which take this change back when they are sent. */
    @Transactional
    public List<Answer> answer(List<Answer> answers) {
        if (answers.isEmpty() || answers.size() > MAX_ANSWERS) throw badRequest("send 1 to " + MAX_ANSWERS + " answers");
        return answers.stream().map(this::answer).toList();
    }

    private Answer answer(Answer wanted) {
        boolean isWork = WORK.equals(wanted.answer());
        if (wanted.id() == null || !isWork && wanted.answer() != null && !BREAK.equals(wanted.answer()) || isWork && (wanted.client() == null || wanted.client().isBlank())) {
            throw badRequest("send an id and the answer " + WORK + " with a client, " + BREAK + " or null");
        }
        AppSession pause = sessions.findById(wanted.id()).filter(session -> session.getPause() != null && BreakService.isBreak(session))
            .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "no short pause with id " + wanted.id()));
        boolean wasWork = BreakService.OFFLINE_ID.equals(pause.getBundleId());
        if (wasWork != isWork) breaks.describe(pause.getId(), new BreakRequest(isWork ? TITLE : null, null, null, null));
        List<ClientBlockRequest> before = wasWork || isWork ? blocks.assign(blocksFor(wanted, pause, isWork)) : List.of();
        if (!isWork) sessions.savePause(pause.getId(), wanted.answer() == null ? OPEN : KEPT);
        if (!wasWork) return new Answer(pause.getId(), KEPT.equals(pause.getPause()) ? BREAK : null, null, null, before);
        ClientBlockRequest owner = before.isEmpty() ? new ClientBlockRequest(null, null, null, null) : before.getFirst();
        return new Answer(pause.getId(), WORK, owner.client(), owner.project(), List.of());
    }

    private static List<ClientBlockRequest> blocksFor(Answer wanted, AppSession pause, boolean isWork) {
        List<ClientBlockRequest> wantedBlocks = new ArrayList<>();
        wantedBlocks.add(new ClientBlockRequest(pause.getStartedAt(), pause.getEndedAt(), isWork ? wanted.client() : null, isWork ? wanted.project() : null));
        if (!isWork && wanted.blocks() != null) wantedBlocks.addAll(wanted.blocks());
        return wantedBlocks;
    }

    private static ResponseStatusException badRequest(String message) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, message);
    }
}
