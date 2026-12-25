package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.BrowserEventRequest;
import com.abhinavgpt.server.dto.BrowserStatus;
import com.abhinavgpt.server.entity.BrowserEvent;
import com.abhinavgpt.server.repository.BrowserEventRepository;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.util.List;

@Service
public class BrowserEventService {

    private static final Logger log = LoggerFactory.getLogger(BrowserEventService.class);
    private final BrowserEventRepository repository;
    private final TitlePolicy titlePolicy;

    public BrowserEventService(BrowserEventRepository repository, TitlePolicy titlePolicy) {
        this.repository = repository;
        this.titlePolicy = titlePolicy;
    }

    @Transactional
    public BrowserEvent saveBrowserEvent(BrowserEventRequest request) {
        if (request.domain() == null) {
            throw new IllegalArgumentException("domain is required");
        }
        if (request.timestamp() == null || request.timestamp().isBlank()) {
            throw new IllegalArgumentException("timestamp is required");
        }

        Instant timestamp = Instant.parse(request.timestamp());
        if (titlePolicy.ignoresBrowser(request.browser())) return null;

        boolean hideTitle = titlePolicy.hidesWebsite(request.domain());
        BrowserEvent event = new BrowserEvent(
            request.domain().strip(),
            hideTitle ? null : request.title(),
            hideTitle ? null : request.url(),
            request.browser(),
            timestamp
        );
        event.setVersion(request.version());
        event.setProfile(request.profile());
        event.setEnded(Boolean.TRUE.equals(request.ended()));

        BrowserEvent saved = repository.save(event);
        log.info("[{}] Browser event: {}", request.timestamp(), request.domain());
        return saved;
    }

    public List<BrowserStatus> lastPerBrowser() {
        return repository.findLastPerBrowser();
    }
}
