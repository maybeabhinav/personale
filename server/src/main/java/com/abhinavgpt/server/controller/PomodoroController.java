package com.abhinavgpt.server.controller;

import com.abhinavgpt.server.dto.ClientBlockRequest;
import com.abhinavgpt.server.dto.PomodoroSessionResponse;
import com.abhinavgpt.server.dto.PomodoroStartRequest;
import com.abhinavgpt.server.dto.SessionInsightResponse;
import com.abhinavgpt.server.service.ClientBlockService;
import com.abhinavgpt.server.service.ClientReportService;
import com.abhinavgpt.server.service.PomodoroService;
import com.abhinavgpt.server.service.SessionInsightService;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.List;

@RestController
@RequestMapping("/api/pomodoro")
public class PomodoroController {

    private final PomodoroService service;
    private final SessionInsightService insightService;
    private final ClientReportService reports;
    private final ClientBlockService blocks;

    public PomodoroController(PomodoroService service, SessionInsightService insightService, ClientReportService reports,
                              ClientBlockService blocks) {
        this.reports = reports;
        this.blocks = blocks;
        this.service = service;
        this.insightService = insightService;
    }

    @PostMapping("/start")
    public ResponseEntity<PomodoroSessionResponse> start(@RequestBody PomodoroStartRequest req) {
        return ResponseEntity.ok(service.start(req));
    }

    @PostMapping("/{id}/end")
    public ResponseEntity<PomodoroSessionResponse> end(
            @PathVariable Long id,
            @RequestParam(defaultValue = "false") boolean discard) {
        PomodoroSessionResponse ended = service.end(id, discard);
        if (!discard && ended.client() != null) {
            List<ClientBlockRequest> open = reports.openRanges(Instant.parse(ended.startedAt()), Instant.parse(ended.endedAt()), ended.client());
            if (!open.isEmpty()) blocks.assign(open);
            return ResponseEntity.ok(ended.withGiven(open));
        }
        return ResponseEntity.ok(ended);
    }

    @PostMapping("/{id}/extend")
    public PomodoroSessionResponse extend(@PathVariable Long id, @RequestParam(defaultValue = "5") int minutes) {
        return service.extend(id, minutes);
    }

    @GetMapping
    public ResponseEntity<List<PomodoroSessionResponse>> list(
            @RequestParam String date,
            @RequestParam(defaultValue = "0") int dayStartHour) {
        return ResponseEntity.ok(service.list(
            LocalDate.parse(date), ZoneId.systemDefault(), dayStartHour));
    }

    @PostMapping("/{id}/insight")
    public ResponseEntity<SessionInsightResponse> generateInsight(@PathVariable Long id) {
        return ResponseEntity.ok(insightService.generate(id));
    }

    @GetMapping("/{id}/insight")
    public ResponseEntity<SessionInsightResponse> getInsight(@PathVariable Long id) {
        return insightService.fetchExisting(id)
            .map(ResponseEntity::ok)
            .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "no insight yet"));
    }
}
