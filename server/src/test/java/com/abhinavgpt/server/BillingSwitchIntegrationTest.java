package com.abhinavgpt.server;

import com.abhinavgpt.server.repository.BilledPeriodRepository;
import com.abhinavgpt.server.service.BillingSwitch;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.context.ApplicationContext;
import org.springframework.context.annotation.AnnotationConfigApplicationContext;
import org.springframework.jdbc.core.simple.JdbcClient;

import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/** While billing is off, a billed period changes nothing outside the billing endpoints. */
class BillingSwitchIntegrationTest extends ApiIntegrationTest {

    private static final String DAY = "from=2026-03-07&to=2026-03-07";
    private static final String LOG = "/api/clients/log?date=2026-03-07";
    private static final String REPORT = "/api/clients/report?" + DAY;
    private static final String STATEMENT = "/api/clients/statement?client=Acme&rate=50&rounding=0&" + DAY;
    private static final String BILL = "{\"client\":\"Acme\",\"from\":\"2026-03-07\",\"to\":\"2026-03-07\",\"dayStartHour\":0,\"rate\":90,\"rounding\":60}";

    @Autowired private ApplicationContext context;
    private int exclusion;

    @BeforeEach
    void billADay() throws Exception {
        clear();
        call(200, "POST", "/api/clients/rules", "[{\"client\":\"Acme\",\"keyword\":\"acme\"}]");
        window("acme cart", 10, 11);
        window("holiday plan", 15, 16);
        call(200, "POST", "/api/events/idle", range("startedAt", 13, 0, "endedAt", 14, 0));
        add("Call", "Acme", null, time(11, 30), time(12, 0));
        exclusion = value(call(200, "POST", "/api/clients/exclusions", range("from", 10, 50, "to", 11, 0)), "$.id");
        call(200, "POST", "/api/clients/billed", BILL);
    }

    @AfterEach
    void leaveNothing() throws Exception {
        clear();
    }

    @Test
    void itIsOffUntilTheUserTurnsItOn() throws Exception {
        database.sql("DELETE FROM server_settings").update();
        assertThat(afterARestart().isOn()).isFalse();
        call(400, "PUT", "/api/settings/billing", "{}");
        assertThat(call(200, "PUT", "/api/settings/billing", "{\"enabled\":true}")).isEqualTo("{\"enabled\":true}");
        assertThat(afterARestart().isOn()).isTrue();
        billing(false);
        assertThat(read("/api/settings/billing")).isEqualTo("{\"enabled\":false}");
        assertThat(afterARestart().isOn()).isFalse();
    }

    @Test
    void answersTreatBilledTimeLikeOtherTimeAndNothingStoredChanges() throws Exception {
        List<List<Map<String, Object>>> stored = stored();
        String on = read(LOG);
        assertThat(ApiIntegrationTest.<List<Boolean>>value(on, "$[?(@.billed)].billed")).isNotEmpty();
        assertThat(ApiIntegrationTest.<Double>value(read(STATEMENT), "$.hours")).isEqualTo(2);
        billing(false);
        assertThat(read(LOG)).doesNotContain("billed");
        String statement = read(STATEMENT);
        assertThat(ApiIntegrationTest.<Object>value(statement, "$.billedId")).isNull();
        assertThat(ApiIntegrationTest.<Double>value(statement, "$.hours")).isEqualTo(1.33);
        assertThat(ApiIntegrationTest.<Double>value(statement, "$.rate")).isEqualTo(50);
        assertThat(read("/api/clients/activities?client=Acme&" + DAY)).doesNotContain("\"billed\":true");
        assertThat(read("/api/clients/timesheet/day?date=2026-03-07")).doesNotContain("\"billed\":true");
        assertThat(read("/api/clients/exclusions/preview?from=" + time(10, 0) + "&to=" + time(10, 10))).contains("\"billed\":false");
        assertThat(ApiIntegrationTest.<Integer>value(read("/api/clients/billed"), "$.length()")).isEqualTo(1);
        assertThat(stored()).isEqualTo(stored);
        billing(true);
        assertThat(read(LOG)).isEqualTo(on);
    }

    @Test
    void everyEditIsFreeAndItsUndoWorks() throws Exception {
        String entry = "/api/clients/entries/" + ApiIntegrationTest.<List<Integer>>value(read(LOG), "$[?(@.entryId)].entryId").getFirst();
        String pause = "/api/clients/breaks/" + ApiIntegrationTest.<List<Integer>>value(read(LOG), "$[?(@.away == true)].breakId").getFirst();
        String review = "/api/reviews/" + ApiIntegrationTest.<List<String>>value(read("/api/reviews?date=2026-03-07"), "$..blockKey").getFirst() + "?date=2026-03-07";
        String toGlobex = "[" + block(10, 0, 10, 10, "Globex") + "]";
        String longer = "{\"title\":\"Call\",\"client\":\"Acme\",\"from\":\"%s\",\"to\":\"%s\"}";
        String work = "{\"title\":%s,\"from\":\"" + time(13, 0) + "\",\"to\":\"" + time(14, 0) + "\",\"blocks\":[%s]}";
        String note = "{\"client\":\"Acme\",\"date\":\"2026-03-07\",\"note\":\"%s\"}";
        String undo = "/api/clients/entries/undo";
        List<String[]> writes = List.of(
            new String[]{"PUT", "/api/clients/blocks", toGlobex},
            new String[]{"POST", "/api/clients/entries", longer.formatted(time(17, 0), time(17, 30))},
            new String[]{"PUT", entry, longer.formatted(time(11, 30), time(12, 20))},
            new String[]{"DELETE", entry, ""},
            new String[]{"PUT", pause, work.formatted("\"Visit\"", block(13, 0, 14, 0, "Acme"))},
            new String[]{"POST", "/api/clients/exclusions", range("from", 10, 20, "to", 10, 30)},
            new String[]{"PUT", "/api/clients/timesheet/note", note.formatted("Cart")},
            new String[]{"PUT", review, "{\"title\":\"Cart\"}"},
            new String[]{"DELETE", "/api/clients/exclusions/" + exclusion, ""});
        for (String[] write : writes) call(409, write[0], write[1], write[2]);

        billing(false);
        String before = state();
        for (String[] write : writes) {
            String answer = succeed(write);
            assertThat(state()).as(write[0] + " " + write[1]).isNotEqualTo(before);
            if (write[1].endsWith("/blocks")) call(200, "PUT", write[1], answer);
            else if (write[1].contains("/entries")) succeed("POST", undo, answer);
            else if (write[1].equals(pause)) call(200, "PUT", pause, work.formatted("null", block(13, 0, 14, 0, null)));
            else if (write[1].endsWith("/exclusions")) call(204, "DELETE", write[1] + "/" + ApiIntegrationTest.<Integer>value(answer, "$.id"), "");
            else if (write[1].endsWith("/note")) succeed("PUT", write[1], note.formatted(""));
            else if (write[1].equals(review)) succeed("PUT", review, "{\"title\":\"\"}");
            else call(200, "POST", "/api/clients/exclusions", range("from", 10, 50, "to", 11, 0));
            assertThat(state()).as("undo of " + write[0] + " " + write[1]).isEqualTo(before);
        }

        billing(true);
        for (String[] write : writes.subList(0, writes.size() - 1)) call(409, write[0], write[1], write[2]);
    }

    @Test
    void workForAClientGetsOpenTimeOfABilledDay() throws Exception {
        assertThat(endedWork()).isZero();
        billing(false);
        assertThat(endedWork()).isEqualTo(1200);
        call(200, "POST", "/api/clients/work/" + ApiIntegrationTest.<Integer>value(read("/api/clients/work/last"), "$.id") + "/undo", "");
        assertThat(ApiIntegrationTest.<List<String>>value(read(LOG), "$[?(@.detail == 'holiday plan')].client")).containsExactly((String) null);
    }

    private int endedWork() throws Exception {
        database.sql("INSERT INTO client_work VALUES ('Acme', NULL, ?::timestamptz, ?::timestamptz)").params(time(15, 0), time(15, 20)).update();
        call(200, "GET", "/api/clients/work/last", "");
        return value(read("/api/clients/work/last"), "$.seconds");
    }

    /** What the user sees, without the numbers of the rows, which an undo can change. */
    private String state() throws Exception {
        return (read(REPORT) + read(LOG) + read("/api/clients/timesheet?client=Acme&" + DAY) + read("/api/reviews?date=2026-03-07"))
            .replaceAll("\"(breakId|entryId|exclusionId)\":\\d+", "").replaceAll("\"title\":\"\"", "\"title\":null");
    }

    private String succeed(String... write) throws Exception {
        int status = write[0].equals("DELETE") && write[1].contains("exclusions") || write[1].endsWith("/note") || write[1].endsWith("/undo") ? 204 : 200;
        return call(status, write[0], write[1], write[2]);
    }

    private List<List<Map<String, Object>>> stored() {
        return List.of("billed_periods", "invoices", "client_blocks").stream()
            .map(table -> database.sql("SELECT * FROM " + table + " ORDER BY id").query().listOfRows()).toList();
    }

    private BillingSwitch afterARestart() {
        try (var next = new AnnotationConfigApplicationContext()) {
            next.registerBean(JdbcClient.class, () -> database);
            next.registerBean(BilledPeriodRepository.class, () -> context.getBean(BilledPeriodRepository.class));
            next.registerBean(com.abhinavgpt.server.service.ClosedDayCache.class);
            next.registerBean(BillingSwitch.class);
            next.refresh();
            return next.getBean(BillingSwitch.class);
        }
    }

    private void window(String title, int from, int to) throws Exception {
        call(200, "POST", "/api/events", "{\"appName\":\"editor\",\"bundleId\":\"editor\",\"windowTitle\":\"%s\",\"timestamp\":\"%s\"}".formatted(title, time(from, 0)));
        call(200, "POST", "/api/events/close", "{\"timestamp\":\"" + time(to, 0) + "\"}");
    }

    private static String range(String start, int hour, int minute, String end, int toHour, int toMinute) {
        return "{\"%s\":\"%s\",\"%s\":\"%s\"}".formatted(start, time(hour, minute), end, time(toHour, toMinute));
    }

    private static String block(int hour, int minute, int toHour, int toMinute, String client) {
        return "{\"from\":\"%s\",\"to\":\"%s\",\"client\":%s}".formatted(time(hour, minute), time(toHour, toMinute), client == null ? null : "\"" + client + "\"");
    }

    private static String time(int hour, int minute) {
        return at("2026-03-07", hour, minute);
    }
}
