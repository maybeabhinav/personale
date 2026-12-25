package com.abhinavgpt.server;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

/** Time that counts although nobody touched the computer. */
class NoInputIntegrationTest extends ApiIntegrationTest {

    private static final String DAY = "2026-03-07";
    private static final String REPORT = "/api/clients/report?from=2026-03-07&to=2026-03-07";
    private static final String LOG = "/api/clients/log?date=2026-03-07";
    private static final String LIST = "/api/clients/no-input?from=2026-03-07&to=2026-03-07";

    @BeforeEach
    void setUp() throws Exception {
        clear();
        database.sql("DELETE FROM no_input_times").update();
        open("editor", "notes", 12, 0);
        open("call", "Acme weekly", 12, 10);
        open("editor", "notes", 13, 5);
        call(200, "POST", "/api/events/close", "{\"timestamp\":\"%s\"}".formatted(at(DAY, 13, 30)));
        call(200, "POST", "/api/clients/rules", "[{\"client\":\"Acme\",\"keyword\":\"acme\"}]");
    }

    @Test
    void itCountsAndIsOneReviewItemUntilTheOwnerAnswers() throws Exception {
        String log = read(LOG);
        assertThat(log).doesNotContain("noInput");
        report(12, 8, 12, 12);
        report(12, 8, 13, 5);
        report(12, 8, 12, 30);
        assertThat(total()).isEqualTo(5400);
        assertThat(ApiIntegrationTest.<List<String>>value(read(LOG), "$[*].noInput[*].from")).containsExactly(at(DAY, 12, 8), at(DAY, 12, 10));
        assertThat(ApiIntegrationTest.<List<String>>value(read(LOG), "$[*].noInput[*].to")).containsExactly(at(DAY, 12, 10), at(DAY, 13, 5));
        String list = read(LIST);
        int id = value(list, "$[0].id");
        assertThat(list).isEqualTo(("[{\"id\":%d,\"date\":\"2026-03-07\",\"from\":\"%s\",\"to\":\"%s\",\"seconds\":3420,\"answer\":null,\"review\":true,"
            + "\"app\":\"call\",\"detail\":\"Acme weekly\",\"client\":\"Acme\",\"project\":null}]").formatted(id, at(DAY, 12, 8), at(DAY, 13, 5)));

        assertThat(answer(id, "\"there\"")).isEqualTo("{\"id\":%d,\"answer\":null}".formatted(id));
        assertThat(total()).isEqualTo(5400);
        assertThat(ApiIntegrationTest.<Boolean>value(read(LIST), "$[0].review")).isFalse();
        assertThat(answer(id, "\"break\"")).isEqualTo("{\"id\":%d,\"answer\":\"there\"}".formatted(id));
        assertThat(total()).isEqualTo(5400 - 3420);
        assertThat(ApiIntegrationTest.<Integer>value(read(LIST), "$[0].seconds")).isEqualTo(3420);
        assertThat(answer(id, "\"there\"")).isEqualTo("{\"id\":%d,\"answer\":\"break\"}".formatted(id));
        assertThat(answer(id, "null")).isEqualTo("{\"id\":%d,\"answer\":\"there\"}".formatted(id));
        assertThat(read(LIST)).isEqualTo(list);
        assertThat(total()).isEqualTo(5400);
        answer(id, "\"break\"");
        database.sql("DELETE FROM exclusions").update();
        assertThat(ApiIntegrationTest.<Object>value(read(LIST), "$[0].answer")).as("restored as excluded time").isNull();
        call(400, "PUT", "/api/clients/no-input/" + id, "{\"answer\":\"maybe\"}");
        call(404, "PUT", "/api/clients/no-input/0", "{\"answer\":\"there\"}");
    }

    @Test
    void aBreakLeavesOutThePartsThatAreExcludedAlready() throws Exception {
        report(12, 0, 13, 0);
        call(200, "POST", "/api/clients/exclusions", "{\"from\":\"%s\",\"to\":\"%s\",\"reason\":\"Lunch\"}".formatted(at(DAY, 12, 20), at(DAY, 12, 30)));
        String before = read(LOG);
        int id = value(read(LIST), "$[0].id");
        answer(id, "\"break\"");
        assertThat(firstExclusion(id)).isNotNull().isEqualTo(
            database.sql("SELECT id FROM exclusions WHERE reason = 'No input' ORDER BY started_at LIMIT 1").query(Long.class).single());
        assertThat(total()).isEqualTo(1800);
        assertThat(ApiIntegrationTest.<Integer>value(read(LIST), "$[0].seconds")).isEqualTo(3000);
        assertThat(ApiIntegrationTest.<List<String>>value(read(LOG), "$[?(@.excluded)].detail")).containsExactly("No input", "Lunch", "No input");
        assertThat(answer(id, "null")).isEqualTo("{\"id\":%d,\"answer\":\"break\"}".formatted(id));
        assertThat(firstExclusion(id)).isNull();
        assertThat(read(LOG)).isEqualTo(before);
        assertThat(total()).isEqualTo(4800);
    }

    @Test
    void lessThanTwentyMinutesOfCountedTimeAsksNothing() throws Exception {
        report(12, 0, 12, 19);
        report(13, 15, 14, 0);
        assertThat(ApiIntegrationTest.<List<Boolean>>value(read(LIST), "$[*].review")).containsExactly(false, false);
        assertThat(ApiIntegrationTest.<List<Integer>>value(read(LIST), "$[*].seconds")).containsExactly(19 * 60, 15 * 60);
    }

    private Long firstExclusion(int id) {
        return (Long) database.sql("SELECT exclusion_id FROM no_input_times WHERE id = ?").param(id).query().singleRow().get("exclusion_id");
    }

    private int total() throws Exception {
        return value(read(REPORT), "$.totalSeconds");
    }

    private String answer(int id, String answer) throws Exception {
        return call(200, "PUT", "/api/clients/no-input/" + id, "{\"answer\":" + answer + "}");
    }

    private void report(int fromHour, int fromMinute, int toHour, int toMinute) throws Exception {
        call(200, "POST", "/api/events/no-input", "{\"startedAt\":\"%s\",\"endedAt\":\"%s\"}".formatted(at(DAY, fromHour, fromMinute), at(DAY, toHour, toMinute)));
    }

    private void open(String app, String title, int hour, int minute) throws Exception {
        call(200, "POST", "/api/events", "{\"appName\":\"%s\",\"bundleId\":\"%s\",\"windowTitle\":\"%s\",\"timestamp\":\"%s\"}".formatted(app, app, title, at(DAY, hour, minute)));
    }
}
