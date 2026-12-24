package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.BillRequest;
import com.abhinavgpt.server.dto.ClientSettings;
import com.abhinavgpt.server.entity.BilledPeriod;
import com.abhinavgpt.server.entity.ClientBlock;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.BilledPeriodRepository;
import com.abhinavgpt.server.repository.ClientBlockRepository;
import com.abhinavgpt.server.repository.ClientRuleRepository;
import com.abhinavgpt.server.repository.InvoiceRepository;
import com.abhinavgpt.server.repository.ProjectRateRepository;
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

/** A billed period gives every matched minute to the client as an exact block and keeps its rates, so no later rule or rate can change it. */
@Service
public class BillingService {

    private final BilledPeriodRepository billed;
    private final ClientBlockRepository blocks;
    private final ClientRuleRepository rules;
    private final ActivityTimeService activities;
    private final ClientProfileService profiles;
    private final ProjectRateRepository projectRates;
    private final InvoiceRepository invoices;

    public BillingService(BilledPeriodRepository billed, ClientBlockRepository blocks, ClientRuleRepository rules,
                          ActivityTimeService activities, ClientProfileService profiles, ProjectRateRepository projectRates,
                          InvoiceRepository invoices) {
        this.invoices = invoices;
        this.profiles = profiles;
        this.projectRates = projectRates;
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
        StatementService.check(request.rate(), Objects.requireNonNullElse(request.rounding(), 0));
        String currency = ClientProfileService.clean(request.currency());
        if (currency != null && currency.length() > ClientProfileService.MAX_CURRENCY) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "a currency has at most " + ClientProfileService.MAX_CURRENCY + " characters");
        }
        int shift = Math.clamp(request.dayStartHour(), 0, 23);
        Instant start = ActivityTimeService.startOf(request.from(), zone, shift);
        Instant end = ActivityTimeService.startOf(request.to().plusDays(1), zone, shift);
        if (end.isAfter(now)) throw new ResponseStatusException(HttpStatus.CONFLICT, "this period has not ended yet");
        if (billed.findOverlapping(start, end).stream().anyMatch(period -> isSame(period, request))) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "a part of this period is already billed");
        }

        ClientMatcher matcher = new ClientMatcher(rules.findAllSorted());
        List<ClientBlock> matched = new ArrayList<>();
        long millis = 0;
        for (LocalDate date = request.from(); !date.isAfter(request.to()); date = date.plusDays(1)) {
            for (Span span : activities.spans(date, zone, now, shift)) {
                Optional<ClientRule> owner = ClientReportService.ownerOf(span.activity(), matcher)
                    .filter(rule -> rule.client().equals(request.client())
                        && (request.project() == null || request.project().equals(Objects.requireNonNullElse(rule.project(), ""))));
                if (owner.isEmpty()) continue;
                millis += Duration.between(span.from(), span.to()).toMillis();
                if (span.activity().client() == null) append(matched, span, owner.get());
            }
        }
        if (millis == 0) throw new ResponseStatusException(HttpStatus.CONFLICT, request.client() + " has no time in this period");
        for (BilledPeriod old : billed.findReopened(request.client(), start, end)) {
            if (!isSame(old, request)) continue;
            blocks.deleteAll(blocks.findByBilledId(old.id()));
            billed.delete(old);
        }
        ClientSettings profile = profiles.find(request.client());
        BilledPeriod period = billed.save(new BilledPeriod(null, request.client(), request.project(), request.from(), request.to(), start, end,
            millis / 1000, request.rate() == null ? profile.rate() : request.rate(), request.rounding(), now, null,
            profile.currency() == null ? currency : profile.currency()));
        blocks.saveAll(matched.stream().map(block -> new ClientBlock(null, block.startedAt(), block.endedAt(), block.client(),
            block.project(), period.id())).toList());
        if (request.rate() == null) projectRates.freeze(period.id(), profile.projectRates());
        return period;
    }

    Optional<BilledPeriod> covering(BillRequest request) {
        return billed.findAllSorted().stream().filter(period -> period.client().equals(request.client())
            && Objects.equals(period.project(), request.project())
            && period.fromDate().equals(request.from()) && period.toDate().equals(request.to())).findFirst();
    }

    @Transactional
    public void reopen(long id, Instant now) {
        invoices.findNumberOf(id).ifPresent(number -> {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Invoice " + number + " holds this period. Cancel it first.");
        });
        billed.save(find(id).reopened(now));
    }

    /** For an invoice that goes. A period that is gone already needs nothing. */
    void release(long id, Instant now) {
        billed.findById(id).ifPresent(period -> billed.save(period.reopened(now)));
    }

    /** Fixes the same minutes again, not the ones that match the rules of today. */
    @Transactional
    public BilledPeriod restore(long id) {
        BilledPeriod period = find(id);
        if (period.reopenedAt() == null) return period;
        if (!isUnchanged(period)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "time in this period changed since it was reopened. Mark it as billed again.");
        }
        return billed.save(period.reopened(null));
    }

    boolean canRestore(long id) {
        return billed.findById(id).filter(period -> period.reopenedAt() == null || isUnchanged(period)).isPresent();
    }

    /** Its hours are still free for it, and its blocks still give the same time. */
    private boolean isUnchanged(BilledPeriod period) {
        boolean isTaken = billed.findOverlapping(period.startedAt(), period.endedAt()).stream()
            .anyMatch(other -> other.client().equals(period.client())
                && (other.project() == null || period.project() == null || other.project().equals(period.project())));
        List<ClientBlock> own = blocks.findByBilledId(period.id());
        List<ClientBlock> edited = blocks.findOverlapping(period.startedAt(), period.endedAt());
        boolean isEdited = own.stream().anyMatch(block -> edited.stream()
            .anyMatch(other -> other.startedAt().isBefore(block.endedAt()) && other.endedAt().isAfter(block.startedAt())));
        if (isTaken || isEdited) return false;
        ActivityTimeService.Recorded recorded = activities.load(period.startedAt(), period.endedAt()).with(period.reopened(null), own);
        long seconds = ActivityTimeService.sum(activities.spans(recorded, period.startedAt(), period.endedAt(), period.endedAt()).stream()
            .filter(span -> period.holds(span.activity().client(), span.activity().project())).toList()) / 1000;
        return seconds == period.seconds();
    }

    private BilledPeriod find(long id) {
        return billed.findById(id).orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "no billed period with id " + id));
    }

    private static boolean isSame(BilledPeriod period, BillRequest request) {
        return period.client().equals(request.client())
            && (period.project() == null || request.project() == null || period.project().equals(request.project()));
    }

    private static void append(List<ClientBlock> matched, Span span, ClientRule owner) {
        ClientBlock last = matched.isEmpty() ? null : matched.getLast();
        boolean continues = last != null && last.endedAt().equals(span.from()) && Objects.equals(last.project(), owner.project());
        if (continues) matched.removeLast();
        matched.add(new ClientBlock(null, continues ? last.startedAt() : span.from(), span.to(), owner.client(), owner.project(), null));
    }
}
