package com.abhinavgpt.server.controller;

import com.abhinavgpt.server.dto.AppSwitchEvent;
import com.abhinavgpt.server.dto.CloseSessionRequest;
import com.abhinavgpt.server.dto.TitleChangeEvent;
import com.abhinavgpt.server.dto.TrackingState;
import com.abhinavgpt.server.service.EventService;
import com.abhinavgpt.server.service.NoInputService;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.time.Instant;
import java.time.format.DateTimeParseException;

@RestController
@RequestMapping("/api")
public class EventController {

    private static final Logger log = LoggerFactory.getLogger(EventController.class);
    private final EventService eventService;
    private final NoInputService noInput;

    public EventController(EventService eventService, NoInputService noInput) {
        this.noInput = noInput;
        this.eventService = eventService;
    }

    @PostMapping("/events")
    public ResponseEntity<Void> receiveEvent(@RequestBody AppSwitchEvent event) {
        log.info("[{}] Switched to: {} ({})",
            event.timestamp(),
            event.appName(),
            event.bundleId());
        try {
            eventService.saveEvent(event);
        } catch (DuplicateKeyException anotherStartedNow) {
            eventService.saveEvent(event);
        }
        eventService.heard();
        return ResponseEntity.ok().build();
    }

    @PostMapping("/events/close")
    public ResponseEntity<Void> closeSession(@RequestBody CloseSessionRequest request) {
        log.info("[{}] Session close requested (sleep/idle) bundleId={} sessionStartedAt={}",
            request.timestamp(), request.bundleId(), request.sessionStartedAt());
        Instant closedAt = Instant.parse(request.timestamp());
        Instant sessionStartedAt = request.sessionStartedAt() != null
            ? Instant.parse(request.sessionStartedAt()) : null;
        Instant aliveAt = request.aliveAt() != null ? Instant.parse(request.aliveAt()) : null;
        eventService.closeActiveSession(closedAt, request.bundleId(), sessionStartedAt, aliveAt);
        eventService.heard();
        return ResponseEntity.ok().build();
    }

    @PostMapping("/events/title")
    public ResponseEntity<Void> titleChange(@RequestBody TitleChangeEvent event) {
        eventService.saveTitleChange(event);
        eventService.heard();
        return ResponseEntity.ok().build();
    }

    /** The cause `input` says that nothing but the missing input ended the work: no lock, no sleep, no pause of the tracker. */
    @PostMapping("/events/idle")
    public ResponseEntity<Void> idleBlock(@RequestBody IdleBlockRequest request) {
        Instant startedAt = Instant.parse(request.startedAt());
        Instant endedAt = Instant.parse(request.endedAt());
        eventService.recordIdleBlock(startedAt, endedAt, "input".equals(request.cause()));
        eventService.heard();
        return ResponseEntity.ok().build();
    }

    /** The parts of the recorded time in which nobody touched the computer. */
    @PostMapping("/events/no-input")
    public ResponseEntity<Void> noInput(@RequestBody IdleBlockRequest request) {
        noInput.save(Instant.parse(request.startedAt()), Instant.parse(request.endedAt()));
        eventService.heard();
        return ResponseEntity.ok().build();
    }

    @GetMapping("/tracking/state")
    public TrackingState trackingState() {
        return eventService.state(Instant.now());
    }

    private record IdleBlockRequest(String startedAt, String endedAt, String cause) {}

    @ExceptionHandler(DateTimeParseException.class)
    public ResponseEntity<String> handleBadTimestamp(DateTimeParseException ex) {
        return ResponseEntity.badRequest().body("Invalid timestamp: " + ex.getParsedString());
    }
}
