package com.abhinavgpt.server;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;

import javax.sql.DataSource;
import java.time.LocalDate;
import java.time.LocalTime;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assumptions.assumeThat;

/** Two senders at once, and the same answer from the preview and the save. */
class ConcurrentChangesIntegrationTest extends ApiIntegrationTest {

    @Autowired private DataSource source;

    @BeforeEach
    void setUp() throws Exception {
        clear();
        database.sql("DELETE FROM client_places").update();
    }

    @Test
    void anEventThatMeetsAnotherOneAtTheSameMomentIsStored() throws Exception {
        String event = "{\"appName\":\"editor\",\"bundleId\":\"editor\",\"windowTitle\":\"Plan\",\"timestamp\":\"%s\"}".formatted(at("2026-03-07", 10, 5));
        try (var other = source.getConnection()) {
            other.setAutoCommit(false);
            other.createStatement().executeUpdate("INSERT INTO app_sessions (app_name, bundle_id, started_at) VALUES ('mail', 'mail', '" + at("2026-03-07", 10, 0) + "')");
            CompletableFuture<Void> sent = CompletableFuture.runAsync(() -> {
                try {
                    call(200, "POST", "/api/events", event);
                } catch (Exception problem) {
                    throw new IllegalStateException(problem);
                }
            });
            while (database.sql("SELECT count(*) FROM pg_stat_activity WHERE wait_event_type = 'Lock'").query(Integer.class).single() == 0) {
                assertThat(sent).isNotDone();
                Thread.sleep(10);
            }
            other.commit();
            sent.get(10, TimeUnit.SECONDS);
        }
        assertThat(database.sql("SELECT app_name || coalesce(' ' || round(extract(epoch FROM ended_at - started_at)), ' open') FROM app_sessions ORDER BY started_at")
            .query(String.class).list()).isEqualTo(List.of("mail 300", "editor open"));
    }

    @Test
    void savingARuleForAProjectUsesTheSameDaysAsItsPreview() throws Exception {
        int hour = LocalTime.now().getHour();
        assumeThat(hour).isPositive();
        work(59, 0, "Globex");
        work(5, 12, "Acme");
        String rule = "{\"client\":\"Acme\",\"keyword\":\"agency\",\"scope\":\"project\"}";
        String preview = call(200, "POST", "/api/clients/rules/preview",
            "{\"from\":\"%s\",\"to\":\"%s\",\"dayStartHour\":%d,\"rules\":[%s]}".formatted(LocalDate.now().minusDays(9), LocalDate.now(), hour, rule));
        assertThat(preview).doesNotContain("shared");
        call(200, "POST", "/api/clients/rules?dayStartHour=" + hour, "[" + rule + "]");
        database.sql("DELETE FROM client_rules").update();
        call(409, "POST", "/api/clients/rules", "[" + rule + "]");
    }

    private void work(int ago, int hour, String client) throws Exception {
        String day = LocalDate.now().minusDays(ago).toString();
        call(200, "POST", "/api/events", "{\"appName\":\"foot\",\"bundleId\":\"foot\",\"windowTitle\":\"zsh\",\"enrichedContext\":\"agency: ~/lab/agency\",\"timestamp\":\"%s\"}"
            .formatted(at(day, hour, 0)));
        call(200, "POST", "/api/events/close", "{\"timestamp\":\"%s\"}".formatted(at(day, hour, 30)));
        call(200, "PUT", "/api/clients/blocks", "[{\"from\":\"%s\",\"to\":\"%s\",\"client\":\"%s\"}]".formatted(at(day, hour, 0), at(day, hour, 30), client));
    }
}
