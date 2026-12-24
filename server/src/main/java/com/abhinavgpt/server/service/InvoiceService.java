package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.BillRequest;
import com.abhinavgpt.server.dto.Invoice;
import com.abhinavgpt.server.dto.InvoiceRequest;
import com.abhinavgpt.server.dto.InvoiceState;
import com.abhinavgpt.server.dto.Statement;
import com.abhinavgpt.server.repository.InvoiceRepository;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.ZoneId;
import java.util.List;
import java.util.Objects;

/** An invoice keeps its printed page and fixes its period, so it can always be printed again unchanged. */
@Service
public class InvoiceService {

    private static final int MAX_NUMBER = 60;
    private static final int MAX_PAGE = 2_000_000;
    private static final long MAX_AMOUNT = 9_999_999_999L;

    private final InvoiceRepository invoices;
    private final BillingService billing;
    private final StatementService statements;

    public InvoiceService(InvoiceRepository invoices, BillingService billing, StatementService statements) {
        this.statements = statements;
        this.invoices = invoices;
        this.billing = billing;
    }

    public List<Invoice> list() {
        return invoices.findAll();
    }

    public String page(long id) {
        return invoices.findPage(id).orElseThrow(() -> missing(id));
    }

    @Transactional
    public Invoice create(InvoiceRequest request, ZoneId zone, Instant now) {
        BillRequest bill = request.bill();
        boolean isIncomplete = request.number() == null || request.number().isBlank() || request.number().length() > MAX_NUMBER || bill == null
            || request.issuedOn() == null || request.dueOn() == null || request.net() == null || request.tax() == null
            || request.currency() == null || request.page() == null || request.page().length() > MAX_PAGE
            || !StatementMath.isNumber(request.net(), MAX_AMOUNT) || !StatementMath.isNumber(request.tax(), MAX_AMOUNT);
        if (isIncomplete) throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "the invoice is not complete");
        if (invoices.hasNumber(request.number().strip())) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Invoice " + request.number().strip() + " already exists");
        }
        long period = billing.covering(bill).orElseGet(() -> billing.bill(bill, zone, now)).id();
        if (invoices.holds(period)) throw new ResponseStatusException(HttpStatus.CONFLICT, "this period already has an invoice");
        rejectOtherAmounts(request, zone, now);
        return find(invoices.add(request, period));
    }

    @Transactional
    public Invoice update(long id, InvoiceState state, Instant now) {
        Invoice old = find(id);
        if (state.canceled() && !old.canceled()) billing.reopen(old.billedId(), now);
        if (!state.canceled() && old.canceled()) billing.restore(old.billedId());
        invoices.update(id, state);
        return find(id);
    }

    /** Only for undo directly after creation. A sent invoice is canceled instead, so its number is never used twice. */
    @Transactional
    public void delete(long id, Instant now) {
        Invoice old = find(id);
        if (!old.canceled()) billing.reopen(old.billedId(), now);
        invoices.delete(id);
    }

    private void rejectOtherAmounts(InvoiceRequest request, ZoneId zone, Instant now) {
        BillRequest bill = request.bill();
        BigDecimal taxPercent = Objects.requireNonNullElse(request.taxPercent(), BigDecimal.ZERO);
        Statement statement = statements.statement(bill.client(), bill.project(), bill.from(), bill.to(), zone, now, Math.clamp(bill.dayStartHour(), 0, 23),
            new StatementService.Terms(bill.rate(), Objects.requireNonNullElse(bill.rounding(), 0), taxPercent, request.currency()));
        boolean isSame = request.currency().equals(statement.currency()) && StatementMath.money(request.net()).compareTo(statement.net()) == 0
            && (request.taxPercent() == null || StatementMath.money(request.tax()).compareTo(statement.tax()) == 0);
        if (!isSame) throw new ResponseStatusException(HttpStatus.CONFLICT, "The amounts changed. Open the timesheet again.");
    }

    private Invoice find(long id) {
        return invoices.find(id).orElseThrow(() -> missing(id));
    }

    private static ResponseStatusException missing(long id) {
        return new ResponseStatusException(HttpStatus.NOT_FOUND, "no invoice with id " + id);
    }
}
