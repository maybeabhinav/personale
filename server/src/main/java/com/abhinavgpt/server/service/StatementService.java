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

    private record Part(String client, String project) {}

    private record BilledRow(BillingOverview.Row row, BigDecimal billedAmount) {}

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
        Map<Part, List<TimesheetRow>> parts = new TreeMap<>(Comparator.comparing(Part::client).thenComparing(Part::project));
        timesheets.rows(from, to, zone, now, dayStartHour).forEach(row -> parts.computeIfAbsent(
            new Part(row.client(), Objects.requireNonNullElse(row.row().project(), "")), key -> new ArrayList<>()).add(row.row()));
        Map<String, ClientSettings> settings = profiles.list().stream().collect(Collectors.toMap(ClientSettings::client, Function.identity()));
        List<BilledPeriod> periods = billed.findAllSorted();
        List<Invoice> sent = invoices.findAll().stream().filter(invoice -> !invoice.canceled()).toList();
        List<BilledRow> rows = parts.entrySet().stream().map(entry -> {
            Part part = entry.getKey();
            List<BilledPeriod> own = periods.stream().filter(period -> period.holds(part.client(), part.project()) && period.touches(from, to)).toList();
            Statement statement = statement(part.client(), part.project(), from, to, entry.getValue(),
                covering(own, part.client(), part.project(), from, to),
                settings.getOrDefault(part.client(), ClientProfileService.unknown(part.client())), terms);
            return row(statement, own, sent);
        }).toList();
        long unassigned = reports.report(from, to, zone, now, dayStartHour, 0).unmatchedSeconds();
        return new BillingOverview(from, to, unassigned, rows.stream().map(BilledRow::row).toList(), totals(rows));
    }

    public List<DeliveredWork> day(LocalDate date, ZoneId zone, Instant now, int dayStartHour) {
        List<BilledPeriod> periods = billed.findAllSorted();
        return timesheets.rows(date, date, zone, now, dayStartHour).stream().map(entry -> {
            TimesheetRow row = entry.row();
            boolean isBilled = periods.stream().anyMatch(period -> period.holds(entry.client(), row.project()) && period.touches(date, date));
            return new DeliveredWork(entry.client(), row.project(), row.seconds(), row.note(), row.descriptions(), row.raw(), isBilled);
        }).sorted(Comparator.comparingLong(DeliveredWork::seconds).reversed()).toList();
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

    private static BilledRow row(Statement statement, List<BilledPeriod> periods, List<Invoice> sent) {
        Optional<Invoice> invoice = sent.stream().filter(known -> known.billedId().equals(statement.billedId())).findFirst();
        List<BillingOverview.Period> own = periods.stream().map(period ->
            new BillingOverview.Period(period.id(), period.fromDate(), period.toDate(), period.project(), period.seconds())).toList();
        List<Statement.Line> billedLines = statement.lines().stream().filter(line -> periods.stream()
            .anyMatch(period -> period.touches(LocalDate.parse(line.date()), LocalDate.parse(line.date())))).toList();
        return new BilledRow(new BillingOverview.Row(statement.client(), statement.project().isEmpty() ? null : statement.project(), statement.seconds(),
            statement.hours(), statement.rate(), statement.currency(), statement.net(), statement.lines().size(), statement.missing(),
            own.stream().filter(period -> statement.billedId() != null && period.id() == statement.billedId()).findFirst().orElse(null),
            statement.billedId() != null ? List.of() : own,
            invoice.map(known -> new BillingOverview.InvoiceSummary(known.id(), known.number(), known.paidOn(), known.canceled(), known.net(), known.tax(),
                known.currency())).orElse(null)), StatementMath.sum(billedLines, Statement.Line::amount));
    }

    private static List<BillingOverview.Total> totals(List<BilledRow> rows) {
        Map<String, List<BilledRow>> currencies = new LinkedHashMap<>();
        rows.forEach(row -> currencies.computeIfAbsent(row.row().currency(), key -> new ArrayList<>()).add(row));
        return currencies.entrySet().stream().map(entry -> {
            BigDecimal amount = StatementMath.sum(entry.getValue(), row -> row.row().amount());
            BigDecimal billedAmount = StatementMath.sum(entry.getValue(), BilledRow::billedAmount);
            return new BillingOverview.Total(entry.getKey(), StatementMath.sum(entry.getValue(), row -> row.row().hours()), amount, billedAmount,
                amount.subtract(billedAmount));
        }).toList();
    }

    private static void check(Terms terms) {
        if (terms.rounding() < 0 || terms.rounding() > MAX_ROUNDING || terms.taxPercent().signum() < 0 || terms.rate() != null && terms.rate().signum() < 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "rate and tax cannot be negative, and rounding is 0 to " + MAX_ROUNDING + " minutes");
        }
    }
}
