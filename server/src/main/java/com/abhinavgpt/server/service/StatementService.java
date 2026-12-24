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
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.TreeMap;
import java.util.function.Function;
import java.util.stream.Collectors;

/** What a client owes for a time. A billed period keeps the rates and the rounding it was billed with. */
@Service
public class StatementService {

    private static final int MAX_ROUNDING = 1440;

    /** The values the caller uses for time that is not billed. A rate counts for every line. */
    public record Terms(BigDecimal rate, int rounding, BigDecimal taxPercent, String currency) {}

    private record Rates(BigDecimal client, Map<String, BigDecimal> projects) {
        BigDecimal of(String project) {
            BigDecimal rate = project == null ? client : projects.getOrDefault(project, client);
            return rate == null ? BigDecimal.ZERO.setScale(2) : StatementMath.money(rate);
        }
    }

    /** A statement with the billed periods that touch its days. */
    private record Bill(Statement statement, List<BilledPeriod> periods) {
        BigDecimal billedAmount() {
            return StatementMath.sum(statement.lines().stream().filter(line -> isBilled(LocalDate.parse(line.date()))).toList(), Statement.Line::amount);
        }

        private boolean isBilled(LocalDate day) {
            return periods.stream().anyMatch(period -> period.touches(day, day));
        }
    }

    private record ClientBill(Bill whole, List<Bill> projects, boolean perProject) {
        List<Bill> invoiced() {
            return perProject ? projects : List.of(whole);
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
        Optional<BilledPeriod> period = covering(billed.findAllSorted(), client, project, from, to);
        return statement(client, project, from, to, timesheets.rows(client, project, from, to, zone, now, dayStartHour),
            period, profiles.find(client), terms);
    }

    public BillingOverview overview(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour, Terms terms) {
        check(terms);
        Map<String, List<TimesheetRow>> work = new TreeMap<>();
        timesheets.rows(from, to, zone, now, dayStartHour).forEach(row -> work.computeIfAbsent(row.client(), key -> new ArrayList<>()).add(row.row()));
        Map<String, ClientSettings> settings = profiles.list().stream().collect(Collectors.toMap(ClientSettings::client, Function.identity()));
        List<BilledPeriod> periods = billed.findAllSorted().stream().filter(period -> period.touches(from, to)).toList();
        List<Invoice> sent = invoices.findAll().stream().filter(invoice -> !invoice.canceled()).toList();
        List<ClientBill> clients = work.entrySet().stream().map(entry -> clientBill(entry.getKey(), from, to, entry.getValue(),
            periods.stream().filter(period -> period.client().equals(entry.getKey())).toList(),
            settings.getOrDefault(entry.getKey(), ClientProfileService.unknown(entry.getKey())), terms)).toList();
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

    /** Without a period of one project, a client with one project has the same statement for the client and the project. */
    private ClientBill clientBill(String client, LocalDate from, LocalDate to, List<TimesheetRow> rows, List<BilledPeriod> periods,
                                  ClientSettings profile, Terms terms) {
        boolean perProject = periods.stream().anyMatch(period -> period.project() != null);
        Bill whole = new Bill(statement(client, null, from, to, rows, covering(periods, client, null, from, to), profile, terms), periods);
        Map<String, List<TimesheetRow>> projects = rows.stream().collect(
            Collectors.groupingBy(row -> Objects.requireNonNullElse(row.project(), ""), TreeMap::new, Collectors.toList()));
        if (projects.size() == 1 && !perProject) return new ClientBill(whole, List.of(whole), false);
        List<Bill> bills = projects.entrySet().stream().map(entry -> new Bill(
            statement(client, entry.getKey(), from, to, entry.getValue(), covering(periods, client, entry.getKey(), from, to), profile, terms),
            periods.stream().filter(period -> period.holds(client, entry.getKey())).toList())).toList();
        return new ClientBill(whole, bills, perProject);
    }

    private Statement statement(String client, String project, LocalDate from, LocalDate to, List<TimesheetRow> rows,
                                Optional<BilledPeriod> period, ClientSettings profile, Terms terms) {
        int rounding = period.map(billed -> Objects.requireNonNullElse(billed.rounding(), 0)).orElse(terms.rounding());
        Rates rates = ratesOf(period, profile, terms);
        List<Statement.Line> lines = StatementMath.lines(rows, rounding, rates::of);
        boolean isUniform = lines.stream().map(Statement.Line::rate).distinct().count() < 2;
        BigDecimal net = StatementMath.sum(lines, Statement.Line::amount);
        BigDecimal tax = StatementMath.tax(net, terms.taxPercent());
        return new Statement(client, project, from, to, rounding, terms.taxPercent(), Objects.requireNonNullElse(profile.currency(), terms.currency()),
            isUniform && !lines.isEmpty() ? lines.getFirst().rate() : rates.of(null), isUniform, period.map(BilledPeriod::id).orElse(null), lines,
            lines.stream().mapToLong(Statement.Line::seconds).sum(), StatementMath.sum(lines, Statement.Line::hours), net, tax, net.add(tax),
            lines.stream().filter(line -> line.raw() && line.note() == null).count());
    }

    private Rates ratesOf(Optional<BilledPeriod> period, ClientSettings profile, Terms terms) {
        if (period.isPresent()) return new Rates(period.get().rate(), projectRates.findFrozen(period.get().id()));
        return terms.rate() != null ? new Rates(terms.rate(), Map.of()) : new Rates(profile.rate(), profile.projectRates());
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
            billedPeriod(bill), parts, invoice(statement, sent));
    }

    private static BillingOverview.Client client(ClientBill client, List<Invoice> sent) {
        Statement statement = client.whole().statement();
        return new BillingOverview.Client(statement.client(), statement.seconds(), statement.hours(), statement.net(), statement.currency(),
            statement.lines().size(), statement.missing(), billedPeriod(client.whole()), invoice(statement, sent), client.perProject());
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
        Map<String, List<Bill>> currencies = bills.stream().collect(
            Collectors.groupingBy(bill -> bill.statement().currency(), LinkedHashMap::new, Collectors.toList()));
        return currencies.entrySet().stream().map(entry -> {
            BigDecimal amount = StatementMath.sum(entry.getValue(), bill -> bill.statement().net());
            BigDecimal billedAmount = StatementMath.sum(entry.getValue(), Bill::billedAmount);
            return new BillingOverview.Total(entry.getKey(), StatementMath.sum(entry.getValue(), bill -> bill.statement().hours()), amount, billedAmount,
                amount.subtract(billedAmount));
        }).toList();
    }

    private static void check(Terms terms) {
        if (terms.rounding() < 0 || terms.rounding() > MAX_ROUNDING || terms.taxPercent().signum() < 0 || terms.rate() != null && terms.rate().signum() < 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "rate and tax cannot be negative, and rounding is 0 to " + MAX_ROUNDING + " minutes");
        }
    }
}
