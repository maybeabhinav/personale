package com.abhinavgpt.server;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/** If the rules work, which one wins, and when a new one is offered. */
class ClientRuleUseIntegrationTest extends ApiIntegrationTest {

    private static final LocalDate TODAY = LocalDate.now();

    @BeforeEach
    void setUp() throws Exception {
        clear();
        database.sql("DELETE FROM client_places").update();
        database.sql("DELETE FROM rule_refusals").update();
    }

    @Test
    void eachRuleShowsItsTimeItsLastMatchAndItsConflicts() throws Exception {
        work(2, 10, "editor", "Acme deck", null);
        work(40, 10, "editor", "Globex deck", null);
        work(3, 10, "editor", "Umbra and Hooli", null);
        work(4, 10, "editor", "Acme by hand", null);
        give("Initech", 4, 10);
        for (String name : List.of("Acme", "Globex", "Umbra", "Hooli", "Vandelay")) rule(name, name.toLowerCase(), null);
        String use = read("/api/clients/rules/use?today=" + TODAY);
        assertThat(ApiIntegrationTest.<String>value(use, "$[0].client")).isEqualTo("Acme");
        assertThat(row(use, "Acme")).containsEntry("seconds", 1800).containsEntry("lastMatch", day(2)).containsEntry("stale", false).doesNotContainKey("tie");
        assertThat(row(use, "Globex")).containsEntry("seconds", 0).containsEntry("lastMatch", day(40)).containsEntry("stale", false);
        assertThat(row(use, "Vandelay")).containsEntry("lastMatch", null).containsEntry("stale", true);
        assertThat(row(use, "Umbra")).containsEntry("stale", false);
        assertThat(ApiIntegrationTest.<List<String>>value(use, "$[?(@.client == 'Umbra')].tie.rules[*].client")).containsExactly("Hooli");
        assertThat(ApiIntegrationTest.<List<Integer>>value(use, "$[?(@.client == 'Umbra')].tie.seconds")).containsExactly(1800);
    }

    @Test
    void aConflictCountsTheSameDaysAsTheTimeAndAHandAssignmentIsNoMatch() throws Exception {
        work(3, 10, "editor", "Umbra and Hooli", null);
        work(40, 10, "editor", "Umbra and Hooli", null);
        work(5, 10, "editor", "Globex by hand", null);
        give("Initech", 5, 10);
        work(45, 10, "editor", "Globex deck", null);
        work(50, 10, "editor", "Acme1 and Zorin", null);
        for (String name : List.of("Acme1", "Zorin", "Globex", "Umbra", "Hooli")) rule(name, name.toLowerCase(), null);
        String use = read("/api/clients/rules/use?today=" + TODAY);
        assertThat(ApiIntegrationTest.<List<Integer>>value(use, "$[?(@.client == 'Umbra')].tie.seconds")).containsExactly(1800);
        assertThat(row(use, "Globex")).containsEntry("lastMatch", day(45)).containsEntry("stale", false);
        assertThat(row(use, "Zorin")).containsEntry("seconds", 0).containsEntry("stale", false).doesNotContainKey("tie");
    }

    @Test
    void theExplanationNamesTheRealReason() throws Exception {
        rule("Acme", "acme", null);
        rule("Globex", "telegram", null);
        assertThat(test("TelegramDesktop Acme")).containsEntry("client", "Acme").containsEntry("why", "“acme” matches a whole word. That wins against a part of a word.");
        rule("Globex", "website", "project");
        rule("Hooli", "hooli/website", "project");
        assertThat(test("~/lab/hooli/website")).containsEntry("client", "Hooli").containsEntry("why", "The rule for all of “hooli/website” names the longest part of the path.");
    }

    @Test
    void aWholeAppRuleOfAnEarlierVersionGivesWayToWordsAndNeverClientWorkDoesNot() throws Exception {
        work(1, 10, "slack", "globex-api review", null);
        work(1, 11, "slack", "notes", null);
        rule("Globex", "globex-api", null);
        database.sql("INSERT INTO client_rules (client, project, keyword, app, scope, label) VALUES ('Internal', NULL, 'slack', 'slack', NULL, NULL)").update();
        assertThat(secondsOf("Globex")).isEqualTo(1800);
        assertThat(secondsOf("Internal")).isEqualTo(1800);
        assertThat(testInSlack()).containsEntry("client", "Globex").containsEntry("why", "“globex-api” is the longest match.");

        String wholeApp = "{\"client\":\"Internal\",\"keyword\":\"slack\",\"app\":\"slack\"}";
        String never = "{\"client\":\"Internal\",\"keyword\":\"slack\",\"app\":\"slack\",\"scope\":\"never\"}";
        assertThat(preview(wholeApp)).containsEntry("matchedSeconds", 1800).containsEntry("movedSeconds", 0);
        assertThat(preview(never)).containsEntry("matchedSeconds", 3600).containsEntry("movedSeconds", 1800).containsEntry("movedFrom", List.of("Globex"));
        String saved = call(200, "POST", "/api/clients/rules", "[" + never + "]");
        assertThat(ApiIntegrationTest.<List<String>>value(saved, "$[?(@.client == 'Internal')].scope")).containsExactly("never");
        assertThat(secondsOf("Globex")).isZero();
        assertThat(secondsOf("Internal")).isEqualTo(3600);
        assertThat(testInSlack()).containsEntry("client", "Internal").containsEntry("why", "All of “slack” is not client work.");
        assertThat(ApiIntegrationTest.<List<String>>value(read("/api/clients/log?date=" + day(1)), "$[*].reason.kind")).containsOnly("never");

        call(200, "POST", "/api/clients/rules", "[" + wholeApp + "]");
        assertThat(secondsOf("Globex")).as("after undo").isEqualTo(1800);
        call(400, "POST", "/api/clients/rules", "[" + never.replace("Internal", "Acme") + "]");
        call(400, "POST", "/api/clients/rules", "[" + never.replace("\"app\":\"slack\",", "") + "]");
    }

    @Test
    void aFallbackRuleGetsOnlyTheTimeThatNoClientHas() throws Exception {
        work(1, 9, "editor", "my-agency / planning", null);
        work(1, 10, "editor", "my-agency / globex review", null);
        work(1, 11, "editor", "my-agency / globexx review", null);
        rule("Globex", "globex", null);
        String fallback = "{\"client\":\"Agency\",\"keyword\":\"my-agency\",\"scope\":\"fallback\"}";
        assertThat(preview(fallback)).containsEntry("seconds", 1800).containsEntry("movedSeconds", 0).containsEntry("lostSeconds", 0).doesNotContainKey("tie");
        rule("Agency", "my-agency", "fallback");
        assertThat(secondsOf("Agency")).isEqualTo(1800);
        assertThat(secondsOf("Globex")).isEqualTo(1800);
        assertThat(ApiIntegrationTest.<List<String>>value(read("/api/clients/log?date=" + day(1)), "$[?(@.client == 'Agency')].reason.kind")).containsOnly("fallback");
        assertThat(test("my-agency / planning")).containsEntry("client", "Agency").containsEntry("why", "“my-agency” matches, and nothing names a client.");
        assertThat(test("my-agency / globex")).containsEntry("client", "Globex").containsEntry("why", "“globex” names a client. That wins against a rule for the rest.");
        int id = ApiIntegrationTest.<List<Integer>>value(read("/api/clients/rules"), "$[?(@.client == 'Agency')].id").getFirst();
        assertThat(call(200, "PUT", "/api/clients/rules/" + id, "{\"client\":\"Studio\",\"keyword\":\"my-agency\"}")).contains("\"scope\":\"fallback\"");
    }

    @Test
    void aChangedRuleTakesOrLosesTheMark() throws Exception {
        String never = "{\"client\":\"Internal\",\"keyword\":\"slack\",\"app\":\"slack\",\"scope\":\"never\"}";
        int id = value(call(200, "POST", "/api/clients/rules", "[" + never + "]"), "$[0].id");
        String acme = "{\"client\":\"Acme\",\"keyword\":\"slack\",\"app\":\"slack\"}";
        assertThat(call(200, "PUT", "/api/clients/rules/" + id, acme)).contains("\"client\":\"Acme\"", "\"app\":\"slack\"").doesNotContain("scope");
        assertThat(call(200, "PUT", "/api/clients/rules/" + id, never)).contains("\"app\":\"slack\"", "\"scope\":\"never\"");
    }

    @Test
    void theTestOfATextUsesTheMatcherOfTheReports() throws Exception {
        work(1, 10, "foot", "zsh", "acme-shop: ~/lab/acme-shop");
        rule("Acme", "acme", null);
        rule("Globex", "acme-shop", "project");
        rule("Hooli", "hooli", null);
        rule("Umbra", "umbra", null);
        rule("Initech", "docs.initech.test", null);
        assertThat(test("Acme deck")).containsEntry("as", "title").containsEntry("client", "Acme").containsEntry("why", "“acme” is the only rule that matches.");
        for (String text : List.of("~/lab/acme-shop/api", "acme-shop", "acme-shop / Fix the footer")) {
            assertThat(test(text)).as(text).containsEntry("client", "Globex").containsEntry("why", "The rule for all of “acme-shop” wins against words.");
        }
        assertThat(test("https://docs.initech.test/start?x=1")).containsEntry("as", "address").containsEntry("client", "Initech");
        assertThat(test("Umbra and Hooli")).containsEntry("client", null).containsEntry("why", "Rules of 2 clients match, so nobody gets the time.");
        assertThat(test("holiday")).containsEntry("client", null).containsEntry("why", "No rule matches.");
        call(400, "GET", "/api/clients/rules/test?text= ", "");
    }

    @Test
    void theSameWorkByHandOnThreeDaysOffersARule() throws Exception {
        for (int ago = 3; ago > 0; ago--) {
            work(ago, 10, "foot", "zsh", "footer: ~/lab/footer");
            String offer = give("Acme", ago, 10);
            assertThat(offer).isEqualTo(ago > 1 ? "null" : "{\"days\":3,\"seconds\":5400,\"why\":\"repo footer\",\"rule\":{\"client\":\"Acme\",\"project\":null,"
                + "\"keyword\":\"footer\",\"app\":null,\"scope\":\"project\"}}");
        }
        String refusal = "{\"client\":\"Acme\",\"keyword\":\"Footer\",\"scope\":\"project\",\"refused\":%s}";
        call(204, "PUT", "/api/clients/rules/offer/refused", refusal.formatted(true));
        assertThat(give("Acme", 1, 10)).isEqualTo("null");
        call(204, "PUT", "/api/clients/rules/offer/refused", refusal.formatted(false));
        assertThat(give("Acme", 1, 10)).contains("footer");
        work(5, 10, "foot", "zsh", "footer: ~/lab/footer");
        give("Globex", 5, 10);
        assertThat(give("Acme", 1, 10)).as("the work of two clients").isEqualTo("null");
    }

    @Test
    void aRuleThatTakesTimeFromAnotherClientOrThatATimerCausedIsNotOffered() throws Exception {
        rule("Globex", "globex", null);
        for (int ago = 3; ago > 0; ago--) work(ago, 10, "editor", "Sprint plan", null);
        for (int ago = 3; ago > 1; ago--) give("Acme", ago, 10);
        assertThat(give("Acme", 1, 10)).contains("title Sprint plan");
        work(6, 10, "editor", "Globex: sprint plan", null);
        assertThat(give("Acme", 1, 10)).as("the rule would take it").isEqualTo("null");
        database.sql("DELETE FROM app_sessions WHERE window_title LIKE 'Globex%'").update();
        call(204, "PUT", "/api/categories/assignments", "[{\"kind\":\"app\",\"name\":\"editor\",\"category\":\"Code\"}]");
        assertThat(give("Acme", 1, 10)).contains("title Sprint plan");
        database.sql("INSERT INTO pomodoro_sessions (id, goal, started_at, target_seconds, status) VALUES (-5, 'x', now(), 60, 'completed')").update();
        database.sql("INSERT INTO pomodoro_given SELECT -5, started_at, ended_at FROM client_blocks ORDER BY started_at LIMIT 1").update();
        assertThat(give("Acme", 1, 10)).as("one day came from a focus session").isEqualTo("null");
    }

    @Test
    void theSetupGetsNamesFromFoldersRepositoriesAndProjects() throws Exception {
        work(1, 10, "foot", "zsh", "website: ~/clients/acme/website");
        work(2, 10, "foot", "zsh", "~/clients/acme/notes");
        work(1, 11, "foot", "zsh", "globex-api: ~/code/globex-api");
        work(2, 11, "com.t3tools.T3Code", "storefront / Fix the footer", null);
        work(1, 12, "foot", "zsh", "~/code");
        work(1, 13, "foot", "zsh", "hooli: ~/code/hooli");
        rule("Hooli", "hooli", null);
        String names = read("/api/clients/names/suggestions?from=%s&to=%s".formatted(day(30), TODAY));
        assertThat(ApiIntegrationTest.<List<String>>value(names, "$[*].name")).containsExactlyInAnyOrder("acme", "globex-api", "storefront").startsWith("acme");
        assertThat(ApiIntegrationTest.<Map<String, Object>>value(names, "$[0]")).containsEntry("why", "folder ~/clients/acme").containsEntry("days", 2).containsEntry("seconds", 3600);
    }

    private static Map<String, Object> row(String json, String client) {
        return ApiIntegrationTest.<List<Map<String, Object>>>value(json, "$[?(@.client == '" + client + "')]").getFirst();
    }

    private int secondsOf(String client) throws Exception {
        return (int) row(read("/api/clients/rules/use?today=" + TODAY), client).get("seconds");
    }

    private Map<String, Object> preview(String rule) throws Exception {
        return value(call(200, "POST", "/api/clients/rules/preview", "{\"from\":\"%s\",\"to\":\"%s\",\"dayStartHour\":0,\"rules\":[%s]}".formatted(day(5), TODAY, rule)), "$[0]");
    }

    private Map<String, Object> testInSlack() throws Exception {
        return value(read("/api/clients/rules/test?app=slack&text=globex-api review"), "$");
    }

    private Map<String, Object> test(String text) throws Exception {
        return value(read("/api/clients/rules/test?text=" + text), "$");
    }

    private static String day(int ago) {
        return TODAY.minusDays(ago).toString();
    }

    private void rule(String client, String keyword, String scope) throws Exception {
        call(200, "POST", "/api/clients/rules", "[{\"client\":\"%s\",\"keyword\":\"%s\",\"scope\":%s}]".formatted(client, keyword, scope == null ? null : "\"" + scope + "\""));
    }

    private void work(int ago, int hour, String app, String title, String context) throws Exception {
        call(200, "POST", "/api/events", "{\"appName\":\"%s\",\"bundleId\":\"%s\",\"windowTitle\":\"%s\",\"enrichedContext\":%s,\"timestamp\":\"%s\"}"
            .formatted(app, app, title, context == null ? null : "\"" + context + "\"", at(day(ago), hour, 0)));
        call(200, "POST", "/api/events/close", "{\"timestamp\":\"%s\"}".formatted(at(day(ago), hour, 30)));
    }

    private String give(String client, int ago, int hour) throws Exception {
        String block = "[{\"from\":\"%s\",\"to\":\"%s\",\"client\":\"%s\"}]".formatted(at(day(ago), hour, 0), at(day(ago), hour, 30), client);
        call(200, "PUT", "/api/clients/blocks", block);
        return call(200, "POST", "/api/clients/rules/offer", "{\"dayStartHour\":0,\"blocks\":" + block + "}");
    }
}
