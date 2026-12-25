package com.abhinavgpt.server;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/** A page belongs only to the window of the browser that reported it. */
class BrowserWindowIntegrationTest extends ApiIntegrationTest {

    private static final String DAY = "2027-03-08";
    private static final String LOG = "/api/clients/log?date=" + DAY;

    @BeforeEach
    void setUp() throws Exception {
        clear();
        database.sql("DELETE FROM tracking_rules").update();
    }

    @Test
    void aBrowserWithoutAnExtensionGetsNoPageOfAnotherOne() throws Exception {
        window("brave-origin", "Plan - Brave Origin", 10, 0);
        page("brave", "acme.example", 10, 0);
        window("Mullvad Browser", "News — Mullvad Browser", 10, 10);
        page("brave", "late.example", 10, 15);
        window("Microsoft-edge", "Mail", 10, 20);
        window("chromium", "Docs - Chromium", 10, 30);
        page("chrome", "docs.example", 10, 30);
        window("firefox", "Other", 10, 40);
        page("unknown", "any.example", 10, 40);
        close(10, 50);
        assertThat(rows("domain")).containsExactly("acme.example", null, null, "docs.example", "any.example");
        assertThat(ApiIntegrationTest.<List<String>>value(read("/api/stats/domains?date=" + DAY), "$..sources[*].name"))
            .containsExactlyInAnyOrder("acme.example", "docs.example", "any.example", "(other browsing)", "(other browsing)");
        assertThat(ApiIntegrationTest.<List<Integer>>value(read("/api/stats/sessions?date=" + DAY), "$..topDomains[?(@.domain == 'acme.example')].seconds")).containsExactly(600);
    }

    @Test
    void braveHadTheNameOfChromeBeforeItSaidItsOwn() throws Exception {
        database.sql("INSERT INTO app_sessions (app_name, bundle_id, started_at, ended_at) SELECT 'brave', 'brave-browser', at, at + interval '9 minutes' "
            + "FROM (VALUES ('2026-03-07T10:00:00Z'::timestamptz), ('2027-03-08T10:00:00Z'::timestamptz)) times (at)").update();
        database.sql("INSERT INTO browser_events (domain, browser, timestamp) SELECT 'acme.example', 'chrome', started_at FROM app_sessions").update();
        assertThat(ApiIntegrationTest.<List<String>>value(read("/api/clients/log?date=2026-03-07"), "$[*].domain")).containsExactly("acme.example");
        assertThat(rows("domain")).containsExactly((String) null);
    }

    @Test
    void aBrowserThatIsNotRecordedHasNoPages() throws Exception {
        call(204, "PUT", "/api/tracking-rules/browsers", "{\"browser\":\"brave\",\"enabled\":false}");
        window("brave-origin", "Plan", 10, 0);
        page("brave", "acme.example", 10, 0);
        close(10, 10);
        assertThat(rows("domain")).containsExactly((String) null);
        assertThat(read("/api/events/browsers")).isEqualTo("[]");
    }

    @Test
    void aPrivateWindowHasNoTitleAndNoSite() throws Exception {
        window("brave-origin", "Plan", 10, 0);
        page("brave", "acme.example", 10, 0);
        call(200, "POST", "/api/events", ("{\"appName\":\"brave-origin\",\"bundleId\":\"brave-origin\",\"windowTitle\":\"Secret\",\"privateWindow\":true,"
            + "\"timestamp\":\"%s\"}").formatted(at(DAY, 10, 0).replace(":00Z", ":01Z")));
        window("brave-origin", "Plan", 10, 10);
        page("brave", "acme.example", 10, 10);
        close(10, 20);
        assertThat(rows("domain")).containsExactly("acme.example", null, "acme.example");
        assertThat(rows("detail")).containsExactly("acme.example - Page", "", "acme.example - Page");
        assertThat(ApiIntegrationTest.<List<Integer>>value(read("/api/stats/sessions?date=" + DAY), "$..topDomains[*].seconds")).containsExactly(601);
        assertThat(database.sql("SELECT count(*) FROM app_sessions WHERE window_title = 'Secret'").query(Integer.class).single()).isZero();
    }

    private List<String> rows(String field) throws Exception {
        return value(read(LOG), "$[*]." + field);
    }

    private void window(String app, String title, int hour, int minute) throws Exception {
        call(200, "POST", "/api/events", "{\"appName\":\"%s\",\"bundleId\":\"%s\",\"windowTitle\":\"%s\",\"timestamp\":\"%s\"}".formatted(app, app, title, at(DAY, hour, minute)));
    }

    private void page(String browser, String domain, int hour, int minute) throws Exception {
        call(200, "POST", "/api/events/browser", "{\"domain\":\"%s\",\"title\":\"Page\",\"url\":\"https://%s/\",\"browser\":\"%s\",\"timestamp\":\"%s\"}"
            .formatted(domain, domain, browser, at(DAY, hour, minute)));
    }

    private void close(int hour, int minute) throws Exception {
        call(200, "POST", "/api/events/close", "{\"timestamp\":\"%s\"}".formatted(at(DAY, hour, minute)));
    }
}
