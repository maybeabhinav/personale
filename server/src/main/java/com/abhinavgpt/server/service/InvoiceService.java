package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.BillRequest;
import com.abhinavgpt.server.dto.Invoice;
import com.abhinavgpt.server.dto.InvoiceEntry;
import com.abhinavgpt.server.dto.InvoiceItem;
import com.abhinavgpt.server.dto.InvoiceRequest;
import com.abhinavgpt.server.dto.InvoiceState;
import com.abhinavgpt.server.dto.InvoiceTotal;
import com.abhinavgpt.server.dto.Statement;
import com.abhinavgpt.server.dto.StatementRequest;
import com.abhinavgpt.server.entity.BilledPeriod;
import com.abhinavgpt.server.repository.InvoiceRepository;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.TreeMap;
import java.util.stream.Collectors;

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

    public List<InvoiceEntry> list(LocalDate today) {
        List<Invoice> all = invoices.findAll();
        Map<Long, List<InvoiceItem>> items = invoices.findItems();
        Set<Long> restorable = invoices.findRestorable();
        return all.stream().map(invoice -> entry(invoice, items.getOrDefault(invoice.id(), List.of()), restorable, today)).toList();
    }

    public List<InvoiceTotal> summary(LocalDate today) {
        return invoices.findAll().stream().filter(invoice -> Set.of("open", "overdue").contains(stateOf(invoice, today)))
            .collect(Collectors.groupingBy(Invoice::currency, TreeMap::new, Collectors.toList())).entrySet().stream().map(currency -> {
                List<Invoice> overdue = currency.getValue().stream().filter(invoice -> "overdue".equals(stateOf(invoice, today))).toList();
                return new InvoiceTotal(currency.getKey(), StatementMath.sum(currency.getValue(), Invoice::gross), StatementMath.sum(overdue, Invoice::gross),
                    currency.getValue().size(), overdue.size());
            }).toList();
    }

    public String page(long id) {
        return invoices.findPage(id).orElseThrow(() -> missing(id));
    }

    @Transactional
    public InvoiceEntry create(InvoiceRequest request, LocalDate today, ZoneId zone, Instant now) {
        BillRequest bill = request.bill();
        boolean isIncomplete = request.number() == null || request.number().isBlank() || request.number().length() > MAX_NUMBER || bill == null
            || request.issuedOn() == null || request.net() == null || request.tax() == null
            || request.currency() == null || request.page() == null || request.page().length() > MAX_PAGE
            || !StatementMath.isNumber(request.net(), MAX_AMOUNT) || !StatementMath.isNumber(request.tax(), MAX_AMOUNT);
        if (isIncomplete) throw badRequest("the invoice is not complete, or its amount is below 0 or too large");
        ActivityTimeService.checkYears(request.issuedOn(), Objects.requireNonNullElse(request.dueOn(), request.issuedOn()));
        if (request.dueOn() != null && request.dueOn().isBefore(request.issuedOn())) throw badRequest("The due date is before the invoice date");
        if (invoices.hasNumber(request.number().strip())) throw conflict("Invoice " + request.number().strip() + " already exists");
        Optional<BilledPeriod> known = billing.covering(bill);
        long period = known.orElseGet(() -> billing.bill(bill, zone, now)).id();
        if (invoices.findNumberOf(period).isPresent()) throw conflict("this period already has an invoice");
        Statement statement = statementOf(request, zone, now);
        rejectOtherAmounts(request, statement);
        return entry(find(invoices.add(request, statement, period, known.isEmpty())), today);
    }

    @Transactional
    public InvoiceEntry update(long id, InvoiceState state, LocalDate today, Instant now) {
        Invoice old = find(id);
        LocalDate tomorrow = LocalDate.now().plusDays(1);
        boolean isWrongDay = state.paidOn() != null && !invoices.wasPaidOn(id, state.paidOn())
            && (state.paidOn().isBefore(old.issuedOn()) || state.paidOn().isAfter(today) || state.paidOn().isAfter(tomorrow));
        if (isWrongDay) throw badRequest("The payment date is from the invoice date to today");
        boolean madePeriod = old.madePeriod();
        if (state.canceled() && !old.canceled()) release(old, now);
        if (!state.canceled() && old.canceled()) {
            if (!canBeUsedAgain(old)) throw conflict("The hours of invoice " + old.number() + " are billed again or changed. Create a new invoice.");
            madePeriod = billing.isReopened(old.billedId());
            billing.restore(old.billedId());
        }
        invoices.update(id, state, madePeriod);
        return entry(find(id), today);
    }

    /** Only for undo directly after creation. A sent invoice is canceled instead, so its number is never used twice. */
    @Transactional
    public void delete(long id, Instant now) {
        Invoice old = find(id);
        if (!old.canceled()) release(old, now);
        invoices.delete(id);
    }

    private void release(Invoice invoice, Instant now) {
        if (invoice.madePeriod()) billing.release(invoice.billedId(), now);
    }

    private boolean canBeUsedAgain(Invoice invoice) {
        return invoices.findNumberOf(invoice.billedId()).isEmpty() && billing.canRestore(invoice.billedId());
    }

    private InvoiceEntry entry(Invoice invoice, LocalDate today) {
        return entry(invoice, invoices.findItems(invoice.id()), invoices.findRestorable(), today);
    }

    private InvoiceEntry entry(Invoice invoice, List<InvoiceItem> items, Set<Long> restorable, LocalDate today) {
        return new InvoiceEntry(invoice, invoice.gross(), stateOf(invoice, today), restorable.contains(invoice.id()), items);
    }

    /** A due date on the invoice date was never printed: it is how an invoice without a due date was stored before. */
    private static String stateOf(Invoice invoice, LocalDate today) {
        if (invoice.canceled()) return "canceled";
        if (invoice.paidOn() != null) return "paid";
        boolean hasDueDate = invoice.dueOn() != null && invoice.dueOn().isAfter(invoice.issuedOn());
        return hasDueDate && invoice.dueOn().isBefore(today) ? "overdue" : "open";
    }

    private Statement statementOf(InvoiceRequest request, ZoneId zone, Instant now) {
        BillRequest bill = request.bill();
        return statements.statement(new StatementRequest(bill.client(), bill.project(), bill.from(), bill.to(), bill.dayStartHour(), bill.rounding(),
            bill.rate(), request.taxPercent(), null, request.currency(), null, request.layout(), request.items()), zone, now);
    }

    private static void rejectOtherAmounts(InvoiceRequest request, Statement statement) {
        boolean isSame = request.currency().equals(statement.currency()) && StatementMath.money(request.net()).compareTo(statement.net()) == 0
            && StatementMath.money(request.tax()).compareTo(statement.tax()) == 0;
        if (!isSame) throw conflict("The amounts changed. Open the timesheet again.");
    }

    private Invoice find(long id) {
        return invoices.find(id).orElseThrow(() -> missing(id));
    }

    private static ResponseStatusException badRequest(String message) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, message);
    }

    private static ResponseStatusException conflict(String message) {
        return new ResponseStatusException(HttpStatus.CONFLICT, message);
    }

    private static ResponseStatusException missing(long id) {
        return new ResponseStatusException(HttpStatus.NOT_FOUND, "no invoice with id " + id);
    }
}
