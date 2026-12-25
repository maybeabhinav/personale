package com.abhinavgpt.server;

import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.repository.AppSessionRepository;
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
import java.util.ArrayList;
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
    @Autowired private AppSessionRepository sessions;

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
        closeOf("editor", at(11, 0), at(11, 5));
        assertThat(totalSeconds()).isEqualTo(9 * 60 + 5 * 60);
    }

    /** The power failed shortly after 10:00 and the computer was on again at 11:00. */
    @Test
    void aTrackerThatStoppedWithoutACloseLeavesNoLongSession() throws Exception {
        openFor(900, "editor", at(10, 0));
        openFor(900, "editor", at(11, 0));
        closeOf("editor", at(11, 0), at(11, 10));
        assertThat(totalSeconds()).isEqualTo(600);
    }

    /** The tracker is back at 10:14 and noted before the crash that it was alive at 10:03. Without a note the last new title counts. */
    @Test
    void aCrashEndsTheSessionWhenTheTrackerWasLastSeen() throws Exception {
        openFor(300, "editor", at(10, 0));
        titleIn("editor", "y", null, at(10, 2));
        closeAfterCrash(at(10, 14), at(10, 3));
        assertThat(totalSeconds()).isEqualTo(180);
        openFor(900, "t3code-remote", at(12, 0));
        titleIn("t3code-remote", "y", null, at(12, 2));
        close(at(12, 14));
        assertThat(totalSeconds()).isEqualTo(180 + 120);
        openFor(900, "editor", at(13, 0));
        events.closeOrphanedSessions();
        closeAfterCrash(at(14, 0), at(13, 9));
        assertThat(totalSeconds()).as("the note is newer than the guess of the server").isEqualTo(300 + 540);
    }

    /** The server ended the session at a guess. Later it gets what the tracker had kept: another window, or a break. */
    @Test
    void aGuessedEndGivesWayToEveryLaterEvent() throws Exception {
        for (String late : List.of("window", "break", "window before a newer one")) {
            setUp();
            open("editor", at(10, 0));
            events.closeOrphanedSessions();
            assertThat(totalSeconds()).as("the guess").isEqualTo(300);
            if (late.endsWith("newer one")) open("chat", at(10, 4));
            if (late.equals("break")) idle(at(10, 1), at(10, 20));
            else open("browser", at(10, 1));
            if (late.equals("window")) close(at(10, 2));
            if (late.endsWith("newer one")) close(at(10, 5));
            assertThat(totalSeconds()).as(late).isEqualTo(late.equals("window") ? 120 : late.equals("break") ? 60 : 300);
            assertThat(countedTwice()).isZero();
        }
    }

    @Test
    void storedOverlapsCountOnceInEveryAnswer() throws Exception {
        store("editor", at(10, 0), at(10, 30));
        store("browser", at(10, 10), at(10, 20));
        store("Away", at(10, 40), at(11, 0));
        store("chat", at(10, 35), at(10, 45));
        assertThat(totalSeconds()).isEqualTo((10 + 10 + 5) * 60);
        assertThat(JsonPath.<Integer>read(get("/api/stats/day?date=2026-03-07"), "$.totalTrackedSeconds")).isEqualTo(25 * 60);
        assertThat(countedTwice()).isZero();
        send("POST", "/api/clients/entries", "{\"title\":\"Call\",\"from\":\"%s\",\"to\":\"%s\"}".formatted(at(10, 21), at(10, 30)));
        assertThat(totalSeconds()).isEqualTo(34 * 60);
    }

    private void store(String app, String from, String to) {
        AppSession session = new AppSession(app, app, "x", Instant.parse(from));
        session.setEndedAt(Instant.parse(to));
        sessions.save(app.equals("Away") ? AppSession.idleBlock(session.getStartedAt(), session.getEndedAt()) : session);
    }

    private long countedTwice() throws Exception {
        List<String> from = JsonPath.read(get(LOG), "$[?(@.away == false)].from");
        List<String> to = JsonPath.read(get(LOG), "$[?(@.away == false)].to");
        long millis = 0;
        for (int i = 1; i < from.size(); i++) millis += Math.max(0, Duration.between(Instant.parse(from.get(i)), Instant.parse(to.get(i - 1))).toMillis());
        return millis;
    }

    /** Sleep at 10:09 or at 10:01. The server wakes up first and ends the session at a guess. */
    @Test
    void aLateCloseCorrectsTheGuessOfTheServer() throws Exception {
        for (int minute : new int[]{9, 1}) {
            setUp();
            openFor(900, "editor", at(10, 0));
            titleIn("editor", "y", null, at(10, 1));
            events.closeOrphanedSessions();
            assertThat(totalSeconds()).isEqualTo(60);
            closeOf("editor", at(10, 0), at(10, minute));
            idle(at(10, minute), at(18, 0));
            assertThat(totalSeconds()).isEqualTo(minute * 60);
        }
    }

    @Test
    void aLateEventContinuesAGuessedSessionButNeverOverAddedTime() throws Exception {
        openFor(900, "editor", at(10, 0));
        events.closeOrphanedSessions();
        openFor(900, "browser", at(10, 3));
        closeOf("browser", at(10, 3), at(10, 10));
        assertThat(totalSeconds()).isEqualTo(600);
        openFor(900, "editor", at(11, 0));
        events.closeOrphanedSessions();
        send("POST", "/api/clients/entries", "{\"title\":\"Call\",\"client\":\"Acme\",\"from\":\"%s\",\"to\":\"%s\"}".formatted(at(11, 6), at(11, 30)));
        closeOf("editor", at(11, 0), at(11, 9));
        assertThat(totalSeconds()).isEqualTo(600 + 1800);
    }

    @Test
    void aLateEventIsNeverOpen() throws Exception {
        openFor(300, "editor", at(10, 20));
        events.closeOrphanedSessions();
        openFor(300, "chat", at(10, 0));
        openFor(300, "chat", at(10, 4));
        openFor(300, "browser", at(10, 8));
        assertThat(JsonPath.<Boolean>read(get("/api/tracking/state"), "$.openSession")).isFalse();
        assertThat(totalSeconds()).isEqualTo(480);
        closeOf("editor", at(10, 20), at(10, 24));
        closeOf("browser", at(10, 8), at(10, 10));
        assertThat(totalSeconds()).as("the close of a late session").isEqualTo(600 + 240);
        openFor(300, "chat", at(10, 15));
        assertThat(JsonPath.<Boolean>read(get("/api/tracking/state"), "$.openSession")).as("no session waits for its end").isFalse();
    }

    /** An event was refused once and comes back after all others, alone or with the close of its session. */
    @Test
    void anEventThatComesBackLaterGivesTheSameDay() throws Exception {
        List<ThrowingRunnable> day = List.of(
            () -> openFor(300, "editor", at(10, 0)), () -> openFor(300, "editor", at(10, 4)), () -> openFor(300, "chat", at(10, 8)),
            () -> closeOf("chat", at(10, 8), at(10, 9)), () -> close(at(10, 13)),
            () -> openFor(300, "browser", at(10, 14)), () -> openFor(300, "editor", at(10, 18)),
            () -> closeOf("editor", at(10, 18), at(10, 16)), () -> idle(at(10, 16), at(10, 40)),
            () -> openFor(300, "editor", at(10, 40)), () -> closeOf("editor", at(10, 40), at(10, 43)));
        for (int late = 0; late < day.size(); late++) {
            setUp();
            List<ThrowingRunnable> held = new ArrayList<>();
            for (int i = 0; i < day.size(); i++) {
                boolean isItsClose = !held.isEmpty() && List.of(3, 7, 10).contains(i) && late == i - 1;
                if (i == late || isItsClose) held.add(day.get(i));
                else day.get(i).run();
            }
            for (ThrowingRunnable event : held) event.run();
            assertThat(totalSeconds()).as("event " + late).isEqualTo((9 + 2 + 3) * 60);
            assertThat(countedTwice()).isZero();
        }
    }

    interface ThrowingRunnable {
        void run() throws Exception;
    }

    @Test
    void aCloseOfASessionThatNeverStartedIsRefused() throws Exception {
        var answer = mockMvc.perform(request(HttpMethod.POST, "/api/events/close").contentType(MediaType.APPLICATION_JSON)
            .content("{\"timestamp\":\"%s\",\"bundleId\":\"editor\",\"sessionStartedAt\":\"%s\"}".formatted(at(10, 4), at(10, 0)))).andReturn().getResponse();
        assertThat(answer.getStatus()).isEqualTo(400);
    }

    /** The user went away at 10:02. The tracker knew it at 10:05, after it had reported the window again at 10:04. */
    @Test
    void workOnAnotherDeviceRightAfterTheLastInputCounts() throws Exception {
        openFor(300, "editor", at(10, 0));
        openFor(300, "editor", at(10, 4));
        closeOf("editor", at(10, 4), at(10, 2));
        idle(at(10, 2), at(10, 3));
        openFor(900, "t3code-remote", at(10, 3));
        closeOf("t3code-remote", at(10, 3), at(10, 3));
        openFor(900, "t3code-remote", at(10, 3));
        closeOf("t3code-remote", at(10, 3), at(10, 9));
        assertThat(totalSeconds()).isEqualTo(8 * 60);
    }

    @Test
    void aSingleActionOnAnotherDeviceStaysAPointWhenItComesLate() throws Exception {
        for (int late = 0; late < 3; late++) {
            setUp();
            if (late != 0) openFor(900, "t3code-remote", at(10, 3));
            if (late == 2) closeOf("t3code-remote", at(10, 3), at(10, 3));
            if (late != 2) idle(at(10, 3), at(10, 12));
            openFor(300, "editor", at(10, 12));
            closeOf("editor", at(10, 12), at(10, 14));
            if (late == 0) openFor(900, "t3code-remote", at(10, 3));
            if (late != 2) closeOf("t3code-remote", at(10, 3), at(10, 3));
            else idle(at(10, 3), at(10, 12));
            assertThat(totalSeconds()).as("late " + late).isEqualTo(120);
        }
    }

    @Test
    void aWindowThatIsBackWithinTwoSecondsIsANewSession() throws Exception {
        Instant start = Instant.parse(at(10, 0));
        openFor(300, "editor", start.toString());
        openFor(300, "editor", start.plusSeconds(2).toString());
        openFor(300, "chat", start.plusSeconds(1).toString());
        closeOf("editor", start.plusSeconds(2).toString(), at(10, 2));
        assertThat(totalSeconds()).isEqualTo(120);
        assertThat(database.sql("SELECT SUM(duration_seconds) FROM app_sessions WHERE bundle_id = 'chat'").query(Integer.class).single()).isEqualTo(1);
    }

    @Test
    void aTitleThatIsSentTwiceIsStoredOnce() throws Exception {
        for (int i = 0; i < 2; i++) titleIn("editor", "y", null, at(10, 2));
        assertThat(database.sql("SELECT COUNT(*) FROM title_events").query(Integer.class).single()).isEqualTo(1);
    }

    @Test
    void aDeadSessionEndsBeforeTheFirstRead() throws Exception {
        openFor(300, "editor", at(10, 0));
        titleIn("editor", "y", null, at(10, 2));
        events.closeOrphanedSessions();
        assertThat(JsonPath.<Boolean>read(get("/api/tracking/state"), "$.openSession")).isFalse();
        assertThat(totalSeconds()).isEqualTo(120);
    }

    @Test
    void aRepeatedWindowIsNoInterruption() throws Exception {
        openFor(300, "editor", at(10, 0));
        openFor(300, "editor", at(10, 4));
        openFor(300, "chat", at(10, 5));
        closeOf("chat", at(10, 5), at(10, 6));
        assertThat(JsonPath.<List<String>>read(get("/api/stats/interruptors?date=2026-03-07"), "$[*].appName")).containsExactly("chat");
    }

    @Test
    void overlappingAwayTimeCountsOnce() throws Exception {
        idle(at(10, 30), at(12, 0));
        idle(at(10, 0), at(12, 0));
        idle(at(10, 30), at(12, 0));
        assertThat(JsonPath.<List<Integer>>read(get(LOG), "$[*].seconds")).containsExactly(1800, 5400);
        idle(at(13, 0), at(14, 0));
        long id = JsonPath.<List<Integer>>read(get(LOG), "$[*].breakId").getLast();
        send("PUT", "/api/clients/breaks/" + id, "{\"title\":\"Call\"}");
        idle(at(12, 30), at(14, 0));
        assertThat(totalSeconds()).isEqualTo(3600);
        assertThat(JsonPath.<List<Integer>>read(get(LOG), "$[*].seconds")).containsExactly(1800, 5400, 1800, 3600);
    }

    /** The clock was one hour fast until 10:30. */
    @Test
    void idleTimeTakesNothingFromSessionsInTheFuture() throws Exception {
        openFor(300, "editor", at(11, 0));
        openFor(900, "browser", at(11, 4));
        closeOf("browser", at(11, 4), at(11, 15));
        openFor(300, "editor", at(10, 30));
        openFor(300, "editor", at(10, 34));
        closeOf("editor", at(10, 34), at(10, 32));
        assertThat(totalSeconds()).isEqualTo(15 * 60 + 2 * 60);
    }

    @Test
    void aLongestTimeOutsideTheLimitsIsRefused() throws Exception {
        for (int seconds : new int[]{-1, 0, 1, 299, 14_401}) {
            var answer = mockMvc.perform(request(HttpMethod.POST, "/api/events").contentType(MediaType.APPLICATION_JSON)
                .content("{\"appName\":\"a\",\"bundleId\":\"a\",\"timestamp\":\"%s\",\"maxSeconds\":%d}".formatted(at(10, 0), seconds))).andReturn().getResponse();
            assertThat(answer.getStatus()).as("" + seconds).isEqualTo(400);
        }
        assertThat(database.sql("SELECT COUNT(*) FROM app_sessions").query(Integer.class).single()).isZero();
    }

    @Test
    void foldersWithOneNameAreTwoThings() throws Exception {
        for (int day = 5; day < 7; day++) {
            openIn("foot", "zsh", "portal: ~/clients/acme/portal", on(day, 10, 0));
            openIn("foot", "zsh", "portal: ~/clients/globex/portal", on(day, 10, 40));
            close(on(day, 11, 40));
            give("Acme", on(day, 10, 0), on(day, 10, 40));
        }
        openIn("foot", "zsh", "portal: ~/clients/acme/portal/api", at(10, 0));
        openIn("foot", "zsh", "portal: ~/clients/globex/portal", at(10, 20));
        close(at(11, 0));
        assertThat(JsonPath.<List<String>>read(get(LOG), "$[*].folder")).containsExactly("acme/portal", "globex/portal");
        assertThat(JsonPath.<List<String>>read(get(LOG), "$[*].suggestion.why")).containsExactly("repo acme/portal");
        assertThat(JsonPath.<List<String>>read(get(REPORT), "$.unmatched[*].folder")).containsExactly("globex/portal", "acme/portal");
        String preview = send("POST", "/api/clients/rules/preview", ("{\"from\":\"2026-03-07\",\"to\":\"2026-03-07\",\"dayStartHour\":0,\"rules\":["
            + "{\"client\":\"Acme\",\"keyword\":\"acme/portal\"},{\"client\":\"Acme\",\"keyword\":\"portal\"}]}"));
        assertThat(JsonPath.<List<Integer>>read(preview, "$[*].seconds")).containsExactly(1200, 3600);
        assertThat(JsonPath.<List<List<String>>>read(preview, "$[*].folders")).containsExactly(List.of("acme/portal"), List.of("globex/portal", "acme/portal"));
    }

    @Test
    void anAfternoonInAGeneralFolderSuggestsNothing() throws Exception {
        openIn("foot", "zsh", "~/Downloads", at(10, 0));
        close(at(11, 0));
        give("Acme", at(10, 0), at(10, 40));
        assertThat(get(REPORT)).as("one day").doesNotContain("suggestion");
        openIn("foot", "zsh", "~/Downloads", on(6, 10, 0));
        close(on(6, 11, 0));
        give("Acme", on(6, 10, 0), on(6, 10, 10));
        assertThat(get(REPORT)).as("less than half").doesNotContain("suggestion");
        give("Acme", on(6, 10, 0), on(6, 10, 40));
        assertThat(JsonPath.<String>read(get(REPORT), "$.unmatched[0].suggestion.why")).isEqualTo("folder ~/Downloads");
    }

    @Test
    void aServerThatWasDownDoesNotCutTheSessionOfALiveTracker() throws Exception {
        Instant start = Instant.now().minus(Duration.ofMinutes(40)).truncatedTo(ChronoUnit.SECONDS);
        openFor(900, "editor", start.toString());
        events.closeOrphanedSessions();
        openFor(900, "editor", start.plusSeconds(605).toString());
        openFor(900, "browser", start.plusSeconds(1210).toString());
        closeOf("browser", start.plusSeconds(1210).toString(), start.plusSeconds(1800).toString());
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
        assertThat(get(REPORT)).as("less than half").doesNotContain("suggestion");
        give("Acme", at(10, 0), at(10, 50));
        for (String path : List.of("$.unmatched[0].suggestion", "$.unmatched[1].suggestion")) {
            assertThat(JsonPath.<Object>read(get(REPORT), path).toString())
                .isEqualTo("{client=Acme, project=null, why=repo website, days=1, seconds=3000}");
        }
        assertThat(JsonPath.<List<String>>read(get(LOG), "$[*].suggestion.client")).containsExactly("Acme", "Acme");
        give("Globex", at(10, 50), at(11, 0));
        assertThat(get(REPORT)).as("split between two clients").doesNotContain("suggestion");
        give("Acme", at(10, 50), at(11, 0));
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
        for (int part = 0; part < 3; part++) openIn("foot", "acme", "~/lab/x", start.plusSeconds(part * 600).toString());
        String now = get("/api/clients/current");
        assertThat(JsonPath.<Object>read(now, "$.reason")).isNull();
        assertThat(JsonPath.<String>read(now, "$.folder")).isEqualTo("~/lab/x");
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
        return on(7, hour, minute);
    }

    private static String on(int day, int hour, int minute) {
        return LocalDate.of(2026, 3, day).atTime(LocalTime.of(hour, minute)).atZone(ZoneId.systemDefault()).toInstant().toString();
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

    private void closeAfterCrash(String time, String aliveAt) throws Exception {
        send("POST", "/api/events/close", "{\"timestamp\":\"%s\",\"aliveAt\":\"%s\"}".formatted(time, aliveAt));
    }

    private void closeOf(String app, String startedAt, String time) throws Exception {
        send("POST", "/api/events/close", "{\"timestamp\":\"%s\",\"bundleId\":\"%s\",\"sessionStartedAt\":\"%s\"}".formatted(time, app, startedAt));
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
