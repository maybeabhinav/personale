package com.abhinavgpt.server;

import com.abhinavgpt.server.service.EventService;
import com.jayway.jsonpath.JsonPath;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.test.web.servlet.MockMvc;

import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.request;

/** What the tracker sends late, twice or never must not change the length of a day. */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig.class)
class CaptureIntegrationTest {

    private static final String REPORT = "/api/clients/report?from=2026-03-07&to=2026-03-07";
    private static final String LOG = "/api/clients/log?date=2026-03-07";

    @Autowired private MockMvc mockMvc;
    @Autowired private JdbcClient database;
    @Autowired private EventService events;

    @BeforeEach
    void setUp() {
        for (String table : List.of("app_sessions", "title_events", "browser_events", "client_rules", "client_blocks", "billed_periods", "exclusions",
            "client_profiles", "pomodoro_sessions", "client_work", "tracking_rules")) database.sql("DELETE FROM " + table).update();
    }

    @Test
    void aRepeatedAwayTimeIsStoredOnce() throws Exception {
        for (int i = 0; i < 2; i++) idle(at(12, 0), at(12, 30));
        assertThat(JsonPath.<Integer>read(get(LOG), "$.length()")).isEqualTo(1);
    }

    /** The tracker stops after the server got a part of the unsent file and sends that part again at its next start. */
    @Test
    void eventsThatWereProcessedBeforeAddNoTime() throws Exception {
        open("editor", at(10, 0));
        open("browser", at(10, 20));
        open("editor", at(10, 40));
        open("editor", at(10, 0));
        open("browser", at(10, 20));
        open("editor", at(10, 40));
        close(at(11, 0));
        open("editor", at(10, 40));
        assertThat(totalSeconds()).isEqualTo(3600);
    }

    @Test
    void aLateCloseDoesNotEndANewerSession() throws Exception {
        open("editor", at(10, 0));
        close(at(9, 50));
        close(at(10, 30));
        assertThat(totalSeconds()).isEqualTo(1800);
    }

    @Test
    void timeAfterTheLastInputIsTakenBack() throws Exception {
        openFor(900, "editor", at(10, 0));
        openFor(900, "editor", at(10, 10));
        openFor(900, "browser", at(10, 12));
        send("POST", "/api/events/close", "{\"timestamp\":\"%s\",\"bundleId\":\"browser\",\"sessionStartedAt\":\"%s\"}".formatted(at(10, 9), at(10, 12)));
        idle(at(10, 9), at(11, 0));
        openFor(900, "editor", at(11, 0));
        close(at(11, 5));
        assertThat(totalSeconds()).isEqualTo(9 * 60 + 5 * 60);
    }

    /** The power failed shortly after 10:00 and the computer was on again at 11:00. */
    @Test
    void aTrackerThatStoppedWithoutACloseLeavesNoLongSession() throws Exception {
        openFor(900, "editor", at(10, 0));
        openFor(900, "editor", at(11, 0));
        close(at(11, 10));
        assertThat(totalSeconds()).isEqualTo(300 + 600);
    }

    @Test
    void aServerThatWasDownDoesNotCutTheSessionOfALiveTracker() throws Exception {
        Instant start = Instant.now().minus(Duration.ofMinutes(40)).truncatedTo(ChronoUnit.SECONDS);
        openFor(900, "editor", start.toString());
        events.closeOrphanedSessions();
        openFor(900, "editor", start.plusSeconds(605).toString());
        openFor(900, "browser", start.plusSeconds(1210).toString());
        close(start.plusSeconds(1800).toString());
        assertThat(database.sql("SELECT SUM(duration_seconds) FROM app_sessions").query(Integer.class).single()).isEqualTo(1800);
    }

    @Test
    void aRuleMatchesTheFolderInEveryAnswer() throws Exception {
        openIn("editor", "x", null, at(9, 0));
        openIn("foot", "zsh", "acme-shop: ~/code/acme-shop", at(10, 0));
        openIn("foot", "zsh", "globex-api: ~/code/globex-api", at(10, 20));
        titleIn("foot", "htop", "acme-shop: ~/code/acme-shop/docs", at(10, 30));
        titleIn("foot", "htop", null, at(10, 40));
        close(at(11, 0));
        String preview = send("POST", "/api/clients/rules/preview",
            "{\"from\":\"2026-03-07\",\"to\":\"2026-03-07\",\"dayStartHour\":0,\"rules\":[{\"client\":\"Acme\",\"keyword\":\"acme-shop\"}]}");
        assertThat(JsonPath.<Integer>read(preview, "$[0].seconds")).isEqualTo(1800);
        rules("acme-shop");
        assertThat(JsonPath.<Integer>read(get(REPORT), "$.clients[0].seconds")).isEqualTo(1800);
        assertThat(JsonPath.<List<String>>read(get(REPORT), "$.unmatched[*].folder")).containsExactly("globex-api");
        assertThat(JsonPath.<List<Integer>>read(get("/api/clients/activities?client=Acme&from=2026-03-07&to=2026-03-07"), "$[*].seconds"))
            .containsExactly(1200, 600);
        assertThat(JsonPath.<List<String>>read(get(LOG), "$[*].client")).containsExactly(null, "Acme", null, "Acme", null);
    }

    @Test
    void aRuleMatchesTheSiteOfAWebApp() throws Exception {
        send("POST", "/api/events", ("{\"appName\":\"desk.acme.example\",\"bundleId\":\"chrome-desk.acme.example__inbox-Default\",\"windowTitle\":\"Inbox\","
            + "\"timestamp\":\"%s\"}").formatted(at(10, 0)));
        close(at(10, 30));
        rules("acme.example");
        assertThat(JsonPath.<Integer>read(get(REPORT), "$.clients[0].seconds")).isEqualTo(1800);
    }

    @Test
    void anAppWithoutTitlesHasNoFolder() throws Exception {
        send("PUT", "/api/tracking-rules/titles", "{\"kind\":\"app\",\"name\":\"foot\",\"enabled\":false}");
        openIn("foot", "zsh", "acme-shop: ~/code/acme-shop", at(10, 0));
        titleIn("foot", "zsh", "acme-shop: ~/code/acme-shop", at(10, 10));
        assertThat(database.sql("SELECT COUNT(*) FROM app_sessions WHERE enriched_context IS NOT NULL OR window_title IS NOT NULL")
            .query(Integer.class).single()).isZero();
        assertThat(database.sql("SELECT COUNT(*) FROM title_events").query(Integer.class).single()).isZero();
    }

    @Test
    void openWorkGetsTheClientThatHadTheSameFolderBefore() throws Exception {
        openIn("foot", "zsh", "website: ~/code/website", at(10, 0));
        openIn("foot", "vim", "website: ~/code/website", at(11, 0));
        close(at(11, 30));
        assertThat(get(REPORT)).doesNotContain("suggestion");
        give("Acme", at(10, 0), at(10, 40));
        for (String path : List.of("$.unmatched[0].suggestion", "$.unmatched[1].suggestion")) {
            assertThat(JsonPath.<Object>read(get(REPORT), path).toString())
                .isEqualTo("{client=Acme, project=null, why=repo website, days=1, seconds=2400}");
        }
        assertThat(JsonPath.<List<String>>read(get(LOG), "$[*].suggestion.client")).containsExactly("Acme", "Acme");
        give("Globex", at(10, 40), at(10, 50));
        assertThat(get(REPORT)).as("split between two clients").doesNotContain("suggestion");
        give("Acme", at(10, 40), at(10, 50));
        send("PUT", "/api/clients/profiles", "{\"client\":\"Acme\",\"archived\":true}");
        assertThat(get(REPORT)).as("archived client").doesNotContain("suggestion");
    }

    @Test
    void aSiteThatIsMostlyOpenSuggestsNothing() throws Exception {
        for (int hour = 9; hour < 12; hour++) {
            send("POST", "/api/events", "{\"appName\":\"firefox\",\"bundleId\":\"firefox\",\"timestamp\":\"%s\"}".formatted(at(hour, 0)));
            send("POST", "/api/events/browser", "{\"domain\":\"news.example\",\"title\":\"Story %d\",\"timestamp\":\"%s\"}".formatted(hour, at(hour, 0)));
        }
        close(at(12, 0));
        give("Acme", at(9, 0), at(10, 0));
        assertThat(get(REPORT)).doesNotContain("suggestion");
        give("Acme", at(10, 0), at(11, 0));
        assertThat(JsonPath.<String>read(get(REPORT), "$.unmatched[0].suggestion.why")).isEqualTo("site news.example");
    }

    @Test
    void whatIsTrackedNowSaysSinceWhenAndWhy() throws Exception {
        Instant start = Instant.now().minus(Duration.ofMinutes(25)).truncatedTo(ChronoUnit.SECONDS);
        for (int part = 0; part < 3; part++) openIn("foot", "acme", null, start.plusSeconds(part * 600).toString());
        String now = get("/api/clients/current");
        assertThat(JsonPath.<Object>read(now, "$.reason")).isNull();
        assertThat(JsonPath.<String>read(now, "$.since")).isEqualTo(start.toString());
        assertThat(JsonPath.<String>read(now, "$.lastEventAt")).isGreaterThan(start.toString());
        send("POST", "/api/clients/work", "{\"client\":\"Globex\"}");
        assertThat(JsonPath.<Object>read(get("/api/clients/current"), "$.reason").toString()).isEqualTo("{kind=work}");
        send("POST", "/api/pomodoro/start", "{\"goal\":\"x\",\"targetSeconds\":600,\"client\":\"Initech\"}");
        assertThat(JsonPath.<Object>read(get("/api/clients/current"), "$.reason").toString()).isEqualTo("{kind=focus}");
        rules("acme");
        assertThat(JsonPath.<String>read(get("/api/clients/current"), "$.reason.kind")).isEqualTo("rule");
        assertThat(JsonPath.<String>read(get("/api/clients/current"), "$.reason.keyword")).isEqualTo("acme");
        give("Hooli", start.toString(), start.plusSeconds(7200).toString());
        assertThat(JsonPath.<Object>read(get("/api/clients/current"), "$.reason").toString()).isEqualTo("{kind=block}");
        String state = get("/api/tracking/state");
        assertThat(JsonPath.<Boolean>read(state, "$.openSession")).isTrue();
        assertThat(JsonPath.<Integer>read(state, "$.trackerSilentSeconds")).isLessThan(30);
    }

    private void rules(String keyword) throws Exception {
        send("POST", "/api/clients/rules", "[{\"client\":\"Acme\",\"keyword\":\"%s\"}]".formatted(keyword));
    }

    private void give(String client, String from, String to) throws Exception {
        send("PUT", "/api/clients/blocks", "[{\"from\":\"%s\",\"to\":\"%s\",\"client\":\"%s\"}]".formatted(from, to, client));
    }

    private void openIn(String app, String title, String context, String time) throws Exception {
        send("POST", "/api/events", event(app, title, context, time));
    }

    private void titleIn(String app, String title, String context, String time) throws Exception {
        send("POST", "/api/events/title", event(app, title, context, time));
    }

    private static String event(String app, String title, String context, String time) {
        return "{\"appName\":\"%s\",\"bundleId\":\"%s\",\"windowTitle\":\"%s\",\"enrichedContext\":%s,\"timestamp\":\"%s\"}"
            .formatted(app, app, title, context == null ? null : "\"" + context + "\"", time);
    }

    private int totalSeconds() throws Exception {
        return JsonPath.<Integer>read(get(REPORT), "$.totalSeconds");
    }

    private static String at(int hour, int minute) {
        return LocalDate.of(2026, 3, 7).atTime(LocalTime.of(hour, minute)).atZone(ZoneId.systemDefault()).toInstant().toString();
    }

    private void open(String app, String time) throws Exception {
        send("POST", "/api/events", "{\"appName\":\"%s\",\"bundleId\":\"%s\",\"windowTitle\":\"x\",\"timestamp\":\"%s\"}".formatted(app, app, time));
    }

    private void openFor(int maxSeconds, String app, String time) throws Exception {
        send("POST", "/api/events", "{\"appName\":\"%s\",\"bundleId\":\"%s\",\"windowTitle\":\"x\",\"timestamp\":\"%s\",\"maxSeconds\":%d}"
            .formatted(app, app, time, maxSeconds));
    }

    private void close(String time) throws Exception {
        send("POST", "/api/events/close", "{\"timestamp\":\"%s\"}".formatted(time));
    }

    private void idle(String from, String to) throws Exception {
        send("POST", "/api/events/idle", "{\"startedAt\":\"%s\",\"endedAt\":\"%s\"}".formatted(from, to));
    }

    private String get(String path) throws Exception {
        return send("GET", path, "");
    }

    private String send(String method, String path, String body) throws Exception {
        var answer = mockMvc.perform(request(HttpMethod.valueOf(method), path).contentType(MediaType.APPLICATION_JSON).content(body)).andReturn().getResponse();
        assertThat(answer.getStatus()).as(method + " " + path + " " + answer.getErrorMessage()).isLessThan(300);
        return answer.getContentAsString(StandardCharsets.UTF_8);
    }
}
