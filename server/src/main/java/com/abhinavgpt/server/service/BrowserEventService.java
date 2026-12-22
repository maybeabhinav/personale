package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.BrowserEventRequest;
import com.abhinavgpt.server.entity.BrowserEvent;
import com.abhinavgpt.server.repository.BrowserEventRepository;
import com.abhinavgpt.server.repository.TrackingRuleRepository;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;

@Service
public class BrowserEventService {

    private static final Logger log = LoggerFactory.getLogger(BrowserEventService.class);
    private final BrowserEventRepository repository;
    private final TrackingRuleRepository trackingRules;

    public BrowserEventService(BrowserEventRepository repository, TrackingRuleRepository trackingRules) {
        this.repository = repository;
        this.trackingRules = trackingRules;
    }

    @Transactional
    public BrowserEvent saveBrowserEvent(BrowserEventRequest request) {
        if (request.domain() == null || request.domain().isBlank()) {
            throw new IllegalArgumentException("domain is required");
        }
        if (request.timestamp() == null || request.timestamp().isBlank()) {
            throw new IllegalArgumentException("timestamp is required");
        }

        Instant timestamp = Instant.parse(request.timestamp());

        boolean hideTitle = trackingRules.hidesTitles("browser", request.domain());
        BrowserEvent event = new BrowserEvent(
            request.domain(),
            hideTitle ? null : request.title(),
            hideTitle ? null : request.url(),
            request.browser(),
            timestamp
        );

        BrowserEvent saved = repository.save(event);
        log.info("[{}] Browser event: {}", request.timestamp(), request.domain());
        return saved;
    }
}
