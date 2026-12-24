package com.abhinavgpt.server;

import com.abhinavgpt.server.service.ClientWorkService;
import com.abhinavgpt.server.service.PomodoroService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

/** A focus session and work for a client give open time when they end, with or without an app. */
class OpenTimeIntegrationTest extends ApiIntegrationTest {

    private static final String WORK = "/api/clients/work";

    @Autowired private PomodoroService focus;
    @Autowired private ClientWorkService work;

    private Instant start;

    @BeforeEach
    void recordFourWindows() throws Exception {
        clear();
        start = Instant.now().truncatedTo(ChronoUnit.SECONDS).minusSeconds(30 * 3600);
        call(200, "POST", "/api/clients/rules", "[{\"client\":\"Globex\",\"keyword\":\"globex\"}]");
        window("holiday plan", 0, 600);
        window("globex api", 600, 1200);
        window("notes", 1200, 1800);
        window("mail", 1800, 2400);
    }

    private void window(String title, int from, int to) {
        database.sql("INSERT INTO app_sessions (app_name, bundle_id, window_title, started_at, ended_at) VALUES ('editor', 'editor', ?, ?::timestamptz, ?::timestamptz)")
            .params(title, start.plusSeconds(from).toString(), start.plusSeconds(to).toString()).update();
    }

    private long focus(int seconds, String client) {
        return database.sql("INSERT INTO pomodoro_sessions (goal, started_at, target_seconds, status, client) VALUES ('x', ?::timestamptz, ?, 'running', ?) RETURNING id")
            .params(start.toString(), seconds, client).query(Long.class).single();
    }

    private int secondsOf(String client) throws Exception {
        ZoneId zone = ZoneId.systemDefault();
        String report = read("/api/clients/report?from=" + LocalDate.ofInstant(start, zone) + "&to=" + LocalDate.now(zone));
        return ApiIntegrationTest.<List<Integer>>value(report, "$.clients[?(@.client == '" + client + "')].seconds").stream().mapToInt(Integer::intValue).sum();
    }

    @Test
    void aSessionFromYesterdayEndsByItselfAndBlocksNothing() throws Exception {
        long id = focus(1500, "Acme");
        focus.endFinished();
        assertThat(secondsOf("Acme")).isEqualTo(600 + 300);
        assertThat(secondsOf("Globex")).isEqualTo(600);
        String ended = call(200, "POST", "/api/pomodoro/" + id + "/end", "");
        assertThat(ApiIntegrationTest.<String>value(ended, "$.status")).isEqualTo("completed");
        assertThat(ApiIntegrationTest.<String>value(ended, "$.endedAt")).isEqualTo(start.plusSeconds(1500).toString());
        assertThat(ApiIntegrationTest.<List<String>>value(ended, "$.given[*].from")).containsExactly(start.toString(), start.plusSeconds(1200).toString());
        String list = read("/api/pomodoro?date=" + LocalDate.ofInstant(start, ZoneId.systemDefault()));
        assertThat(ApiIntegrationTest.<Object>value(list, "$[0].given")).isEqualTo(value(ended, "$.given"));
        assertThat(read("/api/pomodoro/active")).isEqualTo("null");
        call(200, "POST", "/api/pomodoro/" + id + "/end?discard=true", "");
        assertThat(secondsOf("Acme")).isZero();

        long left = focus(1500, null);
        call(200, "POST", "/api/pomodoro/start", "{\"targetSeconds\":60}");
        database.sql("DELETE FROM pomodoro_sessions WHERE status = 'running'").update();
        long running = focus(200_000, null);
        assertThat(left).isNotEqualTo(running);
        assertThat(ApiIntegrationTest.<Integer>value(read("/api/pomodoro/active"), "$.id")).isEqualTo((int) running);
        call(400, "POST", "/api/pomodoro/start", "{\"targetSeconds\":43201}");
    }

    @Test
    void aSessionWithManyOpenPartsEnds() throws Exception {
        database.sql("DELETE FROM app_sessions").update();
        for (int at = 0; at < 300; at++) {
            window("note " + at, at * 20, at * 20 + 10);
            window("globex " + at, at * 20 + 10, at * 20 + 20);
        }
        String ended = call(200, "POST", "/api/pomodoro/" + focus(6000, "Acme") + "/end", "");
        assertThat(ApiIntegrationTest.<Integer>value(ended, "$.given.length()")).isEqualTo(300);
        assertThat(secondsOf("Acme")).isEqualTo(3000);
    }

    @Test
    void workForAClientGivesOnlyOpenTime() throws Exception {
        assertThat(read(WORK)).isEqualTo("null");
        assertThat(read("/api/clients/current")).endsWith("\"work\":null}");
        call(400, "POST", WORK, "{\"client\":\" \"}");
        call(200, "POST", WORK, "{\"client\":\"Initech\"}");
        String started = call(200, "POST", WORK, "{\"client\":\"Acme\",\"project\":\"Shop\"}");
        assertThat(ApiIntegrationTest.<String>value(started, "$.ended.client")).isEqualTo("Initech");
        assertThat(ApiIntegrationTest.<String>value(read("/api/clients/current"), "$.work.client")).isEqualTo("Acme");
        assertThat(ApiIntegrationTest.<String>value(read(WORK), "$.project")).isEqualTo("Shop");
        database.sql("UPDATE client_work SET started_at = ?::timestamptz").param(start.plusSeconds(300).toString()).update();
        assertThat(secondsOf("Acme")).isZero();
        String ended = call(200, "DELETE", WORK, "");
        assertThat(ApiIntegrationTest.<Integer>value(ended, "$.seconds")).isEqualTo(300 + 1200);
        assertThat(secondsOf("Acme")).isEqualTo(1500);
        assertThat(secondsOf("Globex")).isEqualTo(600);
        assertThat(ApiIntegrationTest.<List<String>>value(read("/api/clients/projects"), "$[*].project")).containsExactly("Shop");
        call(404, "DELETE", WORK, "");

        call(200, "PUT", "/api/clients/blocks", ApiIntegrationTest.<Object>value(ended, "$.given").toString());
        assertThat(secondsOf("Acme")).isZero();
        assertThat(secondsOf("Globex")).isEqualTo(600);
    }

    @Test
    void workEndsAtTheNextDayStart() throws Exception {
        call(200, "POST", WORK, "{\"client\":\"Acme\"}");
        database.sql("UPDATE client_work SET started_at = ?::timestamptz, ends_at = ?::timestamptz")
            .params(start.toString(), start.plusSeconds(1500).toString()).update();
        work.endFinished();
        assertThat(read(WORK)).isEqualTo("null");
        assertThat(secondsOf("Acme")).isEqualTo(900);
    }
}
