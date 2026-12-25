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
            .containsExactlyInAnyOrder("acme.example", "docs.example", "any.example", "Mullvad Browser", "Microsoft-edge");
        assertThat(ApiIntegrationTest.<List<Integer>>value(read("/api/stats/sessions?date=" + DAY), "$..topDomains[?(@.domain == 'acme.example')].seconds")).containsExactly(600);
    }

    @Test
    void anOldExtensionCallsBraveChromeUntilItIsReloaded() throws Exception {
        window("brave-origin", "Plan", 10, 0);
        page("chrome", "old.example", 10, 0);
        assertThat(ApiIntegrationTest.<List<Object>>value(read("/api/events/browsers"), "$[*]['browser','old']")).containsExactly(Map.of("browser", "chrome", "old", true));
        event("chrome", "chrome.example", "a", false, 10, 10);
        event("brave", "brave.example", "b", false, 10, 20);
        close(10, 30);
        assertThat(rows("domain")).containsExactly("old.example", "brave.example");
        assertThat(ApiIntegrationTest.<List<Boolean>>value(read("/api/events/browsers"), "$[*].old")).containsExactly(false, false);
    }

    /** The browser and the tracker see the change of the window at the same time, in any order. */
    @Test
    void aPageEndsWhenTheFocusGoesToAProfileWithoutTheExtension() throws Exception {
        for (int second : new int[]{0, 1}) {
            setUp();
            window("brave-origin", "Plan", 10, 0);
            event("brave", "acme.example", "a", false, 10, 0);
            ended("a", 10, 5, 1 - second);
            title("Mail", 10, 5, second);
            close(10, 20);
            assertThat(rows("domain")).as("end %d s after the title", 1 - 2 * second).startsWith("acme.example").endsWith((String) null);
            assertThat(seconds("acme.example")).isBetween(300, 301);
        }
    }

    @Test
    void theEndOfOneProfileLeavesThePageOfAnotherAlone() throws Exception {
        window("brave-origin", "Plan", 10, 0);
        event("brave", "acme.example", "a", false, 10, 0);
        event("brave", "globex.example", "b", false, 10, 5);
        ended("a", 10, 5, 1);
        ended("b", 10, 9, 59);
        window("foot", "zsh", 10, 10);
        window("brave-origin", "Plan", 10, 20);
        event("brave", "globex.example", "b", false, 10, 20);
        close(10, 30);
        assertThat(rows("domain")).containsExactly("acme.example", "globex.example", null, "globex.example");
    }

    @Test
    void aPageStaysWhenTheTrackerReportsTheSameWindowAgain() throws Exception {
        call(204, "PUT", "/api/categories/assignments", "[{\"kind\":\"website\",\"name\":\"acme.example\",\"category\":\"Code\"}]");
        for (int minute = 0; minute < 20; minute += 4) window("brave-origin", "Page - Brave", 10, minute);
        page("brave", "acme.example", 10, 0);
        close(10, 20);
        String query = "?date=" + DAY;
        assertThat(ApiIntegrationTest.<List<Integer>>value(read("/api/stats/categories" + query), "$[?(@.category == 'Code')].totalSeconds")).containsExactly(1200);
        assertThat(ApiIntegrationTest.<List<Integer>>value(read("/api/stats/domains" + query), "$..sources[?(@.name == 'acme.example')].seconds")).containsExactly(1200);
        assertThat(ApiIntegrationTest.<List<String>>value(read("/api/stats/timeline" + query), "$[*].category")).containsExactly("Code");
        assertThat(ApiIntegrationTest.<List<Integer>>value(read("/api/reviews" + query), "$[*].topDomains[*].seconds")).containsExactly(1200);
        assertThat(ApiIntegrationTest.<List<String>>value(read("/api/stats/activity" + query), "$[*].detail")).containsOnly("acme.example — Page");
        assertThat(ApiIntegrationTest.<List<Integer>>value(read("/api/insights/overview?from=" + DAY + "&to=" + DAY), "$.longestFocusSessions[*].durationSeconds")).containsExactly(1200);
        call(204, "PUT", "/api/categories/assignments", "[{\"kind\":\"website\",\"name\":\"acme.example\",\"category\":\"Browsing\"}]");
    }

    @Test
    void anAppInTheCategoryOfBrowsersHasNoPages() throws Exception {
        call(204, "PUT", "/api/categories/assignments", "[{\"kind\":\"app\",\"name\":\"zotero\",\"category\":\"Browsing\"},{\"kind\":\"app\",\"name\":\"thorium-browser\",\"category\":\"Browsing\"}]");
        window("zotero", "Paper", 10, 0);
        page("chrome", "acme.example", 10, 0);
        window("thorium-browser", "Plan", 10, 10);
        page("chrome", "acme.example", 10, 10);
        close(10, 20);
        assertThat(rows("domain")).containsExactly(null, "acme.example");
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

    private void event(String browser, String domain, String profile, boolean ended, int hour, int minute) throws Exception {
        event(browser, domain, profile, ended, at(DAY, hour, minute));
    }

    private void event(String browser, String domain, String profile, boolean ended, String at) throws Exception {
        call(200, "POST", "/api/events/browser", "{\"domain\":\"%s\",\"title\":\"Page\",\"url\":\"\",\"browser\":\"%s\",\"version\":\"1.1.0\",\"profile\":\"%s\",\"ended\":%b,\"timestamp\":\"%s\"}"
            .formatted(domain, browser, profile, ended, at));
    }

    private void ended(String profile, int hour, int minute, int second) throws Exception {
        event("brave", "", profile, true, at(DAY, hour, minute).replace(":00Z", ":%02dZ".formatted(second)));
    }

    private void title(String title, int hour, int minute, int second) throws Exception {
        call(200, "POST", "/api/events/title", "{\"bundleId\":\"brave-origin\",\"windowTitle\":\"%s\",\"timestamp\":\"%s\"}"
            .formatted(title, at(DAY, hour, minute).replace(":00Z", ":%02dZ".formatted(second))));
    }

    private int seconds(String domain) throws Exception {
        return ApiIntegrationTest.<List<Integer>>value(read(LOG), "$[?(@.domain == '" + domain + "')].seconds").stream().mapToInt(Integer::intValue).sum();
    }

    private void close(int hour, int minute) throws Exception {
        call(200, "POST", "/api/events/close", "{\"timestamp\":\"%s\"}".formatted(at(DAY, hour, minute)));
    }
}
