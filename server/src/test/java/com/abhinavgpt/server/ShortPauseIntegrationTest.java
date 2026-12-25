package com.abhinavgpt.server;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/** Pauses of 3 to 10 minutes: one question for a day, never counted alone. */
class ShortPauseIntegrationTest extends ApiIntegrationTest {

    private static final String DAY = "2026-03-07";
    private static final String LIST = "/api/clients/pauses?from=2026-03-07&to=2026-03-07";
    private static final String LOG = "/api/clients/log?date=2026-03-07";
    private static final String TIMESHEET = "/api/clients/timesheet?client=Acme&from=2026-03-07&to=2026-03-07";

    @BeforeEach
    void setUp() throws Exception {
        clear();
        call(200, "POST", "/api/clients/rules", "[{\"client\":\"Acme\",\"project\":\"Shop\",\"keyword\":\"acme\"},{\"client\":\"Globex\",\"keyword\":\"globex\"}]");
        work("Acme plan", 9, 0, 9, 10);
        away(9, 10, 9, 15, "input");
        work("Acme deck", 9, 15, 9, 30);
        away(9, 30, 9, 36, "input");
        work("Globex api", 9, 36, 9, 50);
        away(9, 50, 9, 55, null);
        work("Globex api", 9, 55, 10, 10);
        away(10, 10, 10, 20, "input");
        work("Globex api", 10, 20, 10, 30);
        away(10, 30, 10, 35, "input");
    }

    @Test
    void onlyPausesWithoutInputBetweenCountedTimeAreOffered() throws Exception {
        String list = read(LIST);
        assertThat(ApiIntegrationTest.<List<Object>>value(list, "$[*]['date','count','seconds']"))
            .containsExactly(Map.of("date", DAY, "count", 2, "seconds", 660));
        assertThat(ApiIntegrationTest.<List<Map<String, Object>>>value(list, "$[0].parts[*]['seconds','client','project']"))
            .extracting(Map::toString).containsExactly("{seconds=300, client=Acme, project=Shop}", "{seconds=360, client=null, project=null}");
        assertThat(ApiIntegrationTest.<Map<String, Object>>value(list, "$[0].parts[1].after")).containsEntry("client", "Globex").containsEntry("detail", "Globex api");
        assertThat(seconds()).isEqualTo(64 * 60);
    }

    @Test
    void anAnswerCountsOrKeepsAndTheAnswerFromBeforeTakesItBack() throws Exception {
        String list = read(LIST);
        String log = read(LOG);
        String timesheet = read(TIMESHEET);
        List<Integer> ids = value(list, "$[0].parts[*].id");
        String before = answer("[{\"id\":%d,\"answer\":\"work\",\"client\":\"Acme\",\"project\":\"Shop\"},{\"id\":%d,\"answer\":\"break\"}]".formatted(ids.get(0), ids.get(1)));
        assertThat(read(LIST)).isEqualTo("[]");
        assertThat(seconds()).isEqualTo(69 * 60);
        String counted = read(TIMESHEET);
        assertThat(ApiIntegrationTest.<List<Integer>>value(counted, "$[*].seconds")).containsExactly(30 * 60);
        assertThat(ApiIntegrationTest.<List<Object>>value(counted, "$[*].descriptions")).isEqualTo(value(timesheet, "$[*].descriptions"));
        String again = answer(before);
        assertThat(read(LIST)).isEqualTo(list);
        assertThat(read(LOG)).isEqualTo(log);
        assertThat(read(TIMESHEET)).isEqualTo(timesheet);
        answer(again);
        assertThat(read(LIST)).isEqualTo("[]");
        assertThat(read(TIMESHEET)).isEqualTo(counted);
        answer(before);
        assertThat(read(LOG)).isEqualTo(log);
    }

    @Test
    void timeGivenByHandAcrossAPauseComesBackAsItWas() throws Exception {
        call(200, "PUT", "/api/clients/blocks", "[{\"from\":\"%s\",\"to\":\"%s\",\"client\":\"Initech\"}]".formatted(at(DAY, 9, 0), at(DAY, 9, 30)));
        String list = read(LIST);
        String log = read(LOG);
        int id = value(list, "$[0].parts[0].id");
        assertThat(ApiIntegrationTest.<String>value(list, "$[0].parts[0].client")).isEqualTo("Initech");
        String before = answer("[{\"id\":%d,\"answer\":\"work\",\"client\":\"Globex\"}]".formatted(id));
        assertThat(ApiIntegrationTest.<List<String>>value(before, "$[0].blocks[*].client")).containsExactly("Initech");
        answer(before);
        assertThat(read(LOG)).isEqualTo(log);
        assertThat(database.sql("SELECT sum(ended_at - started_at) = interval '30 minutes' FROM client_blocks WHERE client = 'Initech'").query(Boolean.class).single()).isTrue();
        call(400, "PUT", "/api/clients/pauses", "[{\"id\":%d,\"answer\":\"work\"}]".formatted(id));
        call(404, "PUT", "/api/clients/pauses", "[{\"id\":%d,\"answer\":\"work\",\"client\":\"Acme\"},{\"id\":0,\"answer\":\"break\"}]".formatted(id));
        assertThat(read(LIST)).as("all or nothing").isEqualTo(list);
    }

    @Test
    void aPauseBetweenWorkThatIsNotForAClientIsNotOffered() throws Exception {
        call(200, "PUT", "/api/clients/blocks", "[{\"from\":\"%s\",\"to\":\"%s\",\"client\":\"Internal\"}]".formatted(at(DAY, 9, 0), at(DAY, 9, 30)));
        assertThat(ApiIntegrationTest.<List<Object>>value(read(LIST), "$[*]['count','seconds']")).containsExactly(Map.of("count", 1, "seconds", 360));
        assertThat(ApiIntegrationTest.<List<String>>value(read(LIST), "$[0].parts[0]['before','after'].client")).containsExactly("Internal", "Globex");
    }

    private String answer(String answers) throws Exception {
        return call(200, "PUT", "/api/clients/pauses", answers);
    }

    private int seconds() throws Exception {
        return value(read("/api/clients/report?from=2026-03-07&to=2026-03-07"), "$.totalSeconds");
    }

    private void work(String title, int fromHour, int fromMinute, int toHour, int toMinute) throws Exception {
        call(200, "POST", "/api/events", "{\"appName\":\"editor\",\"bundleId\":\"editor\",\"windowTitle\":\"%s\",\"timestamp\":\"%s\"}".formatted(title, at(DAY, fromHour, fromMinute)));
        call(200, "POST", "/api/events/close", "{\"timestamp\":\"%s\"}".formatted(at(DAY, toHour, toMinute)));
    }

    private void away(int fromHour, int fromMinute, int toHour, int toMinute, String cause) throws Exception {
        call(200, "POST", "/api/events/idle", "{\"startedAt\":\"%s\",\"endedAt\":\"%s\"%s}".formatted(at(DAY, fromHour, fromMinute), at(DAY, toHour, toMinute),
            cause == null ? "" : ",\"cause\":\"" + cause + "\""));
    }
}
