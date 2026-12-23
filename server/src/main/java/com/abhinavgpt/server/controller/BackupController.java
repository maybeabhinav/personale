package com.abhinavgpt.server.controller;

import com.abhinavgpt.server.dto.BackupStatus;
import com.abhinavgpt.server.service.BackupService;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/backup")
public class BackupController {

    private final BackupService backups;

    public BackupController(BackupService backups) {
        this.backups = backups;
    }

    @GetMapping
    public BackupStatus status() {
        return backups.status();
    }

    @PostMapping
    public BackupStatus run() {
        return backups.run();
    }
}
