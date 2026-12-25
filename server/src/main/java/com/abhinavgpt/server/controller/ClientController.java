package com.abhinavgpt.server.controller;

import com.abhinavgpt.server.dto.ActivitySpan;
import com.abhinavgpt.server.dto.AppUsageEntry;
import com.abhinavgpt.server.dto.BlockPreview;
import com.abhinavgpt.server.dto.BreakRequest;
import com.abhinavgpt.server.dto.ClientActivity;
import com.abhinavgpt.server.dto.ClientBlockRequest;
import com.abhinavgpt.server.dto.ClientDay;
import com.abhinavgpt.server.dto.ClientPlace;
import com.abhinavgpt.server.dto.ClientRenameRequest;
import com.abhinavgpt.server.dto.ClientReportResponse;
import com.abhinavgpt.server.dto.ClientRulePreview;
import com.abhinavgpt.server.dto.ClientRulePreviewRequest;
import com.abhinavgpt.server.dto.ClientRuleRequest;
import com.abhinavgpt.server.dto.NameSuggestion;
import com.abhinavgpt.server.dto.NoInputTime;
import com.abhinavgpt.server.dto.PlaceMark;
import com.abhinavgpt.server.dto.RuleOffer;
import com.abhinavgpt.server.dto.RuleTest;
import com.abhinavgpt.server.dto.RuleUse;
import com.abhinavgpt.server.dto.ShortPauses;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.service.BreakService;
import com.abhinavgpt.server.service.ClientBlockService;
import com.abhinavgpt.server.service.ClientPlaces;
import com.abhinavgpt.server.service.ClientReportService;
import com.abhinavgpt.server.service.ClientRuleOffers;
import com.abhinavgpt.server.service.ClientRuleService;
import com.abhinavgpt.server.service.ClientRuleUse;
import com.abhinavgpt.server.service.NoInputService;
import com.abhinavgpt.server.service.ShortPauseService;
import org.springframework.http.HttpStatus;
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

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.List;
import java.util.Optional;

@RestController
@RequestMapping("/api/clients")
public class ClientController {

    private final ClientRuleService rules;
    private final ClientReportService reports;
    private final BreakService breaks;
    private final ClientBlockService blocks;
    private final ClientPlaces places;
    private final NoInputService noInput;
    private final ClientRuleUse use;
    private final ClientRuleOffers offers;
    private final ShortPauseService pauses;

    public ClientController(ClientRuleService rules, ClientReportService reports, BreakService breaks,
                            ClientBlockService blocks, ClientPlaces places, NoInputService noInput,
                            ClientRuleUse use, ClientRuleOffers offers, ShortPauseService pauses) {
        this.pauses = pauses;
        this.use = use;
        this.offers = offers;
        this.noInput = noInput;
        this.places = places;
        this.rules = rules;
        this.reports = reports;
        this.breaks = breaks;
        this.blocks = blocks;
    }

    @GetMapping("/rules")
    public List<ClientRule> listRules() {
        return rules.list();
    }

    @PostMapping("/rules")
    public List<ClientRule> saveRules(@RequestBody List<ClientRuleRequest> requests, @RequestParam(defaultValue = "0") int dayStartHour) {
        return rules.save(requests, Math.clamp(dayStartHour, 0, 23));
    }

    @PutMapping("/rules/{id}")
    public ClientRule replaceRule(@PathVariable Long id, @RequestBody ClientRuleRequest request, @RequestParam(defaultValue = "0") int dayStartHour) {
        return rules.replace(id, request, Math.clamp(dayStartHour, 0, 23));
    }

    @DeleteMapping("/rules/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void deleteRule(@PathVariable Long id) {
        rules.delete(id);
    }

    @PostMapping("/rules/preview")
    public List<ClientRulePreview> previewRules(@RequestBody ClientRulePreviewRequest request) {
        return reports.preview(request, ZoneId.systemDefault(), Instant.now());
    }

    @GetMapping("/rules/use")
    public List<RuleUse> ruleUse(@RequestParam LocalDate today, @RequestParam(defaultValue = "0") int dayStartHour) {
        return use.list(today, ZoneId.systemDefault(), Instant.now(), Math.clamp(dayStartHour, 0, 23));
    }

    @GetMapping("/rules/test")
    public RuleTest testRules(@RequestParam String text, @RequestParam(required = false) String app) {
        return use.test(text, app);
    }

    @PostMapping("/rules/offer")
    public Optional<RuleOffer> offerRule(@RequestBody RuleOffer.Request request) {
        return offers.after(request, ZoneId.systemDefault(), Instant.now());
    }

    @PutMapping("/rules/offer/refused")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void refuseRule(@RequestBody RuleOffer.Refusal refusal) {
        offers.refuse(refusal);
    }

    @GetMapping("/names/suggestions")
    public List<NameSuggestion> suggestNames(
            @RequestParam LocalDate from,
            @RequestParam LocalDate to,
            @RequestParam(defaultValue = "0") int dayStartHour) {
        return places.suggestNames(from, to, ZoneId.systemDefault(), Instant.now(), Math.clamp(dayStartHour, 0, 23));
    }

    @GetMapping("/places")
    public List<ClientPlace> places(
            @RequestParam LocalDate from,
            @RequestParam LocalDate to,
            @RequestParam(defaultValue = "0") int dayStartHour) {
        return places.list(from, to, ZoneId.systemDefault(), Instant.now(), Math.clamp(dayStartHour, 0, 23));
    }

    @PutMapping("/places")
    public PlaceMark markPlace(@RequestBody PlaceMark mark) {
        return places.mark(mark);
    }

    @GetMapping("/apps")
    public List<AppUsageEntry> apps(
            @RequestParam LocalDate from,
            @RequestParam LocalDate to,
            @RequestParam(defaultValue = "0") int dayStartHour) {
        return reports.apps(from, to, ZoneId.systemDefault(), Instant.now(), Math.clamp(dayStartHour, 0, 23));
    }

    @GetMapping("/activities")
    public List<ClientActivity> activities(
            @RequestParam String client,
            @RequestParam(required = false) String project,
            @RequestParam LocalDate from,
            @RequestParam LocalDate to,
            @RequestParam(defaultValue = "0") int dayStartHour,
            @RequestParam(defaultValue = "200") int limit) {
        return reports.activitiesOf(client, project, from, to, ZoneId.systemDefault(), Instant.now(),
            Math.clamp(dayStartHour, 0, 23), Math.clamp(limit, 1, 500));
    }

    @GetMapping("/search")
    public List<ClientActivity> search(
            @RequestParam String text,
            @RequestParam LocalDate from,
            @RequestParam LocalDate to,
            @RequestParam(defaultValue = "0") int dayStartHour,
            @RequestParam(defaultValue = "20") int limit) {
        if (text.isBlank()) return List.of();
        return reports.search(text, from, to, ZoneId.systemDefault(), Instant.now(), Math.clamp(dayStartHour, 0, 23), Math.clamp(limit, 1, 100));
    }

    @GetMapping("/days")
    public List<ClientDay> days(
            @RequestParam LocalDate from,
            @RequestParam LocalDate to,
            @RequestParam(defaultValue = "0") int dayStartHour) {
        return reports.days(from, to, ZoneId.systemDefault(), Instant.now(), Math.clamp(dayStartHour, 0, 23));
    }

    @PutMapping("/blocks")
    public List<ClientBlockRequest> assignBlocks(@RequestBody List<ClientBlockRequest> requests) {
        return blocks.assign(requests);
    }

    @PostMapping("/blocks/preview")
    public BlockPreview previewBlock(@RequestBody ClientBlockRequest request) {
        return reports.previewBlock(request);
    }

    @GetMapping("/no-input")
    public List<NoInputTime> noInput(
            @RequestParam LocalDate from,
            @RequestParam LocalDate to,
            @RequestParam(defaultValue = "0") int dayStartHour) {
        return noInput.list(from, to, ZoneId.systemDefault(), Instant.now(), dayStartHour);
    }

    @PutMapping("/no-input/{id}")
    public NoInputTime.Answer answerNoInput(@PathVariable long id, @RequestBody NoInputTime.Answer answer) {
        return noInput.answer(id, answer.answer(), Instant.now());
    }

    @GetMapping("/pauses")
    public List<ShortPauses> pauses(
            @RequestParam LocalDate from,
            @RequestParam LocalDate to,
            @RequestParam(defaultValue = "0") int dayStartHour) {
        return pauses.list(from, to, ZoneId.systemDefault(), Instant.now(), Math.clamp(dayStartHour, 0, 23));
    }

    @PutMapping("/pauses")
    public List<ShortPauses.Answer> answerPauses(@RequestBody List<ShortPauses.Answer> answers) {
        return pauses.answer(answers);
    }

    @PutMapping("/name")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void rename(@RequestBody ClientRenameRequest request) {
        blocks.rename(request.from(), request.to());
    }

    @PutMapping("/breaks/{id}")
    public List<ClientBlockRequest> describeBreak(@PathVariable long id, @RequestBody BreakRequest request) {
        return breaks.describe(id, request);
    }

    @GetMapping("/log")
    public List<ActivitySpan> log(@RequestParam LocalDate date, @RequestParam(defaultValue = "0") int dayStartHour) {
        return reports.log(date, ZoneId.systemDefault(), Instant.now(), Math.clamp(dayStartHour, 0, 23));
    }

    @GetMapping("/report")
    public ClientReportResponse report(
            @RequestParam LocalDate from,
            @RequestParam LocalDate to,
            @RequestParam(defaultValue = "0") int dayStartHour,
            @RequestParam(defaultValue = "20") int unmatchedLimit) {
        return reports.report(from, to, ZoneId.systemDefault(), Instant.now(),
            Math.clamp(dayStartHour, 0, 23), Math.clamp(unmatchedLimit, 0, 200));
    }
}
