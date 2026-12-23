package com.abhinavgpt.server.controller;

import com.abhinavgpt.server.dto.BillRequest;
import com.abhinavgpt.server.dto.ClientActivity;
import com.abhinavgpt.server.dto.EntryRequest;
import com.abhinavgpt.server.dto.EntryUndo;
import com.abhinavgpt.server.dto.TimesheetNote;
import com.abhinavgpt.server.dto.TimesheetRow;
import com.abhinavgpt.server.entity.BilledPeriod;
import com.abhinavgpt.server.entity.ClientProfile;
import com.abhinavgpt.server.repository.ClientNameRepository;
import com.abhinavgpt.server.repository.ClientProfileRepository;
import com.abhinavgpt.server.service.BillingService;
import com.abhinavgpt.server.service.ClientReportService;
import com.abhinavgpt.server.service.EntryService;
import com.abhinavgpt.server.service.TimesheetService;
import org.springframework.http.HttpStatus;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.List;

@RestController
@RequestMapping("/api/clients")
public class ClientBillingController {

    private final BillingService billing;
    private final TimesheetService timesheets;
    private final EntryService entries;
    private final ClientReportService reports;
    private final ClientProfileRepository profiles;
    private final ClientNameRepository names;

    public ClientBillingController(BillingService billing, TimesheetService timesheets, EntryService entries,
                                   ClientReportService reports, ClientProfileRepository profiles, ClientNameRepository names) {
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

    @GetMapping("/current")
    public ClientActivity current() {
        return reports.current(Instant.now())
            .orElse(new ClientActivity(null, null, null, null, null, null, null, null, null, null, false, 0));
    }

    @GetMapping("/names")
    public List<String> names() {
        return names.findAll();
    }

    @GetMapping("/profiles")
    public Iterable<ClientProfile> profiles() {
        return profiles.findAll();
    }

    @PutMapping("/profiles")
    @Transactional
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void saveProfile(@RequestBody ClientProfile profile) {
        boolean isWrong = profile.client() == null || profile.client().isBlank()
            || profile.rate() != null && profile.rate().signum() < 0
            || profile.monthlyHours() != null && profile.monthlyHours().signum() < 0;
        if (isWrong) throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "a profile needs a client, and no negative numbers");
        profiles.upsert(profile.client(), profile.rate(), profile.monthlyHours(), profile.archived(),
            profile.address() == null || profile.address().isBlank() ? null : profile.address().strip());
    }
}
