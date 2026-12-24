package com.abhinavgpt.server.controller;

import com.abhinavgpt.server.service.LiveUpdates;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.servlet.mvc.method.annotation.ResponseBodyEmitter;

@RestController
public class LiveController {

    private final LiveUpdates updates;

    public LiveController(LiveUpdates updates) {
        this.updates = updates;
    }

    @GetMapping("/api/live")
    public ResponseEntity<ResponseBodyEmitter> live() {
        return ResponseEntity.ok().contentType(MediaType.TEXT_EVENT_STREAM).body(updates.connect());
    }
}
