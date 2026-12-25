package com.abhinavgpt.server;

import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.repository.AppSessionRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;

import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

import static org.assertj.core.api.Assertions.assertThat;

/** Which client gets the time: threads, projects, words, exact times, and what is only suggested. */
class EvidenceIntegrationTest extends ApiIntegrationTest {

    private static final String REPORT = "/api/clients/report?from=2026-03-07&to=2026-03-07";
    private static final String LOG = "/api/clients/log?date=2026-03-07";
    private static final String T3 = "com.t3tools.T3Code";

    @Autowired private AppSessionRepository sessions;

    @BeforeEach
    void setUp() throws Exception {
        clear();
        billing(false);
        database.sql("DELETE FROM client_places").update();
    }

    @Test
    void aDedicatedProjectBelongsToOneClientAndItsPreviewSaysWhatThatTakes() throws Exception {
        open(T3, "website / Fix the footer", "t1", at(10, 0));
        open(T3, "website / Ask globex about it", "t2", at(10, 20));
        open(T3, "tools / website ideas", "t3", at(10, 30));
        openIn("foot", "zsh", "website: ~/lab/website/src", at(10, 40));
        close(at(11, 0));
        rule("Globex", "globex", null);
        String rule = "{\"client\":\"Acme\",\"keyword\":\"website\",\"scope\":\"project\"}";
        String preview = call(200, "POST", "/api/clients/rules/preview", "{\"from\":\"2026-03-07\",\"to\":\"2026-03-07\",\"dayStartHour\":0,\"rules\":[" + rule + "]}");
        assertThat(ApiIntegrationTest.<Integer>value(preview, "$[0].seconds")).isEqualTo(50 * 60);
        assertThat(ApiIntegrationTest.<Integer>value(preview, "$[0].movedSeconds")).isEqualTo(600);
        assertThat(ApiIntegrationTest.<List<String>>value(preview, "$[0].movedFrom")).containsExactly("Globex");
        call(200, "POST", "/api/clients/rules", "[" + rule + "]");
        assertThat(clients()).isEqualTo(Map.of("Acme", 50 * 60));
        assertThat(ApiIntegrationTest.<List<String>>value(read(LOG), "$[*].reason.kind")).containsExactly("project", "project", "project");
        assertThat(ApiIntegrationTest.<String>value(read("/api/clients/places?from=2026-03-07&to=2026-03-07"), "$[0].state")).isEqualTo("mapped");
    }

    @Test
    void aSharedProjectNeverBelongsToOneClientByItself() throws Exception {
        LocalDate day = LocalDate.now().minusDays(1);
        String range = "\"from\":\"%s\",\"to\":\"%s\"".formatted(day, day);
        String report = "/api/clients/report?from=%s&to=%s".formatted(day, day);
        open(T3, "agency / Acme report", null, on(day, 10, 0));
        open(T3, "agency / Globex report", null, on(day, 10, 30));
        open(T3, "agency / Weekly plan", null, on(day, 11, 0));
        close(on(day, 11, 20));
        rule("Acme", "acme", null);
        rule("Globex", "globex", null);
        assertThat(ApiIntegrationTest.<Object>value(read(report), "$.unmatched[0].place").toString()).isEqualTo("{name=agency, shared=true}");
        assertThat(read(report)).doesNotContain("suggestion");
        String rule = "[{\"client\":\"Acme\",\"keyword\":\"agency\",\"scope\":\"project\"}]";
        call(409, "POST", "/api/clients/rules", rule);
        String preview = call(200, "POST", "/api/clients/rules/preview", "{" + range + ",\"dayStartHour\":0,\"rules\":" + rule + "}");
        assertThat(ApiIntegrationTest.<List<String>>value(preview, "$[0].shared.clients")).containsExactlyInAnyOrder("Acme", "Globex");
        String before = call(200, "PUT", "/api/clients/places", "{\"name\":\"Agency\",\"shared\":false}");
        assertThat(ApiIntegrationTest.<Object>value(before, "$.shared")).isNull();
        call(200, "POST", "/api/clients/rules", rule);
        call(409, "PUT", "/api/clients/places", "{\"name\":\"agency\",\"shared\":true}");
        call(409, "POST", "/api/clients/rules", rule.replace("agency", "work"));
    }

    @Test
    void aProjectThatOneClientHadIsSuggestedUnlessTheOwnerCallsItShared() throws Exception {
        for (int day = 5; day < 8; day++) {
            open(T3, "storefront / Task " + (char) ('a' + day), null, on(day, 10, 0));
            close(on(day, 10, 20));
            if (day < 7) give("Acme", on(day, 10, 0), on(day, 10, 20));
        }
        assertThat(ApiIntegrationTest.<String>value(read(REPORT), "$.unmatched[0].suggestion.why")).isEqualTo("project storefront");
        call(200, "PUT", "/api/clients/places", "{\"name\":\"storefront\",\"shared\":true}");
        assertThat(ApiIntegrationTest.<List<String>>value(read(REPORT), "$.unmatched[*].suggestion.why")).doesNotContain("project storefront");
    }

    @Test
    void aThreadKeepsItsClientWhenItsTitleChanges() throws Exception {
        open(T3, "agency / New thread", "t1", at(10, 0));
        title(T3, "agency / Acme footer", "t1", at(10, 10));
        title(T3, "agency / Sticky footer", "t1", at(10, 20));
        title(T3, "agency / Sticky footer", "t2", at(10, 40));
        close(at(11, 0));
        assertThat(clients()).isEmpty();
        rule("Acme", "acme", null);
        assertThat(clients()).isEqualTo(Map.of("Acme", 40 * 60));
        assertThat(ApiIntegrationTest.<List<String>>value(read(LOG), "$[*].reason.kind")).containsExactly("thread", "rule", "thread");
        rule("Globex", "t1", "thread");
        assertThat(clients()).as("the word of the owner").isEqualTo(Map.of("Globex", 40 * 60));
        assertThat(ApiIntegrationTest.<String>value(read("/api/clients/rules"), "$[1].label")).isEqualTo("agency / Sticky footer");
        give("Hooli", at(10, 20), at(10, 30));
        assertThat(clients()).as("another topic for ten minutes").isEqualTo(Map.of("Globex", 30 * 60, "Hooli", 600));
        assertThat(ApiIntegrationTest.<List<String>>value(read(LOG), "$[*].threadId")).containsExactly("t1", "t1", "t1", "t1", "t2");
    }

    @Test
    void aThreadWithTheNamesOfTwoClientsIsNotGuessed() throws Exception {
        open(T3, "agency / Acme footer", "t1", at(10, 0));
        title(T3, "agency / Globex header", "t1", at(10, 10));
        title(T3, "agency / Colors", "t1", at(10, 20));
        close(at(10, 30));
        rule("Acme", "acme", null);
        rule("Globex", "globex", null);
        assertThat(clients()).isEqualTo(Map.of("Acme", 600, "Globex", 600));
    }

    @Test
    void aWordWithOneWrongLetterIsOnlySuggested() throws Exception {
        open(T3, "agency / Umbrela podcast", null, at(10, 0));
        openIn("foot", "zsh", "umbrela: ~/lab/umbrela", at(10, 30));
        close(at(10, 40));
        rule("Umbrella", "umbrella", null);
        assertThat(clients()).isEmpty();
        assertThat(ApiIntegrationTest.<Object>value(read(REPORT), "$.unmatched[0].suggestion").toString())
            .isEqualTo("{client=Umbrella, project=null, why=almost “umbrella”, days=0, seconds=0}");
        assertThat(ApiIntegrationTest.<List<String>>value(read(REPORT), "$.unmatched[*].suggestion.why")).containsExactly("almost “umbrella”", "almost “umbrella”");
    }

    @Test
    void rulesOfTwoClientsThatMatchEquallyWellGiveTheTimeToNobody() throws Exception {
        open("editor", "Umbra and Hooli", null, at(10, 0));
        close(at(10, 30));
        rule("Umbra", "umbra", null);
        String preview = call(200, "POST", "/api/clients/rules/preview",
            "{\"from\":\"2026-03-07\",\"to\":\"2026-03-07\",\"dayStartHour\":0,\"rules\":[{\"client\":\"Hooli\",\"keyword\":\"hooli\"}]}");
        assertThat(ApiIntegrationTest.<Integer>value(preview, "$[0].lostSeconds")).isEqualTo(1800);
        assertThat(ApiIntegrationTest.<Integer>value(preview, "$[0].tie.seconds")).isEqualTo(1800);
        assertThat(ApiIntegrationTest.<String>value(preview, "$[0].tie.rules[0].keyword")).isEqualTo("umbra");
        rule("Hooli", "hooli", null);
        assertThat(clients()).isEmpty();
        for (String path : List.of(REPORT, LOG)) {
            assertThat(ApiIntegrationTest.<List<String>>value(read(path), "$..choices[*].client")).containsExactlyInAnyOrder("Umbra", "Hooli");
        }
    }

    @Test
    void aSingleRemoteActionIsAPointUntilItBecomesARange() throws Exception {
        idle(at(10, 0), at(10, 30));
        open("t3code-remote", "agency / Acme footer", "t1", at(10, 30));
        close(at(10, 30));
        idle(at(10, 30), at(11, 0));
        rule("Acme", "acme", null);
        assertThat(ApiIntegrationTest.<Integer>value(read(REPORT), "$.totalSeconds")).isZero();
        List<Map<String, Object>> points = value(read(LOG), "$[?(@.point == true)]");
        assertThat(points).hasSize(1);
        assertThat(points.getFirst()).containsEntry("seconds", 0).containsEntry("client", "Acme").containsEntry("detail", "agency / Acme footer")
            .containsEntry("from", at(10, 30)).containsEntry("to", at(10, 30));
        String undo = call(200, "POST", "/api/clients/entries", "{\"title\":\"Footer\",\"client\":\"Acme\",\"from\":\"%s\",\"to\":\"%s\"}".formatted(at(10, 25), at(10, 40)));
        assertThat(ApiIntegrationTest.<List<Integer>>value(read(LOG), "$[*].seconds")).containsExactly(25 * 60, 15 * 60, 20 * 60);
        call(204, "POST", "/api/clients/entries/undo", undo);
        assertThat(ApiIntegrationTest.<List<Object>>value(read(LOG), "$[?(@.point == true)]")).hasSize(1);
    }

    @Test
    void aRangeCanLeaveTheWorkOfOthersApart() throws Exception {
        open("editor", "notes", null, at(10, 0));
        open(T3, "reader / Fonts", "t1", at(10, 20));
        open("editor", "notes", null, at(10, 30));
        close(at(11, 0));
        rule("Internal", "reader", "project");
        String range = "{\"from\":\"%s\",\"to\":\"%s\",\"client\":\"Acme\"}".formatted(at(10, 0), at(11, 0));
        String preview = call(200, "POST", "/api/clients/blocks/preview", range);
        assertThat(ApiIntegrationTest.<Integer>value(preview, "$.seconds")).isEqualTo(3600);
        assertThat(ApiIntegrationTest.<List<Integer>>value(preview, "$.conflicts[*].seconds")).containsExactly(600);
        assertThat(ApiIntegrationTest.<String>value(preview, "$.conflicts[0].client")).isEqualTo("Internal");
        assertThat(ApiIntegrationTest.<String>value(preview, "$.conflicts[0].reason.kind")).isEqualTo("project");
        String parts = preview.substring(preview.indexOf("\"apart\":") + 8, preview.length() - 1);
        String undo = call(200, "PUT", "/api/clients/blocks", parts);
        assertThat(clients()).isEqualTo(Map.of("Acme", 3000, "Internal", 600));
        assertThat(undo).isEqualTo("[]");
    }

    @Test
    void twoAddressesWithOneTitleKeepTheirOwnClients() throws Exception {
        rule("Acme", "acme", null);
        rule("Globex", "globex", null);
        rule("Hooli", "hooli.test/plan", null);
        rule("Umbra", "umbra.test/plan", null);
        int minute = 0;
        call(200, "POST", "/api/events", event("Brave Browser", "Editor", null, null, minute(0)).replace("\"bundleId\":\"Brave Browser", "\"bundleId\":\"brave-browser"));
        for (String path : List.of("acme", "globex", "open", "hooli.test/plan-umbra.test/plan")) {
            call(200, "POST", "/api/events/browser", "{\"domain\":\"cms.test\",\"title\":\"Editor\",\"url\":\"https://cms.test/%s\",\"browser\":\"brave\",\"timestamp\":\"%s\"}"
                .formatted(path, minute(minute)));
            minute += 10;
        }
        close(minute(minute));
        List<Map<String, Object>> rows = value(read(LOG), "$");
        assertThat(rows.stream().map(row -> row.get("client")).toList()).containsExactly("Acme", "Globex", null, null);
        assertThat(ApiIntegrationTest.<List<Object>>value(read(LOG), "$[*].choices")).hasSize(1);
        Map<String, Integer> sums = rows.stream().filter(row -> row.get("client") != null)
            .collect(Collectors.toMap(row -> (String) row.get("client"), row -> (Integer) row.get("seconds"), Integer::sum));
        assertThat(clients()).isEqualTo(sums).isEqualTo(Map.of("Acme", 600, "Globex", 600));
    }

    @Test
    void whatIsRecordedNowBeganWithTheClientThatItHasNow() throws Exception {
        rule("Acme", "acme", null);
        rule("Globex", "globex", null);
        Instant start = Instant.now().minusSeconds(600).truncatedTo(java.time.temporal.ChronoUnit.SECONDS);
        call(200, "POST", "/api/events", event("Brave Browser", "Editor", null, null, start.toString()).replace("\"bundleId\":\"Brave Browser", "\"bundleId\":\"brave-browser"));
        for (String path : List.of("acme", "globex")) {
            call(200, "POST", "/api/events/browser", "{\"domain\":\"cms.test\",\"title\":\"Editor\",\"url\":\"https://cms.test/%s\",\"browser\":\"brave\",\"timestamp\":\"%s\"}"
                .formatted(path, start.plusSeconds(path.equals("acme") ? 0 : 300)));
        }
        String now = read("/api/clients/current");
        assertThat(ApiIntegrationTest.<String>value(now, "$.client")).isEqualTo("Globex");
        assertThat(ApiIntegrationTest.<String>value(now, "$.since")).isEqualTo(start.plusSeconds(300).toString());
        close(Instant.now().toString());
    }

    @Test
    void inASharedFolderTheTitleSuggestsTheClient() throws Exception {
        for (int day = 4; day < 7; day++) {
            openIn("foot", "podcast questions", "agency: ~/lab/agency", on(day, 10, 0));
            openIn("foot", "launch numbers", "agency: ~/lab/agency", on(day, 11, 0));
            openIn("foot", "~/lab/agency", "agency: ~/lab/agency", on(day, 12, 0));
            close(on(day, 12, 30));
            if (day == 6) continue;
            give("Acme", on(day, 10, 0), on(day, 11, 0));
            give("Globex", on(day, 11, 0), on(day, 12, 0));
        }
        String report = read("/api/clients/report?from=2026-03-06&to=2026-03-06");
        assertThat(suggestions(report)).isEqualTo(Map.of("podcast questions", "Acme: title podcast questions", "launch numbers", "Globex: title launch numbers"));
        call(200, "PUT", "/api/clients/places", "{\"name\":\"agency\",\"shared\":false}");
        assertThat(suggestions(read("/api/clients/report?from=2026-03-06&to=2026-03-06"))).isEmpty();
    }

    private static Map<String, String> suggestions(String report) {
        return ApiIntegrationTest.<List<Map<String, Object>>>value(report, "$.unmatched[?(@.suggestion)]").stream().collect(Collectors.toMap(row -> (String) row.get("detail"),
            row -> ((Map<?, ?>) row.get("suggestion")).get("client") + ": " + ((Map<?, ?>) row.get("suggestion")).get("why")));
    }

    @Test
    void thePreviewShowsTheConflictThatSavingRefuses() throws Exception {
        openIn("foot", "zsh", "website: ~/lab/website", at(10, 0));
        close(at(10, 30));
        rule("Globex", "website", null);
        for (String scope : List.of("project", "thread")) {
            String rule = "{\"client\":\"Acme\",\"keyword\":\"website\",\"scope\":\"" + scope + "\"}";
            assertThat(ApiIntegrationTest.<String>value(preview(rule, "null"), "$[0].conflict.client")).isEqualTo("Globex");
            call(409, "POST", "/api/clients/rules", "[" + rule + "]");
        }
        String same = "{\"client\":\"Globex\",\"keyword\":\"website\",\"scope\":\"project\"}";
        assertThat(preview(same, "null")).doesNotContain("conflict").contains("\"seconds\":0", "\"matchedSeconds\":1800");
        call(200, "POST", "/api/clients/rules", "[" + same + "]");
        String words = "{\"client\":\"Acme\",\"keyword\":\"website\"}";
        assertThat(preview(words, "null")).as("saving replaces the rule").doesNotContain("conflict").contains("\"movedSeconds\":1800");
        rule("Acme", "acme", null);
        int id = value(read("/api/clients/rules"), "$[0].id");
        assertThat(ApiIntegrationTest.<String>value(preview(words, "" + id), "$[0].conflict.client")).isEqualTo("Globex");
        call(409, "PUT", "/api/clients/rules/" + id, words);
    }

    private String preview(String rule, String replaces) throws Exception {
        return call(200, "POST", "/api/clients/rules/preview",
            "{\"from\":\"2026-03-07\",\"to\":\"2026-03-07\",\"dayStartHour\":0,\"rules\":[" + rule + "],\"replaces\":" + replaces + "}");
    }

    @Test
    void theNextRemoteActionMakesTimeOfAPoint() throws Exception {
        idle(at(10, 0), at(10, 30));
        for (int i = 0; i < 2; i++) {
            open("t3code-remote", "agency / Colors", "t1", at(10, 30));
            closeRemote(at(10, 30));
        }
        assertThat(ApiIntegrationTest.<List<Object>>value(read(LOG), "$[?(@.point == true)]")).as("the same events sent twice").hasSize(1);
        for (int i = 0; i < 2; i++) {
            open("t3code-remote", "agency / Colors", "t1", at(10, 30));
            closeRemote(at(10, 38));
        }
        idle(at(10, 38), at(11, 0));
        assertThat(ApiIntegrationTest.<Integer>value(read(REPORT), "$.totalSeconds")).isEqualTo(480);
        assertThat(ApiIntegrationTest.<List<Object>>value(read(LOG), "$[?(@.point == true)]")).isEmpty();
    }

    private void closeRemote(String time) throws Exception {
        call(200, "POST", "/api/events/close", "{\"timestamp\":\"%s\",\"bundleId\":\"t3code-remote\",\"sessionStartedAt\":\"%s\"}".formatted(time, at(10, 30)));
    }

    private record Part(String app, String title, String thread, int from, int to, String truth) {}

    /** One invented day with its truth. A client that is not the true one is worse than none. */
    @Test
    void aReplayedDayHasNoWrongAndNoDoubleMinutes() throws Exception {
        List<Part> day = List.of(
            new Part(T3, "agency / New thread", "replay1", 0, 5, "Umbrella"),
            new Part(T3, "agency / Umbrella podcast", "replay1", 5, 25, "Umbrella"),
            new Part(T3, "agency / Podcast questions", "replay1", 25, 45, "Umbrella"),
            new Part(T3, "agency / Umbrela numbers", "replay2", 45, 60, "Umbrella"),
            new Part(T3, "reader / Faster fonts", "replay3", 60, 80, "Internal"),
            new Part("editor", "Umbra and Hooli", null, 80, 90, "Hooli"),
            new Part("t3code-remote", "agency / Hooli launch", "replay4", 100, 110, "Hooli"),
            new Part("editor", "invoice.txt", null, 110, 120, "Umbra"));
        rule("Umbrella", "umbrella", null);
        rule("Umbra", "umbra", null);
        rule("Hooli", "hooli", null);
        rule("Internal", "reader", "project");
        for (Part part : day) {
            open(part.app(), part.title(), part.thread(), minute(part.from()));
            close(minute(part.to()));
        }
        AppSession tail = sessions.findByStartedAtBetween(Instant.parse(minute(100)), Instant.parse(minute(101))).getFirst();
        tail.setEndedAt(Instant.parse(minute(115)));
        sessions.save(tail);
        String log = read(LOG);
        List<Map<String, Object>> rows = value(log, "$");
        long wrong = 0;
        long open = 0;
        long suggested = 0;
        for (Map<String, Object> row : rows) {
            Instant from = Instant.parse((String) row.get("from"));
            String truth = day.stream().filter(part -> !Instant.parse(minute(part.from())).isAfter(from) && Instant.parse(minute(part.to())).isAfter(from))
                .findFirst().orElseThrow().truth();
            int seconds = (int) row.get("seconds");
            if (row.get("client") == null) open += seconds;
            else if (!row.get("client").equals(truth)) wrong += seconds;
            if (row.get("suggestion") instanceof Map<?, ?> suggestion) {
                suggested += seconds;
                assertThat(suggestion.get("client")).isEqualTo(truth);
            }
        }
        long total = ApiIntegrationTest.<Integer>value(read(REPORT), "$.totalSeconds");
        long union = 110 * 60;
        assertThat(Map.of("wrong", wrong / 60, "unassigned", open / 60, "suggested", suggested / 60, "double", (total - union) / 60))
            .isEqualTo(Map.of("wrong", 0L, "unassigned", 35L, "suggested", 15L, "double", 0L));
    }

    private Map<String, Integer> clients() throws Exception {
        List<Map<String, Object>> rows = value(read(REPORT), "$.clients");
        return rows.stream().collect(Collectors.toMap(row -> (String) row.get("client"), row -> (Integer) row.get("seconds")));
    }

    @Test
    void aWordRuleNeverReplacesTheProjectRuleOfAnotherClient() throws Exception {
        rule("Acme", "website", "project");
        String word = "{\"client\":\"Globex\",\"keyword\":\"Website\"}";
        assertThat(ApiIntegrationTest.<String>value(call(200, "POST", "/api/clients/rules/preview",
            "{\"from\":\"2026-03-07\",\"to\":\"2026-03-07\",\"dayStartHour\":0,\"rules\":[" + word + "]}"), "$[0].conflict.client")).isEqualTo("Acme");
        assertThat(call(409, "POST", "/api/clients/rules", "[" + word + "]")).contains("already counts for Acme");
        call(200, "POST", "/api/clients/rules", "[" + word.replace("Globex", "Acme") + "]");
        assertThat(ApiIntegrationTest.<List<String>>value(read("/api/clients/rules"), "$[*].client")).containsExactly("Acme");
    }

    private void rule(String client, String keyword, String scope) throws Exception {
        call(200, "POST", "/api/clients/rules", "[{\"client\":\"%s\",\"keyword\":\"%s\",\"scope\":%s}]".formatted(client, keyword, quoted(scope)));
    }

    private void give(String client, String from, String to) throws Exception {
        call(200, "PUT", "/api/clients/blocks", "[{\"from\":\"%s\",\"to\":\"%s\",\"client\":\"%s\"}]".formatted(from, to, client));
    }

    private void open(String app, String title, String thread, String time) throws Exception {
        call(200, "POST", "/api/events", event(app, title, null, thread, time));
    }

    private void openIn(String app, String title, String context, String time) throws Exception {
        call(200, "POST", "/api/events", event(app, title, context, null, time));
    }

    private void title(String app, String title, String thread, String time) throws Exception {
        call(200, "POST", "/api/events/title", event(app, title, null, thread, time));
    }

    private static String event(String app, String title, String context, String thread, String time) {
        return "{\"appName\":\"%s\",\"bundleId\":\"%s\",\"windowTitle\":\"%s\",\"enrichedContext\":%s,\"threadId\":%s,\"timestamp\":\"%s\"}"
            .formatted(app, app, title, quoted(context), quoted(thread), time);
    }

    private static String quoted(String text) {
        return text == null ? "null" : "\"" + text + "\"";
    }

    private void close(String time) throws Exception {
        call(200, "POST", "/api/events/close", "{\"timestamp\":\"%s\"}".formatted(time));
    }

    private void idle(String from, String to) throws Exception {
        call(200, "POST", "/api/events/idle", "{\"startedAt\":\"%s\",\"endedAt\":\"%s\"}".formatted(from, to));
    }

    private static String minute(int minutes) {
        return Instant.parse(at(10, 0)).plus(Duration.ofMinutes(minutes)).toString();
    }

    private static String at(int hour, int minute) {
        return on(7, hour, minute);
    }

    private static String on(int day, int hour, int minute) {
        return on(LocalDate.of(2026, 3, day), hour, minute);
    }

    private static String on(LocalDate day, int hour, int minute) {
        return day.atTime(LocalTime.of(hour, minute)).atZone(ZoneId.systemDefault()).toInstant().toString();
    }
}
