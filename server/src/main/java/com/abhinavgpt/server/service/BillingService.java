package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.BillRequest;
import com.abhinavgpt.server.entity.BilledPeriod;
import com.abhinavgpt.server.entity.ClientBlock;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.BilledPeriodRepository;
import com.abhinavgpt.server.repository.ClientBlockRepository;
import com.abhinavgpt.server.repository.ClientRuleRepository;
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
import java.util.List;
import java.util.Objects;
import java.util.Optional;

/** A billed period gives every matched minute to the client as an exact block, so no later rule can change it. */
@Service
public class BillingService {

    private final BilledPeriodRepository billed;
    private final ClientBlockRepository blocks;
    private final ClientRuleRepository rules;
    private final ActivityTimeService activities;

    public BillingService(BilledPeriodRepository billed, ClientBlockRepository blocks, ClientRuleRepository rules,
                          ActivityTimeService activities) {
        this.billed = billed;
        this.blocks = blocks;
        this.rules = rules;
        this.activities = activities;
    }

    public List<BilledPeriod> list() {
        return billed.findAllSorted();
    }

    @Transactional
    public BilledPeriod bill(BillRequest request, ZoneId zone, Instant now) {
        if (request.client() == null || request.from() == null || request.to() == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "client, from and to are required");
        }
        ActivityTimeService.checkRange(request.from(), request.to());
        int shift = Math.clamp(request.dayStartHour(), 0, 23);
        Instant start = request.from().atStartOfDay(zone).plusHours(shift).toInstant();
        Instant end = request.to().plusDays(1).atStartOfDay(zone).plusHours(shift).toInstant();
        if (end.isAfter(now)) throw new ResponseStatusException(HttpStatus.CONFLICT, "this period has not ended yet");
        if (billed.findOverlapping(start, end).stream().anyMatch(period -> period.client().equals(request.client()))) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "a part of this period is already billed");
        }

        ClientMatcher matcher = new ClientMatcher(rules.findAllSorted());
        List<ClientBlock> matched = new ArrayList<>();
        long millis = 0;
        for (LocalDate date = request.from(); !date.isAfter(request.to()); date = date.plusDays(1)) {
            for (Span span : activities.spans(date, zone, now, shift)) {
                Optional<ClientRule> owner = ClientReportService.ownerOf(span.activity(), matcher)
                    .filter(rule -> rule.client().equals(request.client()));
                if (owner.isEmpty()) continue;
                millis += Duration.between(span.from(), span.to()).toMillis();
                if (span.activity().client() == null) append(matched, span, owner.get());
            }
        }
        if (millis == 0) throw new ResponseStatusException(HttpStatus.CONFLICT, request.client() + " has no time in this period");
        BilledPeriod period = billed.save(new BilledPeriod(null, request.client(), request.from(), request.to(), start, end,
            millis / 1000, now));
        blocks.saveAll(matched.stream().map(block -> new ClientBlock(null, block.startedAt(), block.endedAt(), block.client(),
            block.project(), period.id())).toList());
        return period;
    }

    @Transactional
    public void reopen(long id) {
        BilledPeriod period = billed.findById(id)
            .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "no billed period with id " + id));
        blocks.findOverlapping(period.startedAt(), period.endedAt()).stream()
            .filter(block -> period.id().equals(block.billedId())).forEach(blocks::delete);
        billed.delete(period);
    }

    private static void append(List<ClientBlock> matched, Span span, ClientRule owner) {
        ClientBlock last = matched.isEmpty() ? null : matched.getLast();
        boolean continues = last != null && last.endedAt().equals(span.from()) && Objects.equals(last.project(), owner.project());
        if (continues) matched.removeLast();
        matched.add(new ClientBlock(null, continues ? last.startedAt() : span.from(), span.to(), owner.client(), owner.project(), null));
    }
}
