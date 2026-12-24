package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.BillingOverview;
import com.abhinavgpt.server.dto.ClientSettings;
import com.abhinavgpt.server.dto.DeliveredWork;
import com.abhinavgpt.server.dto.Invoice;
import com.abhinavgpt.server.dto.Statement;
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
import java.util.function.Function;
import java.util.stream.Collectors;
import java.util.stream.Stream;

/** What a client owes for a time. A billed period keeps the rates and the rounding it was billed with. */
@Service
public class StatementService {

    static final long MAX_RATE = 99_999_999;
    private static final int MAX_ROUNDING = 1440;
    private static final int MAX_TAX_PERCENT = 100;

    /** The values the caller uses for time that is not billed. A rate counts for every line. */
    public record Terms(BigDecimal rate, int rounding, BigDecimal taxPercent, String currency) {}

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
    }

    private record Days(LocalDate from, LocalDate to, int dayStartHour) {}

    /** All that the statements of one client need: its open rows, the lines of its billed periods and the terms of now. */
    private record Work(String client, List<TimesheetRow> open, List<Item> fixed, List<BilledPeriod> periods, ClientSettings profile, Terms terms) {
        String currency() {
            return Objects.requireNonNullElse(profile.currency(), terms.currency());
        }

        Rates rates() {
            return terms.rate() != null ? new Rates(terms.rate(), Map.of()) : new Rates(profile.rate(), profile.projectRates());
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

    public Statement statement(String client, String project, LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour, Terms terms) {
        check(terms);
        ActivityTimeService.checkRange(from, to);
        List<BilledPeriod> periods = periodsOf(client, billed.findAllSorted(), from, to);
        Days days = new Days(from, to, dayStartHour);
        return bill(work(client, days, periods, sent(), profiles.find(client), terms, zone, reader(client, zone, now)), project, from, to).statement();
    }

    public BillingOverview overview(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour, Terms terms) {
        check(terms);
        ActivityTimeService.checkRange(from, to);
        Days days = new Days(from, to, dayStartHour);
        Function<Days, List<ClientRow>> rowsOf = reader(null, zone, now);
        Map<String, ClientSettings> settings = profiles.list().stream().collect(Collectors.toMap(ClientSettings::client, Function.identity()));
        List<BilledPeriod> periods = billed.findAllSorted().stream().filter(period -> period.touches(from, to)).toList();
        List<Invoice> sent = sent();
        List<ClientBill> clients = Stream.concat(rowsOf.apply(days).stream().map(ClientRow::client), periods.stream().map(BilledPeriod::client))
            .distinct().sorted().map(client -> clientBill(work(client, days, periodsOf(client, periods, from, to), sent,
                settings.getOrDefault(client, ClientProfileService.unknown(client)), terms, zone, rowsOf), from, to))
            .filter(client -> client.whole().hasTime()).toList();
        long unassigned = reports.report(from, to, zone, now, dayStartHour, 0).unmatchedSeconds();
        return new BillingOverview(from, to, unassigned,
            clients.stream().flatMap(client -> client.projects().stream()).map(bill -> row(bill, sent)).toList(),
            clients.stream().map(client -> client(client, sent)).toList(),
            totals(clients.stream().flatMap(client -> client.invoiced().stream()).toList()));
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
        Work now = new Work(client, open, List.of(), periods, profile, terms);
        List<Item> fixed = periods.stream().flatMap(period -> linesOf(period, currencyOf(period, sent, now.currency()),
            rowsOf.apply(new Days(period.fromDate(), period.toDate(), period.dayStartHour(zone)))).stream())
            .filter(item -> !isOutside(LocalDate.parse(item.line().date()), days)).toList();
        return new Work(client, open, fixed, periods, profile, terms);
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
        return sent.stream().filter(invoice -> invoice.billedId().equals(period.id())).findFirst().map(Invoice::currency).orElse(current);
    }

    /** Without a period of one project, a client with one project has the same statement for the client and the project. */
    private ClientBill clientBill(Work work, LocalDate from, LocalDate to) {
        boolean perProject = work.periods().stream().anyMatch(period -> period.project() != null);
        Bill whole = bill(work, null, from, to);
        List<String> projects = whole.items().stream().map(Item::project).distinct().sorted().toList();
        if (projects.size() == 1 && !perProject) return new ClientBill(whole, List.of(whole), false);
        return new ClientBill(whole, projects.stream().map(project -> bill(work, project, from, to)).filter(Bill::hasTime).toList(), perProject);
    }

    /** The statement of a billed period holds the time of that period only. Each other statement has its billed lines unchanged and prices only the open ones. */
    private Bill bill(Work work, String project, LocalDate from, LocalDate to) {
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
        BigDecimal net = StatementMath.sum(lines.stream().filter(line -> line.currency() == null).toList(), Statement.Line::amount);
        BigDecimal tax = StatementMath.tax(net, terms.taxPercent());
        Statement statement = new Statement(work.client(), project, from, to,
            period.map(fixed -> Objects.requireNonNullElse(fixed.rounding(), 0)).orElse(terms.rounding()), terms.taxPercent(), currency,
            isUniform && !lines.isEmpty() ? lines.getFirst().rate() : rates.of(null), isUniform, period.map(BilledPeriod::id).orElse(null), lines,
            lines.stream().mapToLong(Statement.Line::seconds).sum(), StatementMath.sum(lines, Statement.Line::hours), net, tax, net.add(tax),
            lines.stream().filter(line -> line.raw() && line.note() == null).count());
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
            statement.rate(), statement.currency(), statement.net(), statement.lines().size(), statement.missing(),
            billedPeriod(bill), parts, invoice(statement, sent), bill.mixedCurrency());
    }

    private static BillingOverview.Client client(ClientBill client, List<Invoice> sent) {
        Statement statement = client.whole().statement();
        return new BillingOverview.Client(statement.client(), statement.seconds(), statement.hours(), statement.net(), statement.currency(),
            statement.lines().size(), statement.missing(), billedPeriod(client.whole()), invoice(statement, sent), client.perProject(),
            client.whole().mixedCurrency());
    }

    private static BillingOverview.Period billedPeriod(Bill bill) {
        return bill.periods().stream().filter(period -> period.id().equals(bill.statement().billedId())).findFirst()
            .map(StatementService::summary).orElse(null);
    }

    private static BillingOverview.Period summary(BilledPeriod period) {
        return new BillingOverview.Period(period.id(), period.fromDate(), period.toDate(), period.project(), period.seconds());
    }

    private static BillingOverview.InvoiceSummary invoice(Statement statement, List<Invoice> sent) {
        return sent.stream().filter(known -> known.billedId().equals(statement.billedId())).findFirst()
            .map(known -> new BillingOverview.InvoiceSummary(known.id(), known.number(), known.paidOn(), known.canceled(), known.net(), known.tax(),
                known.currency())).orElse(null);
    }

    private static List<BillingOverview.Total> totals(List<Bill> bills) {
        Map<String, List<Item>> currencies = bills.stream().flatMap(bill -> bill.items().stream()).collect(
            Collectors.groupingBy(Item::currency, LinkedHashMap::new, Collectors.toList()));
        return currencies.entrySet().stream().map(entry -> {
            List<Item> items = entry.getValue();
            BigDecimal amount = StatementMath.sum(items, item -> item.line().amount());
            BigDecimal billedAmount = StatementMath.sum(items.stream().filter(item -> item.period() != null).toList(), item -> item.line().amount());
            return new BillingOverview.Total(entry.getKey(), StatementMath.sum(items, item -> item.line().hours()), amount, billedAmount,
                amount.subtract(billedAmount));
        }).toList();
    }

    private static void check(Terms terms) {
        check(terms.rate(), terms.rounding());
        if (!StatementMath.isNumber(terms.taxPercent(), MAX_TAX_PERCENT)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "tax is 0 to " + MAX_TAX_PERCENT + " percent");
        }
    }

    static void check(BigDecimal rate, int rounding) {
        if (rounding < 0 || rounding > MAX_ROUNDING || rate != null && !StatementMath.isNumber(rate, MAX_RATE)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "a rate is 0 to " + MAX_RATE + ", and rounding is 0 to " + MAX_ROUNDING + " minutes");
        }
    }
}
