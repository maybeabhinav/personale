package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.BillingOverview;
import com.abhinavgpt.server.dto.ClientSettings;
import com.abhinavgpt.server.dto.DeliveredWork;
import com.abhinavgpt.server.dto.Invoice;
import com.abhinavgpt.server.dto.InvoiceItem;
import com.abhinavgpt.server.dto.OpenMonth;
import com.abhinavgpt.server.dto.Statement;
import com.abhinavgpt.server.dto.StatementRequest;
import com.abhinavgpt.server.dto.TimesheetRow;
import com.abhinavgpt.server.entity.BilledPeriod;
import com.abhinavgpt.server.repository.BilledPeriodRepository;
import com.abhinavgpt.server.repository.InvoiceRepository;
import com.abhinavgpt.server.repository.ProjectRateRepository;
import com.abhinavgpt.server.service.TimesheetService.ClientRow;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.function.Function;
import java.util.stream.Collectors;
import java.util.stream.LongStream;
import java.util.stream.Stream;

/** What a client owes for a time. A billed period keeps the rates and the rounding it was billed with. */
@Service
public class StatementService {

    static final long MAX_RATE = 99_999_999;
    private static final int MAX_ROUNDING = 1440;
    private static final int MAX_TAX_PERCENT = 100;

    private static final int MAX_DUE_DAYS = 365;
    private static final int MAX_ITEMS = 50;
    private static final int MAX_ITEM_TEXT = 500;
    private static final int MAX_QUANTITY = 100_000;
    private static final int MAX_MONTHS = 24;
    private static final long SHORTEST_OPEN = 60;
    private static final Set<String> LAYOUTS = Set.of("day", "project", "line");

    /** The values the caller uses for time that is not billed. A rate counts for every line. `tax` and `layout` win over the values of the client. */
    public record Terms(BigDecimal rate, int rounding, BigDecimal tax, BigDecimal taxPercent, String currency, Integer dueDays, String layout) {
        public Terms(int rounding, BigDecimal taxPercent, String currency) {
            this(null, rounding, null, taxPercent, currency, null, null);
        }
    }

    private record Rates(BigDecimal client, Map<String, BigDecimal> projects) {
        BigDecimal of(String project) {
            BigDecimal rate = project == null ? client : projects.getOrDefault(project, client);
            return rate == null ? BigDecimal.ZERO.setScale(2) : StatementMath.money(rate);
        }
    }

    /** A line with the currency it is owed in. An open line has no period. */
    private record Item(Statement.Line line, String currency, BilledPeriod period) {
        String project() {
            return Objects.requireNonNullElse(line.project(), "");
        }
    }

    /** A statement with its lines and the billed periods that touch its days. */
    private record Bill(Statement statement, List<Item> items, List<BilledPeriod> periods) {
        boolean hasTime() {
            return !items.isEmpty();
        }

        Boolean mixedCurrency() {
            return statement.lines().stream().anyMatch(line -> line.currency() != null) ? true : null;
        }
    }

    private record ClientBill(Bill whole, List<Bill> projects, boolean perProject) {
        List<Bill> invoiced() {
            return perProject ? projects : List.of(whole);
        }

        long openSeconds() {
            return whole.items().stream().filter(item -> item.period() == null).mapToLong(item -> item.line().seconds()).sum();
        }
    }

    private record Days(LocalDate from, LocalDate to, int dayStartHour) {}

    /** All that the statements of one client need: its open rows, the lines of its billed periods and the terms of now. */
    private record Work(String client, List<TimesheetRow> open, List<Item> fixed, List<BilledPeriod> periods, ClientSettings profile, Terms terms,
                        List<Invoice> sent) {
        String currency() {
            return Objects.requireNonNullElse(profile.currency(), terms.currency());
        }

        Rates rates() {
            return terms.rate() != null ? new Rates(terms.rate(), Map.of()) : new Rates(profile.rate(), profile.projectRates());
        }

        /** An invoice keeps the tax it was printed with. */
        BigDecimal taxPercent(Optional<BilledPeriod> period, boolean isInvoice) {
            if (terms.tax() != null && !isInvoice) return terms.tax();
            return period.flatMap(fixed -> invoiceOf(fixed.id(), sent)).map(StatementService::taxPercentOf)
                .orElse(Objects.requireNonNullElse(profile.taxPercent(), terms.taxPercent()));
        }
    }

    private final TimesheetService timesheets;
    private final ClientReportService reports;
    private final ClientProfileService profiles;
    private final BilledPeriodRepository billed;
    private final ProjectRateRepository projectRates;
    private final InvoiceRepository invoices;

    public StatementService(TimesheetService timesheets, ClientReportService reports, ClientProfileService profiles,
                            BilledPeriodRepository billed, ProjectRateRepository projectRates, InvoiceRepository invoices) {
        this.timesheets = timesheets;
        this.reports = reports;
        this.profiles = profiles;
        this.billed = billed;
        this.projectRates = projectRates;
        this.invoices = invoices;
    }

    public Statement statement(StatementRequest request, ZoneId zone, Instant now) {
        String client = request.client();
        LocalDate from = request.from();
        LocalDate to = request.to();
        if (client == null || from == null || to == null) throw badRequest("client, from and to are required");
        Terms terms = new Terms(request.rate(), Objects.requireNonNullElse(request.rounding(), 0), request.tax(),
            Objects.requireNonNullElse(request.taxPercent(), BigDecimal.ZERO), Objects.requireNonNullElse(request.currency(), ""),
            request.dueDays(), ClientProfileService.clean(request.layout()));
        check(terms);
        List<InvoiceItem> items = priced(Objects.requireNonNullElse(request.items(), List.of()));
        ActivityTimeService.checkRange(from, to);
        List<BilledPeriod> periods = periodsOf(client, billed.findAllSorted(), from, to);
        Days days = new Days(from, to, Math.clamp(Objects.requireNonNullElse(request.dayStartHour(), 0), 0, 23));
        List<Invoice> sent = sent();
        List<InvoiceItem> extras = invoiceOfExactly(periods, request.project(), from, to, sent).map(known -> invoices.findItems(known.id())).orElse(items);
        return bill(work(client, days, periods, sent, profiles.find(client), terms, zone, reader(client, zone, now)), request.project(), from, to, extras).statement();
    }

    public BillingOverview overview(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour, Terms terms) {
        List<Invoice> sent = sent();
        List<ClientBill> clients = clientBills(from, to, zone, now, dayStartHour, terms, sent);
        return new BillingOverview(from, to, unassignedSeconds(from, to, zone, now, dayStartHour),
            clients.stream().flatMap(client -> client.projects().stream()).map(bill -> row(bill, sent)).toList(),
            clients.stream().map(client -> client(client, sent)).toList(), totals(clients, sent, from, to));
    }

    /** The last completed months that still have client time that is not billed, or time without a client. */
    public List<OpenMonth> openMonths(int count, LocalDate today, ZoneId zone, Instant now, int dayStartHour, Terms terms) {
        if (count < 1 || count > MAX_MONTHS) throw badRequest("count is 1 to " + MAX_MONTHS);
        ActivityTimeService.checkRange(today, today);
        List<Invoice> sent = sent();
        return LongStream.rangeClosed(1, count).mapToObj(today.withDayOfMonth(1)::minusMonths)
            .map(first -> openMonth(first, zone, now, dayStartHour, terms, sent))
            .filter(month -> !month.clients().isEmpty() || !month.open().isEmpty() || month.unassignedSeconds() >= SHORTEST_OPEN).toList();
    }

    private OpenMonth openMonth(LocalDate first, ZoneId zone, Instant now, int dayStartHour, Terms terms, List<Invoice> sent) {
        LocalDate last = first.plusMonths(1).minusDays(1);
        List<ClientBill> clients = clientBills(first, last, zone, now, dayStartHour, terms, sent);
        return new OpenMonth(first.toString().substring(0, 7), first, last,
            clients.stream().filter(client -> client.openSeconds() >= SHORTEST_OPEN).map(client -> client.whole().statement().client()).toList(),
            totals(clients, sent, first, last).stream().filter(total -> total.openAmount().signum() > 0)
                .map(total -> new OpenMonth.Amount(total.currency(), total.openAmount())).toList(),
            unassignedSeconds(first, last, zone, now, dayStartHour));
    }

    private long unassignedSeconds(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        return reports.report(from, to, zone, now, dayStartHour, 0).unmatchedSeconds();
    }

    private List<ClientBill> clientBills(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour, Terms terms, List<Invoice> sent) {
        check(terms);
        ActivityTimeService.checkRange(from, to);
        Days days = new Days(from, to, dayStartHour);
        Function<Days, List<ClientRow>> rowsOf = reader(null, zone, now);
        Map<String, ClientSettings> settings = profiles.list().stream().collect(Collectors.toMap(ClientSettings::client, Function.identity()));
        List<BilledPeriod> periods = billed.findAllSorted().stream().filter(period -> period.touches(from, to)).toList();
        return Stream.concat(rowsOf.apply(days).stream().map(ClientRow::client), periods.stream().map(BilledPeriod::client))
            .distinct().sorted().map(client -> clientBill(work(client, days, periodsOf(client, periods, from, to), sent,
                settings.getOrDefault(client, ClientProfileService.unknown(client)), terms, zone, rowsOf), from, to))
            .filter(client -> client.whole().hasTime()).toList();
    }

    public List<DeliveredWork> day(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        List<BilledPeriod> periods = billed.findAllSorted();
        return timesheets.rows(date, date, zone, now, dayStartHour).stream().map(entry -> {
            TimesheetRow row = entry.row();
            boolean isBilled = periods.stream().anyMatch(period -> period.holds(entry.client(), row.project()) && period.touches(date, date));
            return new DeliveredWork(entry.client(), row.project(), row.seconds(), row.note(), row.descriptions(), row.raw(), isBilled);
        }).sorted(Comparator.comparingLong(DeliveredWork::seconds).reversed()).toList();
    }

    private Function<Days, List<ClientRow>> reader(String client, ZoneId zone, Instant now) {
        Map<Days, List<ClientRow>> known = new HashMap<>();
        return wanted -> known.computeIfAbsent(wanted, days ->
            timesheets.billedAndOpenRows(client, days.from(), days.to(), zone, now, days.dayStartHour()));
    }

    private List<Invoice> sent() {
        return invoices.findAll().stream().filter(invoice -> !invoice.canceled()).toList();
    }

    private Work work(String client, Days days, List<BilledPeriod> periods, List<Invoice> sent, ClientSettings profile, Terms terms, ZoneId zone,
                      Function<Days, List<ClientRow>> rowsOf) {
        List<TimesheetRow> open = rowsOf.apply(days).stream().filter(row -> row.client().equals(client) && !row.billed()).map(ClientRow::row).toList();
        Work now = new Work(client, open, List.of(), periods, profile, terms, sent);
        List<Item> fixed = periods.stream().flatMap(period -> linesOf(period, currencyOf(period, sent, now.currency()),
            rowsOf.apply(new Days(period.fromDate(), period.toDate(), period.dayStartHour(zone)))).stream())
            .filter(item -> !isOutside(LocalDate.parse(item.line().date()), days)).toList();
        return new Work(client, open, fixed, periods, profile, terms, sent);
    }

    /** Always all lines of the period, because without rounding a line depends on the lines before it. */
    private List<Item> linesOf(BilledPeriod period, String currency, List<ClientRow> rows) {
        List<TimesheetRow> own = rows.stream().filter(row -> row.billed() && period.holds(row.client(), row.row().project())).map(ClientRow::row).toList();
        return StatementMath.lines(own, Objects.requireNonNullElse(period.rounding(), 0), ratesOf(period)::of).stream()
            .map(line -> new Item(line, currency, period)).toList();
    }

    private Rates ratesOf(BilledPeriod period) {
        return new Rates(period.rate(), projectRates.findFrozen(period.id()));
    }

    private static boolean isOutside(LocalDate date, Days days) {
        return date.isBefore(days.from()) || date.isAfter(days.to());
    }

    /** A period that was billed before currencies were kept has the currency of its invoice. */
    private static String currencyOf(BilledPeriod period, List<Invoice> sent, String current) {
        if (period.currency() != null) return period.currency();
        return invoiceOf(period.id(), sent).map(Invoice::currency).orElse(current);
    }

    /** Without a period of one project, a client with one project has the same statement for the client and the project. */
    private ClientBill clientBill(Work work, LocalDate from, LocalDate to) {
        boolean perProject = work.periods().stream().anyMatch(period -> period.project() != null);
        Bill whole = bill(work, null, from, to, List.of());
        List<String> projects = whole.items().stream().map(Item::project).distinct().sorted().toList();
        if (projects.size() == 1 && !perProject) return new ClientBill(whole, List.of(whole), false);
        return new ClientBill(whole, projects.stream().map(project -> bill(work, project, from, to, List.of())).filter(Bill::hasTime).toList(), perProject);
    }

    /** The statement of a billed period holds the time of that period only, and the sums of its invoice. Each other statement has its billed lines unchanged and prices only the open ones. */
    private Bill bill(Work work, String project, LocalDate from, LocalDate to, List<InvoiceItem> extras) {
        Terms terms = work.terms();
        Optional<BilledPeriod> period = covering(work.periods(), work.client(), project, from, to);
        Rates rates = period.map(this::ratesOf).orElseGet(work::rates);
        List<Item> items = new ArrayList<>(work.fixed());
        if (period.isEmpty()) items.addAll(openItems(work, project));
        items.removeIf(item -> project != null && !project.equals(item.project()));
        items.sort(Comparator.comparing((Item item) -> item.line().date()).thenComparing(Item::project));

        List<String> currencies = items.stream().map(Item::currency).distinct().toList();
        String currency = currencies.size() == 1 ? currencies.getFirst() : work.currency();
        List<Statement.Line> lines = items.stream().map(item -> item.currency().equals(currency) ? item.line() : item.line().in(item.currency())).toList();
        boolean isUniform = lines.stream().map(Statement.Line::rate).distinct().count() < 2;
        BigDecimal timeNet = StatementMath.sum(lines.stream().filter(line -> line.currency() == null).toList(), Statement.Line::amount);
        BigDecimal itemsNet = StatementMath.sum(extras, InvoiceItem::amount);
        Optional<Invoice> invoice = invoiceOfExactly(work.periods(), project, from, to, work.sent());
        BigDecimal net = invoice.map(Invoice::net).orElse(timeNet.add(itemsNet));
        BigDecimal taxPercent = work.taxPercent(period, invoice.isPresent());
        BigDecimal tax = invoice.map(Invoice::tax).orElse(StatementMath.tax(net, taxPercent));
        String layout = Stream.of(terms.layout(), work.profile().invoiceLayout()).filter(Objects::nonNull).findFirst().orElse("day");
        Statement statement = new Statement(work.client(), project, from, to,
            period.map(fixed -> Objects.requireNonNullElse(fixed.rounding(), 0)).orElse(terms.rounding()), taxPercent, currency,
            isUniform && !lines.isEmpty() ? lines.getFirst().rate() : rates.of(null), isUniform, period.map(BilledPeriod::id).orElse(null), lines,
            lines.stream().mapToLong(Statement.Line::seconds).sum(), StatementMath.sum(lines, Statement.Line::hours), net, tax, net.add(tax),
            lines.stream().filter(line -> line.raw() && line.note() == null).count(), layout,
            work.profile().dueDays() == null ? terms.dueDays() : work.profile().dueDays(), work.profile().invoiceNote(),
            StatementMath.invoiceLines(lines, layout, from + " to " + to), extras, timeNet, itemsNet);
        return new Bill(statement, items, work.periods().stream().filter(known -> project == null || known.holds(work.client(), project)).toList());
    }

    private static List<Item> openItems(Work work, String project) {
        List<TimesheetRow> rows = work.open().stream()
            .filter(row -> project == null || project.equals(Objects.requireNonNullElse(row.project(), ""))).toList();
        return StatementMath.lines(rows, work.terms().rounding(), work.rates()::of).stream().map(line -> new Item(line, work.currency(), null)).toList();
    }

    private static List<BilledPeriod> periodsOf(String client, List<BilledPeriod> periods, LocalDate from, LocalDate to) {
        return periods.stream().filter(period -> period.client().equals(client) && period.touches(from, to)).toList();
    }

    private static Optional<BilledPeriod> covering(List<BilledPeriod> periods, String client, String project, LocalDate from, LocalDate to) {
        return periods.stream().filter(period -> period.client().equals(client) && period.isWhole(from, to)
            && (period.project() == null || period.project().equals(project))).findFirst();
    }

    private static BillingOverview.Row row(Bill bill, List<Invoice> sent) {
        Statement statement = bill.statement();
        List<BillingOverview.Period> parts = statement.billedId() != null ? List.of() : bill.periods().stream().map(StatementService::summary).toList();
        return new BillingOverview.Row(statement.client(), statement.lines().getFirst().project(), statement.seconds(), statement.hours(),
            statement.rate(), statement.currency(), statement.timeNet(), statement.lines().size(), statement.missing(),
            billedPeriod(bill), parts, invoice(statement, sent), bill.mixedCurrency(), statement.uniformRate());
    }

    private static BillingOverview.Client client(ClientBill client, List<Invoice> sent) {
        Statement statement = client.whole().statement();
        return new BillingOverview.Client(statement.client(), statement.seconds(), statement.hours(), statement.timeNet(), statement.currency(),
            statement.lines().size(), statement.missing(), billedPeriod(client.whole()), invoice(statement, sent), client.perProject(),
            client.whole().mixedCurrency(), statement.uniformRate());
    }

    private static BillingOverview.Period billedPeriod(Bill bill) {
        return bill.periods().stream().filter(period -> period.id().equals(bill.statement().billedId())).findFirst()
            .map(StatementService::summary).orElse(null);
    }

    private static BillingOverview.Period summary(BilledPeriod period) {
        return new BillingOverview.Period(period.id(), period.fromDate(), period.toDate(), period.project(), period.seconds());
    }

    private static BillingOverview.InvoiceSummary invoice(Statement statement, List<Invoice> sent) {
        return invoiceOf(statement.billedId(), sent)
            .map(known -> new BillingOverview.InvoiceSummary(known.id(), known.number(), known.paidOn(), known.canceled(), known.net(), known.tax(),
                known.currency(), known.gross())).orElse(null);
    }

    private static Optional<Invoice> invoiceOf(Long period, List<Invoice> sent) {
        return sent.stream().filter(known -> known.billedId().equals(period)).findFirst();
    }

    private static Optional<Invoice> invoiceOfExactly(List<BilledPeriod> periods, String project, LocalDate from, LocalDate to, List<Invoice> sent) {
        return periods.stream().filter(period -> period.isExactly(project, from, to)).findFirst().flatMap(period -> invoiceOf(period.id(), sent));
    }

    private static BigDecimal taxPercentOf(Invoice invoice) {
        return invoice.taxPercent() != null ? invoice.taxPercent() : StatementMath.percentOf(invoice.net(), invoice.tax());
    }

    /** The items of an invoice count in a range that holds its whole period. */
    private static List<BillingOverview.Total> totals(List<ClientBill> clients, List<Invoice> sent, LocalDate from, LocalDate to) {
        List<Bill> bills = clients.stream().flatMap(client -> client.invoiced().stream()).toList();
        Set<Long> periods = bills.stream().flatMap(bill -> bill.items().stream()).map(Item::period).filter(Objects::nonNull).map(BilledPeriod::id)
            .collect(Collectors.toSet());
        List<Invoice> whole = sent.stream().filter(invoice -> periods.contains(invoice.billedId())
            && !invoice.fromDate().isBefore(from) && !invoice.toDate().isAfter(to)).toList();
        Map<String, List<Item>> currencies = bills.stream().flatMap(bill -> bill.items().stream()).collect(
            Collectors.groupingBy(Item::currency, LinkedHashMap::new, Collectors.toList()));
        return currencies.entrySet().stream().map(entry -> {
            List<Item> items = entry.getValue();
            BigDecimal extras = StatementMath.sum(whole.stream().filter(invoice -> invoice.currency().equals(entry.getKey())).toList(), Invoice::itemsNet);
            BigDecimal amount = StatementMath.sum(items, item -> item.line().amount()).add(extras);
            BigDecimal billedAmount = StatementMath.sum(items.stream().filter(item -> item.period() != null).toList(), item -> item.line().amount()).add(extras);
            return new BillingOverview.Total(entry.getKey(), StatementMath.sum(items, item -> item.line().hours()), amount, billedAmount,
                amount.subtract(billedAmount));
        }).toList();
    }

    private static void check(Terms terms) {
        check(terms.rate(), terms.rounding());
        checkTerms(terms.tax(), terms.dueDays(), terms.layout());
        checkTerms(terms.taxPercent(), null, null);
    }

    static void checkTerms(BigDecimal taxPercent, Integer dueDays, String layout) {
        if (taxPercent != null && !StatementMath.isNumber(taxPercent, MAX_TAX_PERCENT)) throw badRequest("tax is 0 to " + MAX_TAX_PERCENT + " percent");
        if (dueDays != null && (dueDays < 0 || dueDays > MAX_DUE_DAYS)) throw badRequest("days to pay are 0 to " + MAX_DUE_DAYS);
        if (layout != null && !LAYOUTS.contains(layout)) throw badRequest("the layout is day, project or line");
    }

    private static List<InvoiceItem> priced(List<InvoiceItem> items) {
        if (items.size() > MAX_ITEMS || items.stream().anyMatch(StatementService::isWrong)) {
            throw badRequest("an invoice has at most " + MAX_ITEMS + " items, each with a text, a quantity of at most 3 decimals and a price of at most 2");
        }
        return items.stream().map(StatementMath::priced).toList();
    }

    private static boolean isWrong(InvoiceItem item) {
        return item == null || item.text() == null || item.text().isBlank() || item.text().length() > MAX_ITEM_TEXT
            || item.quantity() == null || item.quantity().signum() == 0 || !hasDecimals(item.quantity(), MAX_QUANTITY, 3)
            || item.price() == null || !hasDecimals(item.price().abs(), MAX_RATE, 2);
    }

    private static boolean hasDecimals(BigDecimal number, long max, int decimals) {
        return StatementMath.isNumber(number, max) && number.stripTrailingZeros().scale() <= decimals;
    }

    private static ResponseStatusException badRequest(String message) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, message);
    }

    static void check(BigDecimal rate, int rounding) {
        if (rounding < 0 || rounding > MAX_ROUNDING || rate != null && !StatementMath.isNumber(rate, MAX_RATE)) {
            throw badRequest("a rate is 0 to " + MAX_RATE + ", and rounding is 0 to " + MAX_ROUNDING + " minutes");
        }
    }
}
