package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.BackupStatus;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import java.util.Comparator;
import java.util.List;
import java.util.concurrent.TimeUnit;
import java.util.stream.Stream;

/** Runs backup.sh, which also `personale backup` uses, and tells when it last worked. */
@Service
public class BackupService {

    private static final Logger log = LoggerFactory.getLogger(BackupService.class);
    private static final Duration EVERY = Duration.ofHours(24);
    private static final int MAX_MINUTES = 5;

    private final Path folder;
    private final boolean daily;
    private final String port;

    public BackupService(@Value("${personale.backup.folder:${user.home}/personale-backups}") String folder, @Value("${personale.backup.daily:false}") boolean daily,
                         @Value("${spring.datasource.url:}") String database) {
        this.port = database.replaceAll(".*:(\\d+)/.*", "$1");
        this.folder = Path.of(folder);
        this.daily = daily;
    }

    public BackupStatus status() {
        List<Path> files = files();
        return new BackupStatus(folder.toString(), daily, files.size(), files.isEmpty() ? null : modified(files.getLast()));
    }

    public synchronized BackupStatus run() {
        if (!isScriptDatabase()) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "backup.sh saves the database of docker-compose.yaml, but this server uses another one");
        }
        Instant before = Instant.now().minusSeconds(1);
        try {
            ProcessBuilder script = new ProcessBuilder("bash", "backup.sh").redirectErrorStream(true)
                .redirectOutput(ProcessBuilder.Redirect.DISCARD);
            script.environment().put("PERSONALE_BACKUP_DIR", folder.toString());
            Process process = script.start();
            if (!process.waitFor(MAX_MINUTES, TimeUnit.MINUTES)) process.destroyForcibly();
        } catch (IOException problem) {
            throw new ResponseStatusException(HttpStatus.INTERNAL_SERVER_ERROR, "the backup did not start: " + problem.getMessage());
        } catch (InterruptedException stopped) {
            Thread.currentThread().interrupt();
        }
        BackupStatus status = status();
        if (status.lastAt() == null || status.lastAt().isBefore(before)) {
            throw new ResponseStatusException(HttpStatus.INTERNAL_SERVER_ERROR, "the backup did not work, run: personale backup");
        }
        return status;
    }

    /** backup.sh reads the compose database. A server on another database must not report that as its own backup. */
    private boolean isScriptDatabase() {
        try {
            Process process = new ProcessBuilder("docker", "compose", "port", "postgres", "5432").start();
            String address = new String(process.getInputStream().readAllBytes()).strip();
            return process.waitFor(30, TimeUnit.SECONDS) && address.endsWith(":" + port);
        } catch (IOException problem) {
            return false;
        } catch (InterruptedException stopped) {
            Thread.currentThread().interrupt();
            return false;
        }
    }

    @Scheduled(fixedDelay = 60 * 60 * 1000L, initialDelay = 10 * 60 * 1000L)
    public void runDaily() {
        Instant last = status().lastAt();
        if (!daily || last != null && last.isAfter(Instant.now().minus(EVERY))) return;
        try {
            run();
        } catch (ResponseStatusException problem) {
            log.warn("Daily backup failed: {}", problem.getReason());
        }
    }

    private List<Path> files() {
        if (!Files.isDirectory(folder)) return List.of();
        try (Stream<Path> found = Files.list(folder)) {
            return found.filter(path -> path.getFileName().toString().matches("personale-.*\\.sql\\.gz"))
                .sorted(Comparator.comparing(BackupService::modified)).toList();
        } catch (IOException problem) {
            return List.of();
        }
    }

    private static Instant modified(Path path) {
        try {
            return Files.getLastModifiedTime(path).toInstant();
        } catch (IOException problem) {
            return Instant.EPOCH;
        }
    }
}
