package com.abhinavgpt.server;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

class EntryBreakIntegrationTest extends ApiIntegrationTest {

    private static final String LOG = "/api/clients/log?date=2026-03-07";
    private static final String ENTRY = "{\"title\":\"Call\",\"from\":\"%s\",\"to\":\"%s\",\"fillGaps\":true}";

    @BeforeEach
    void recordWorkBetweenTwoBreaks() throws Exception {
        clear();
        call(200, "POST", "/api/events", "{\"appName\":\"editor\",\"bundleId\":\"editor\",\"windowTitle\":\"x\",\"timestamp\":\"" + time(10, 0) + "\"}");
        call(200, "POST", "/api/events/close", "{\"timestamp\":\"" + time(11, 0) + "\"}");
        away(9, 0, 10, 0);
        away(11, 0, 12, 0);
    }

    private static String time(int hour, int minute) {
        return at("2026-03-07", hour, minute);
    }

    private void away(int fromHour, int fromMinute, int toHour, int toMinute) throws Exception {
        call(200, "POST", "/api/events/idle", "{\"startedAt\":\"%s\",\"endedAt\":\"%s\"}".formatted(time(fromHour, fromMinute), time(toHour, toMinute)));
    }

    private String log() throws Exception {
        return read(LOG).replaceAll("\"breakId\":\\d+", "");
    }

    private void expectBreaks(String... ranges) throws Exception {
        String log = read(LOG);
        List<String> from = value(log, "$[?(@.away == true)].from");
        List<String> to = value(log, "$[?(@.away == true)].to");
        assertThat(from).hasSize(ranges.length / 2);
        for (int at = 0; at < from.size(); at++) assertThat(List.of(from.get(at), to.get(at))).containsExactly(ranges[2 * at], ranges[2 * at + 1]);
    }

    @Test
    void anEntryCutsABreakOnlyWhereItIsInserted() throws Exception {
        String before = log();
        call(200, "POST", "/api/clients/exclusions", "{\"from\":\"%s\",\"to\":\"%s\"}".formatted(time(10, 0), time(10, 30)));
        database.sql("UPDATE exclusions SET started_at = ?::timestamptz").param(time(9, 30)).update();
        String undo = call(200, "POST", "/api/clients/entries", ENTRY.formatted(time(9, 10), time(10, 20)));
        expectBreaks(time(9, 0), time(9, 10), time(9, 30), time(10, 0), time(11, 0), time(12, 0));
        call(204, "POST", "/api/clients/entries/undo", undo);
        database.sql("UPDATE exclusions SET started_at = ?::timestamptz").param(time(10, 0)).update();
        call(204, "DELETE", "/api/clients/exclusions/" + ApiIntegrationTest.<List<Integer>>value(read(LOG), "$[?(@.excluded)].exclusionId").getFirst(), "");
        assertThat(log()).isEqualTo(before);
    }

    @Test
    void addedTimeThatGoesGivesTheBreakBack() throws Exception {
        String before = log();
        int id = value(call(200, "POST", "/api/clients/entries", ENTRY.formatted(time(11, 10), time(12, 30))), "$.ids[0]");
        String path = "/api/clients/entries/" + id;
        String added = log();
        expectBreaks(time(9, 0), time(10, 0), time(11, 0), time(11, 10));

        String shorter = call(200, "PUT", path, ENTRY.formatted(time(11, 10), time(11, 30)));
        expectBreaks(time(9, 0), time(10, 0), time(11, 0), time(11, 10), time(11, 30), time(12, 0));
        call(204, "POST", "/api/clients/entries/undo", shorter);
        assertThat(log()).isEqualTo(added);
        String moved = call(200, "PUT", path, ENTRY.formatted(time(9, 20), time(9, 40)));
        expectBreaks(time(9, 0), time(9, 20), time(9, 40), time(10, 0), time(11, 0), time(12, 0));
        call(204, "POST", "/api/clients/entries/undo", moved);
        assertThat(log()).isEqualTo(added);
        String renamed = call(200, "PUT", path, ENTRY.formatted(time(11, 10), time(12, 30)).replace("Call", "Visit"));
        call(204, "POST", "/api/clients/entries/undo", renamed);
        assertThat(log()).isEqualTo(added);

        String deleted = call(200, "DELETE", path, "");
        assertThat(log()).isEqualTo(before);
        call(204, "POST", "/api/clients/entries/undo", deleted);
        assertThat(log()).isEqualTo(added);
        call(200, "DELETE", path, "");
        assertThat(log()).isEqualTo(before);
    }

    @Test
    void anUndoLeavesLaterChangesAlone() throws Exception {
        away(14, 0, 15, 0);
        String before = log();
        String first = call(200, "POST", "/api/clients/entries", ENTRY.formatted(time(11, 0), time(11, 20)));
        String second = call(200, "POST", "/api/clients/entries", ENTRY.formatted(time(11, 30), time(11, 40)));
        call(204, "POST", "/api/clients/entries/undo", first);
        expectBreaks(time(9, 0), time(10, 0), time(11, 0), time(11, 30), time(11, 40), time(12, 0), time(14, 0), time(15, 0));
        call(200, "DELETE", "/api/clients/entries/" + value(second, "$.ids[0]"), "");
        assertThat(log()).isEqualTo(before);

        String acme = add("Call", "Acme", null, time(11, 0), time(11, 20));
        String path = "/api/clients/entries/" + value(acme, "$.ids[0]");
        String owned = ENTRY.replace("\"title\"", "\"client\":\"Acme\",\"title\"");
        String moved = call(200, "PUT", path, owned.formatted(time(14, 0), time(14, 20)));
        String other = add("Visit", "Globex", null, time(11, 0), time(11, 10));
        call(409, "POST", "/api/clients/entries/undo", moved);
        call(204, "POST", "/api/clients/entries/undo", acme);
        assertThat(database.sql("SELECT client FROM client_blocks").query(String.class).list()).containsExactly("Globex");
        call(204, "POST", "/api/clients/entries/undo", other);
        assertThat(log()).isEqualTo(before);
        call(400, "POST", "/api/clients/entries/undo", "{\"ids\":[],\"breaks\":[],\"blocks\":[null]}");
    }

    @Test
    void twoBreaksSideBySideStayTwoAfterAnUndo() throws Exception {
        away(12, 0, 13, 0);
        String before = log();
        call(204, "POST", "/api/clients/entries/undo", call(200, "POST", "/api/clients/entries", ENTRY.formatted(time(11, 50), time(12, 10))));
        assertThat(log()).isEqualTo(before);
    }

    @Test
    void theLogKnowsTheWholeEntryAndItsOrigin() throws Exception {
        String before = log();
        int free = value(call(200, "POST", "/api/clients/entries", ENTRY.formatted(time(13, 0), time(15, 0))), "$.ids[0]");
        call(200, "PUT", "/api/clients/blocks", "[{\"from\":\"%s\",\"to\":\"%s\",\"client\":\"Acme\"}]".formatted(time(13, 0), time(14, 0)));
        int breakId = ApiIntegrationTest.<List<Integer>>value(read(LOG), "$[?(@.away == true)].breakId").getFirst();
        call(200, "PUT", "/api/clients/breaks/" + breakId, "{\"title\":\"Visit\",\"from\":\"%s\",\"to\":\"%s\"}".formatted(time(9, 0), time(9, 30)));
        String log = read(LOG);
        String entry = "$[?(@.entryId == " + free + ")]";
        assertThat(ApiIntegrationTest.<List<String>>value(log, entry + ".entryFrom")).containsExactly(time(13, 0), time(13, 0));
        assertThat(ApiIntegrationTest.<List<String>>value(log, entry + ".entryTo")).containsExactly(time(15, 0), time(15, 0));
        assertThat(ApiIntegrationTest.<List<Boolean>>value(log, entry + ".fromBreak")).isEmpty();
        assertThat(ApiIntegrationTest.<List<Boolean>>value(log, "$[?(@.detail == 'Visit')].fromBreak")).containsExactly(true);

        call(200, "POST", "/api/clients/exclusions", "{\"from\":\"%s\",\"to\":\"%s\"}".formatted(time(14, 0), at("2026-03-08", 2, 0)));
        assertThat(ApiIntegrationTest.<List<String>>value(read(LOG), "$[?(@.excluded)].exclusionTo")).containsExactly(at("2026-03-08", 2, 0));
        call(204, "DELETE", "/api/clients/exclusions/" + ApiIntegrationTest.<List<Integer>>value(read(LOG), "$[?(@.excluded)].exclusionId").getFirst(), "");

        call(200, "DELETE", "/api/clients/entries/" + breakId, "");
        call(200, "DELETE", "/api/clients/entries/" + free, "");
        assertThat(log()).isEqualTo(before);
    }
}
