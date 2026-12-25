package com.abhinavgpt.server;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/** What the reports say about time in Personale itself, about work that comes back and about a session. */
class PersonaleTimeIntegrationTest extends ApiIntegrationTest {

    private static final LocalDate TODAY = LocalDate.now();

    @BeforeEach
    void setUp() throws Exception {
        clear();
    }

    @Test
    void timeInPersonaleIsNotClientWorkUntilTheOwnerSaysSo() throws Exception {
        work(1, 10, "personale", "Review", null);
        work(1, 11, "editor", "Notes", null);
        assertThat(clients(1)).containsExactly("Internal");
        assertThat(ApiIntegrationTest.<Integer>value(report(1), "$.unmatchedSeconds")).isEqualTo(1800);
        assertThat(ApiIntegrationTest.<List<String>>value(read("/api/clients/log?date=" + day(1)), "$[*].reason.kind")).containsExactly("personale");
        String range = "{\"from\":\"%s\",\"to\":\"%s\",\"client\":\"Acme\"}".formatted(at(day(1), 10, 0), at(day(1), 11, 30));
        assertThat(ApiIntegrationTest.<List<Object>>value(call(200, "POST", "/api/clients/blocks/preview", range), "$.conflicts")).isEmpty();
        String preview = call(200, "POST", "/api/clients/rules/preview",
            "{\"from\":\"%s\",\"to\":\"%s\",\"dayStartHour\":0,\"rules\":[{\"client\":\"Acme\",\"keyword\":\"review\"}]}".formatted(day(9), TODAY));
        assertThat(ApiIntegrationTest.<Map<String, Object>>value(preview, "$[0]")).containsEntry("seconds", 1800).containsEntry("movedSeconds", 0);
        call(200, "POST", "/api/clients/rules", "[{\"client\":\"Acme\",\"keyword\":\"review\"}]");
        assertThat(clients(1)).containsExactly("Acme");
        database.sql("DELETE FROM client_rules").update();
        call(200, "PUT", "/api/clients/blocks", "[" + range + "]");
        assertThat(clients(1)).containsExactly("Acme");
    }

    @Test
    void workForAClientGetsTheTimeInPersonale() throws Exception {
        call(200, "POST", "/api/clients/work", "{\"client\":\"Acme\",\"dayStartHour\":0}");
        database.sql("UPDATE client_work SET started_at = now() - interval '20 minutes'").update();
        database.sql("INSERT INTO app_sessions (app_name, bundle_id, started_at) VALUES ('personale', 'personale', now() - interval '10 minutes')").update();
        String current = read("/api/clients/current");
        assertThat(ApiIntegrationTest.<Map<String, Object>>value(current, "$")).containsEntry("client", null);
        assertThat(ApiIntegrationTest.<String>value(current, "$.reason.kind")).isEqualTo("work");
        assertThat(ApiIntegrationTest.<Integer>value(call(200, "DELETE", "/api/clients/work", ""), "$.seconds")).isBetween(595, 605);
        database.sql("DELETE FROM client_blocks").update();
        assertThat(ApiIntegrationTest.<Map<String, Object>>value(read("/api/clients/current"), "$")).containsEntry("client", "Internal").containsEntry("reason", Map.of("kind", "personale"));
    }

    @Test
    void workThatWasOpenOnFiveOfTheLastDaysSaysSo() throws Exception {
        for (int ago = 1; ago <= 9; ago += 2) work(ago, 10, "foot", "make " + ago, "footer: ~/lab/footer");
        for (int ago = 1; ago <= 7; ago += 2) work(ago, 11, "editor", "Weekly plan " + ago, null);
        assertThat(openDays(1)).containsExactly(Map.of("detail", "make 1", "openDays", 5));
        work(16, 11, "editor", "Weekly plan", null);
        assertThat(openDays(1)).as("too long ago").hasSize(1);
        work(9, 11, "editor", "Weekly plan 12", null);
        assertThat(openDays(1)).hasSize(2);
        call(200, "PUT", "/api/clients/blocks", "[{\"from\":\"%s\",\"to\":\"%s\",\"client\":\"Acme\"}]".formatted(at(day(9), 10, 0), at(day(9), 10, 30)));
        assertThat(openDays(1)).extracting(row -> row.get("detail")).containsExactly("Weekly plan 1");
    }

    @Test
    void aSessionIsNamedAfterItsLongestClientAndAUsefulTitle() throws Exception {
        window("10:00", "foot", "htop");
        window("10:10", "editor", "Acme plan");
        window("10:18", "editor", "acme");
        window("10:40", "editor", "Budget draft");
        closeAt("10:50");
        call(200, "POST", "/api/clients/rules", "[{\"client\":\"Acme\",\"project\":\"Shop\",\"keyword\":\"acme\"}]");
        assertThat(sessionWork()).isEqualTo(Map.of("client", "Acme", "project", "Shop", "app", "editor", "bundleId", "editor", "detail", "Acme plan"));
        database.sql("DELETE FROM client_rules").update();
        assertThat(sessionWork()).isEqualTo(Map.of("app", "editor", "bundleId", "editor", "detail", "Budget draft"));
    }

    @Test
    void aSessionWithOneMinuteOfAClientIsNamedAfterTheUnassignedWork() throws Exception {
        window("11:08", "editor", "Weekly plan");
        window("11:39", "editor", "Acme checkout");
        closeAt("11:40");
        call(200, "POST", "/api/clients/rules", "[{\"client\":\"Acme\",\"keyword\":\"acme\"}]");
        assertThat(sessionWork()).isEqualTo(Map.of("app", "editor", "bundleId", "editor", "detail", "Weekly plan"));
    }

    @Test
    void aClientWithTheMostTimeInAllItsProjectsNamesTheSession() throws Exception {
        window("10:00", "editor", "Acme shop cart");
        window("10:10", "editor", "Globex routes");
        window("10:25", "editor", "Acme site header");
        closeAt("10:37");
        call(200, "POST", "/api/clients/rules", "[{\"client\":\"Acme\",\"project\":\"Shop\",\"keyword\":\"acme shop\"},"
            + "{\"client\":\"Acme\",\"project\":\"Site\",\"keyword\":\"acme site\"},{\"client\":\"Globex\",\"keyword\":\"globex\"}]");
        assertThat(sessionWork()).isEqualTo(Map.of("client", "Acme", "project", "Site", "app", "editor", "bundleId", "editor", "detail", "Acme site header"));
    }

    @Test
    void aCommandIsNamedAfterItsFolderUnlessThatIsTheHomeFolder() throws Exception {
        window("10:00", "foot", "htop", "~");
        window("10:25", "foot", "htop", "website: ~/code/website");
        window("10:45", "editor", "notes.md");
        closeAt("10:55");
        assertThat(sessionWork()).isEqualTo(Map.of("place", "website"));
    }

    @Test
    void aSessionWithOnlyBareTitlesIsNamedAfterItsLongestApp() throws Exception {
        window("10:00", "editor", "editor");
        window("10:10", "foot", "htop");
        window("10:30", "foot", "-zsh");
        closeAt("10:35");
        assertThat(sessionWork()).isEqualTo(Map.of("app", "foot", "bundleId", "foot"));
    }

    private Map<String, Object> sessionWork() throws Exception {
        return value(read("/api/stats/sessions?date=" + day(1)), "$[0].work");
    }

    private void window(String time, String app, String title) throws Exception {
        window(time, app, title, null);
    }

    private void window(String time, String app, String title, String context) throws Exception {
        call(200, "POST", "/api/events", "{\"appName\":\"%s\",\"bundleId\":\"%s\",\"windowTitle\":\"%s\",\"enrichedContext\":%s,\"timestamp\":\"%s\"}"
            .formatted(app, app, title, context == null ? null : "\"" + context + "\"", yesterdayAt(time)));
    }

    private void closeAt(String time) throws Exception {
        call(200, "POST", "/api/events/close", "{\"timestamp\":\"%s\"}".formatted(yesterdayAt(time)));
        call(204, "PUT", "/api/categories/assignments", "[{\"kind\":\"app\",\"name\":\"editor\",\"category\":\"Code\"},{\"kind\":\"app\",\"name\":\"foot\",\"category\":\"Code\"}]");
    }

    private static String yesterdayAt(String time) {
        return at(day(1), Integer.parseInt(time.substring(0, 2)), Integer.parseInt(time.substring(3)));
    }

    private List<Map<String, Object>> openDays(int ago) throws Exception {
        return value(report(ago), "$.unmatched[?(@.openDays)]['detail','openDays']");
    }

    private String report(int ago) throws Exception {
        return read("/api/clients/report?from=%s&to=%s".formatted(day(ago), day(ago)));
    }

    private List<String> clients(int ago) throws Exception {
        return value(report(ago), "$.clients[*].client");
    }

    private static String day(int ago) {
        return TODAY.minusDays(ago).toString();
    }

    private void work(int ago, int hour, String app, String title, String context) throws Exception {
        call(200, "POST", "/api/events", "{\"appName\":\"%s\",\"bundleId\":\"%s\",\"windowTitle\":\"%s\",\"enrichedContext\":%s,\"timestamp\":\"%s\"}"
            .formatted(app, app, title, context == null ? null : "\"" + context + "\"", at(day(ago), hour, 0)));
        call(200, "POST", "/api/events/close", "{\"timestamp\":\"%s\"}".formatted(at(day(ago), hour, 30)));
    }
}
