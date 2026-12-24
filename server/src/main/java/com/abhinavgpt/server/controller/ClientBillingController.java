package com.abhinavgpt.server.controller;

import com.abhinavgpt.server.dto.BillRequest;
import com.abhinavgpt.server.dto.BillingOverview;
import com.abhinavgpt.server.dto.ClientActivity;
import com.abhinavgpt.server.dto.ClientBlockRequest;
import com.abhinavgpt.server.dto.ClientProject;
import com.abhinavgpt.server.dto.ClientSettings;
import com.abhinavgpt.server.dto.ClientWork;
import com.abhinavgpt.server.dto.ClientWorkRequest;
import com.abhinavgpt.server.dto.CurrentWork;
import com.abhinavgpt.server.dto.DeliveredWork;
import com.abhinavgpt.server.dto.EntryRequest;
import com.abhinavgpt.server.dto.EntryUndo;
import com.abhinavgpt.server.dto.ExclusionPreview;
import com.abhinavgpt.server.dto.ExclusionRequest;
import com.abhinavgpt.server.dto.ExclusionResponse;
import com.abhinavgpt.server.dto.OpenMonth;
import com.abhinavgpt.server.dto.Statement;
import com.abhinavgpt.server.dto.StatementQuery;
import com.abhinavgpt.server.dto.StatementRequest;
import com.abhinavgpt.server.dto.TimesheetNote;
import com.abhinavgpt.server.dto.TimesheetRow;
import com.abhinavgpt.server.entity.BilledPeriod;
import com.abhinavgpt.server.repository.ClientNameRepository;
import com.abhinavgpt.server.service.BillingService;
import com.abhinavgpt.server.service.ClientProfileService;
import com.abhinavgpt.server.service.ClientReportService;
import com.abhinavgpt.server.service.ClientWorkService;
import com.abhinavgpt.server.service.EntryService;
import com.abhinavgpt.server.service.ExclusionService;
import com.abhinavgpt.server.service.StatementService;
import com.abhinavgpt.server.service.TimesheetService;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.ModelAttribute;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.List;
import java.util.Optional;

@RestController
@RequestMapping("/api/clients")
public class ClientBillingController {

    private final BillingService billing;
    private final TimesheetService timesheets;
    private final EntryService entries;
    private final ClientReportService reports;
    private final ClientProfileService profiles;
    private final StatementService statements;
    private final ExclusionService exclusions;
    private final ClientNameRepository names;
    private final ClientWorkService work;

    public ClientBillingController(BillingService billing, TimesheetService timesheets, EntryService entries,
                                   ClientReportService reports, ClientProfileService profiles, ClientNameRepository names,
                                   StatementService statements, ExclusionService exclusions, ClientWorkService work) {
        this.work = work;
        this.statements = statements;
        this.exclusions = exclusions;
        this.names = names;
        this.billing = billing;
        this.timesheets = timesheets;
        this.entries = entries;
        this.reports = reports;
        this.profiles = profiles;
    }

    @GetMapping("/billed")
    public List<BilledPeriod> billed() {
        return billing.list();
    }

    @PostMapping("/billed")
    public BilledPeriod bill(@RequestBody BillRequest request) {
        return billing.bill(request, ZoneId.systemDefault(), Instant.now());
    }

    @DeleteMapping("/billed/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void reopen(@PathVariable long id) {
        billing.reopen(id, Instant.now());
    }

    @PostMapping("/billed/{id}/restore")
    public BilledPeriod restore(@PathVariable long id) {
        return billing.restore(id);
    }

    @GetMapping("/timesheet")
    public List<TimesheetRow> timesheet(
            @RequestParam String client,
            @RequestParam(required = false) String project,
            @RequestParam LocalDate from,
            @RequestParam LocalDate to,
            @RequestParam(defaultValue = "0") int dayStartHour) {
        return timesheets.rows(client, project, from, to, ZoneId.systemDefault(), Instant.now(), Math.clamp(dayStartHour, 0, 23));
    }

    @GetMapping("/timesheet/day")
    public List<DeliveredWork> day(@RequestParam LocalDate date, @RequestParam(defaultValue = "0") int dayStartHour) {
        return statements.day(date, ZoneId.systemDefault(), Instant.now(), Math.clamp(dayStartHour, 0, 23));
    }

    @GetMapping("/statement")
    public Statement statement(@ModelAttribute StatementQuery query) {
        return statements.statement(query.toRequest(), ZoneId.systemDefault(), Instant.now());
    }

    @PostMapping("/statement")
    public Statement statementWithItems(@RequestBody StatementRequest request) {
        return statements.statement(request, ZoneId.systemDefault(), Instant.now());
    }

    @GetMapping("/billing")
    public BillingOverview billing(
            @RequestParam LocalDate from,
            @RequestParam LocalDate to,
            @RequestParam(defaultValue = "0") int dayStartHour,
            @RequestParam(defaultValue = "0") int rounding,
            @RequestParam(defaultValue = "0") BigDecimal taxPercent,
            @RequestParam(defaultValue = "") String currency) {
        return statements.overview(from, to, ZoneId.systemDefault(), Instant.now(), Math.clamp(dayStartHour, 0, 23),
            new StatementService.Terms(rounding, taxPercent, currency));
    }

    @GetMapping("/billing/months")
    public List<OpenMonth> openMonths(
            @RequestParam(defaultValue = "3") int count,
            @RequestParam(required = false) LocalDate today,
            @RequestParam(defaultValue = "0") int dayStartHour,
            @RequestParam(defaultValue = "0") int rounding,
            @RequestParam(defaultValue = "0") BigDecimal taxPercent,
            @RequestParam(defaultValue = "") String currency) {
        return statements.openMonths(count, today == null ? LocalDate.now() : today, ZoneId.systemDefault(), Instant.now(),
            Math.clamp(dayStartHour, 0, 23), new StatementService.Terms(rounding, taxPercent, currency));
    }

    @PutMapping("/timesheet/note")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void writeNote(@RequestBody TimesheetNote note) {
        timesheets.write(note);
    }

    @PostMapping("/entries")
    public EntryUndo addEntry(@RequestBody EntryRequest request) {
        return entries.add(request, Instant.now());
    }

    @PostMapping("/entries/undo")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void undoEntry(@RequestBody EntryUndo entry) {
        entries.undo(entry);
    }

    @PutMapping("/entries/{id}")
    public EntryUndo changeEntry(@PathVariable long id, @RequestBody EntryRequest request) {
        return entries.change(id, request, Instant.now());
    }

    @DeleteMapping("/entries/{id}")
    public EntryUndo deleteEntry(@PathVariable long id) {
        return entries.delete(id);
    }

    @PostMapping("/exclusions")
    public ExclusionResponse exclude(@RequestBody ExclusionRequest request) {
        return exclusions.add(request, Instant.now());
    }

    @GetMapping("/exclusions/preview")
    public ExclusionPreview previewExclusion(@RequestParam Instant from, @RequestParam Instant to) {
        return exclusions.preview(from, to, Instant.now());
    }

    @DeleteMapping("/exclusions/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void restoreExcluded(@PathVariable long id) {
        exclusions.restore(id);
    }

    @GetMapping("/current")
    public CurrentWork current() {
        ClientActivity activity = reports.current(Instant.now())
            .orElse(new ClientActivity(null, null, null, null, null, null, null, null, null, null, false, 0));
        return new CurrentWork(activity, work.running().orElse(null));
    }

    @GetMapping("/work")
    public Optional<ClientWork> work() {
        return work.running();
    }

    @PostMapping("/work")
    public ClientWork startWork(@RequestBody ClientWorkRequest request) {
        return work.start(request, ZoneId.systemDefault());
    }

    @DeleteMapping("/work")
    public ClientWork.Ended endWork() {
        return work.end();
    }

    @GetMapping("/work/last")
    public Optional<ClientWork.Ended> lastWork() {
        return work.last();
    }

    @PostMapping("/work/{id}/undo")
    public List<ClientBlockRequest> undoWork(@PathVariable long id) {
        return work.undo(id);
    }

    @PostMapping("/work/{id}/resume")
    public Optional<ClientWork> resumeWork(@PathVariable long id) {
        return work.resume(id);
    }

    @GetMapping("/projects")
    public List<ClientProject> projects() {
        return names.findProjects();
    }

    @GetMapping("/names")
    public List<String> names() {
        return names.findAll();
    }

    @GetMapping("/profiles")
    public List<ClientSettings> profiles() {
        return profiles.list();
    }

    @PutMapping("/profiles")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void saveProfile(@RequestBody ClientSettings profile) {
        profiles.save(profile);
    }
}
