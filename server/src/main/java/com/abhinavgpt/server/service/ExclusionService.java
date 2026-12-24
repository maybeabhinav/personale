package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ExclusionPreview;
import com.abhinavgpt.server.dto.ExclusionRequest;
import com.abhinavgpt.server.dto.ExclusionResponse;
import com.abhinavgpt.server.entity.Exclusion;
import com.abhinavgpt.server.repository.BilledPeriodRepository;
import com.abhinavgpt.server.repository.ExclusionRepository;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.time.Duration;
import java.time.Instant;
import java.util.List;

@Service
public class ExclusionService {

    /** The part of an exclusion that lies in one day. */
    record Stretch(Exclusion whole, Instant from, Instant to, long seconds) {}

    private static final int MAX_REASON = 200;
    private static final int MAX_DAYS = 31;
    private static final Instant FIRST = Instant.parse("0001-01-01T00:00:00Z");

    private final ExclusionRepository exclusions;
    private final BilledPeriodRepository billed;
    private final ClientBlockService blocks;
    private final ActivityTimeService activities;

    public ExclusionService(ExclusionRepository exclusions, BilledPeriodRepository billed, ClientBlockService blocks, ActivityTimeService activities) {
        this.exclusions = exclusions;
        this.billed = billed;
        this.blocks = blocks;
        this.activities = activities;
    }

    @Transactional
    public ExclusionResponse add(ExclusionRequest request, Instant now) {
        check(request.from(), request.to(), now);
        String reason = request.reason() == null || request.reason().isBlank() ? null : request.reason().strip();
        if (reason != null && reason.length() > MAX_REASON) throw badRequest("The reason must have at most " + MAX_REASON + " characters");
        rejectIfExcluded(request.from(), request.to());
        blocks.rejectIfBilled(request.from(), request.to(), null, null);
        if (recordedSeconds(request.from(), request.to(), now) == 0) throw conflict("No work is recorded at this time");
        Exclusion saved = exclusions.save(new Exclusion(null, request.from(), request.to(), reason, now));
        return new ExclusionResponse(saved.id(), request.from(), request.to(), reason, recordedSeconds(request.from(), request.to(), now));
    }

    public ExclusionPreview preview(Instant from, Instant to, Instant now) {
        check(from, to, now);
        long millis = ActivityTimeService.sum(activities.spans(activities.load(from, to), from, to, now));
        return new ExclusionPreview(millis / 1000, blocks.isBilled(from, to));
    }

    /** Time that was excluded before a period was billed is not in that period, so it cannot come back while it is billed. */
    @Transactional
    public void restore(long id) {
        Exclusion exclusion = exclusions.findById(id)
            .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "no excluded time with id " + id));
        blocks.rejectIfBilled(exclusion.startedAt(), exclusion.endedAt(), null, null);
        billed.findOverlapping(exclusion.startedAt(), exclusion.endedAt()).stream()
            .filter(period -> period.billedAt().isAfter(exclusion.createdAt())).findFirst()
            .ifPresent(period -> { throw ClientBlockService.isBilledNow(period); });
        exclusions.delete(exclusion);
    }

    /** The excluded stretches of a day, cut to that day. */
    List<Stretch> during(Instant start, Instant end, Instant now) {
        return exclusions.findOverlapping(start, end).stream().map(exclusion -> {
            Instant from = exclusion.startedAt().isBefore(start) ? start : exclusion.startedAt();
            Instant to = exclusion.endedAt().isAfter(end) ? end : exclusion.endedAt();
            return new Stretch(exclusion, from, to, recordedSeconds(from, to, now));
        }).toList();
    }

    List<Exclusion> overlapping(Instant from, Instant to) {
        return exclusions.findOverlapping(from, to);
    }

    void rejectIfExcluded(Instant from, Instant to) {
        if (!overlapping(from, to).isEmpty()) throw conflict("A part of this time is excluded. Restore it first.");
    }

    private long recordedSeconds(Instant from, Instant to, Instant now) {
        return ActivityTimeService.sum(activities.spans(activities.load(from, to).withExcludedTime(), from, to, now)) / 1000;
    }

    private static void check(Instant from, Instant to, Instant now) {
        if (from == null || to == null || !from.isBefore(to)) throw badRequest("The start must be before the end");
        if (to.isAfter(now)) throw badRequest("The end is in the future");
        if (from.isBefore(FIRST)) throw badRequest("The start is too early");
        if (Duration.between(from, to).toDays() > MAX_DAYS) throw badRequest("One exclusion can have at most " + MAX_DAYS + " days");
    }

    private static ResponseStatusException badRequest(String message) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, message);
    }

    private static ResponseStatusException conflict(String message) {
        return new ResponseStatusException(HttpStatus.CONFLICT, message);
    }
}
