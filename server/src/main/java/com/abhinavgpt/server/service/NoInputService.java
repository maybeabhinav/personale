package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ExclusionRequest;
import com.abhinavgpt.server.dto.NoInputTime;
import com.abhinavgpt.server.dto.NoInputTime.Answer;
import com.abhinavgpt.server.dto.NowChanged;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.NoInputRepository;
import com.abhinavgpt.server.repository.NoInputRepository.Stored;
import com.abhinavgpt.server.service.ActivityTimeService.Activity;
import com.abhinavgpt.server.service.ActivityTimeService.Recorded;
import com.abhinavgpt.server.service.ActivityTimeService.Span;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.List;
import java.util.Map;
import java.util.Optional;

/** Time that counts although nobody touched the computer. Calls and videos are real work, so only the owner can say that it was a break. */
@Service
public class NoInputService {

    private static final long REVIEW_SECONDS = 20 * 60;
    private static final String THERE = "there";
    private static final String BREAK = "break";
    private static final String REASON = "No input";

    private final NoInputRepository times;
    private final ActivityTimeService activities;
    private final ClientOwners owners;
    private final ClientBlockService blocks;
    private final ExclusionService exclusions;
    private final ApplicationEventPublisher events;

    NoInputService(NoInputRepository times, ActivityTimeService activities, ClientOwners owners, ClientBlockService blocks,
                   ExclusionService exclusions, ApplicationEventPublisher events) {
        this.times = times;
        this.activities = activities;
        this.owners = owners;
        this.blocks = blocks;
        this.exclusions = exclusions;
        this.events = events;
    }

    @Transactional
    public void save(Instant start, Instant end) {
        if (!start.isBefore(end)) return;
        times.save(start, end);
        events.publishEvent(new NowChanged());
    }

    /** Each time on the day it begins, also when it goes on after the day start. */
    public List<NoInputTime> list(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        ActivityTimeService.checkRange(from, to);
        Instant start = ActivityTimeService.startOf(from, zone, dayStartHour);
        List<Stored> found = times.findOverlapping(start, ActivityTimeService.startOf(to.plusDays(1), zone, dayStartHour)).stream()
            .filter(time -> !time.startedAt().isBefore(start)).toList();
        if (found.isEmpty()) return List.of();
        Recorded recorded = activities.load(start, found.stream().map(Stored::endedAt).max(Instant::compareTo).orElseThrow());
        Owners ownerOf = owners.now();
        return found.stream().map(time -> describe(time, recorded, ActivityTimeService.dateOf(time.startedAt(), zone, dayStartHour), now, ownerOf)).toList();
    }

    private NoInputTime describe(Stored time, Recorded all, LocalDate date, Instant now, Owners ownerOf) {
        Recorded recorded = all.during(time.startedAt(), time.endedAt());
        List<Span> spans = activities.spans(BREAK.equals(time.answer()) ? recorded.withExcludedTime() : recorded, time.startedAt(), time.endedAt(), now);
        long seconds = ActivityTimeService.sum(spans) / 1000;
        Activity longest = ActivityTimeService.millisPerActivity(spans).entrySet().stream().max(Map.Entry.comparingByValue()).map(Map.Entry::getKey).orElse(null);
        Optional<ClientRule> owner = longest == null ? Optional.empty() : ownerOf.apply(longest);
        boolean needsAnswer = time.answer() == null && seconds >= REVIEW_SECONDS && !blocks.isBilled(time.startedAt(), time.endedAt());
        return new NoInputTime(time.id(), date, time.startedAt(), time.endedAt(), seconds, time.answer(), needsAnswer,
            longest == null ? null : longest.appName(), longest == null ? null : longest.detail(),
            owner.map(ClientRule::client).orElse(null), owner.map(ClientRule::project).orElse(null));
    }

    /** Answers what the owner said before, for undo. */
    @Transactional
    public Answer answer(long id, String answer, Instant now) {
        if (answer != null && !answer.equals(THERE) && !answer.equals(BREAK)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "answer must be " + THERE + ", " + BREAK + " or null");
        }
        Stored time = times.lock(id).orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "no time without input with id " + id));
        Long exclusion = time.exclusionId();
        if (exclusion != null && !BREAK.equals(answer)) {
            exclusions.restore(exclusion);
            exclusion = null;
        } else if (exclusion == null && BREAK.equals(answer)) {
            exclusion = exclusions.add(new ExclusionRequest(time.startedAt(), time.endedAt(), REASON), now).id();
        }
        times.answer(id, THERE.equals(answer), exclusion);
        events.publishEvent(new NowChanged());
        return new Answer(id, time.answer());
    }
}
