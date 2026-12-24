package com.abhinavgpt.server;

import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.repository.AppSessionRepository;
import com.abhinavgpt.server.service.ClosedDayCache;
import com.jayway.jsonpath.JsonPath;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.data.relational.core.conversion.MutableAggregateChange;
import org.springframework.data.relational.core.mapping.event.AfterSaveEvent;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.support.TransactionTemplate;

import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.Supplier;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.request;

/** Every write must reach the answers of past days. A read inside a transaction does not use the cache, so it gives the fresh answer. */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig.class)
class ClosedDayCacheIntegrationTest {

    private static final String RANGE = "from=2026-03-02&to=2026-03-08";
    private static final String TIMESHEET = "/api/clients/timesheet?client=Acme&" + RANGE;
    private static final String STATEMENT = "/api/clients/statement?client=Acme&" + RANGE;
    private static final String BILLING = "/api/clients/billing?" + RANGE;
    private static final String DELIVERED = "/api/clients/timesheet/day?date=2026-03-07";
    private static final String DAYS = "/api/clients/days?" + RANGE;
    private static final String LOG = "/api/clients/log?date=2026-03-07";
    private static final String SESSIONS = "/api/stats/sessions?date=2026-03-07";
    private static final String REVIEWS = "/api/reviews?date=2026-03-07";
    private static final String CATEGORIES = "/api/stats/categories?date=2026-03-07";
    private static final String INTERRUPTORS = "/api/stats/interruptors/range?" + RANGE;
    private static final String INSIGHTS = "/api/insights/overview?" + RANGE;
    private static final String STATS_RANGE = "/api/stats/range?" + RANGE;
    private static final List<String> PATHS = List.of(TIMESHEET, STATEMENT, BILLING, DELIVERED, DAYS, LOG, SESSIONS, REVIEWS, CATEGORIES,
        INTERRUPTORS, INSIGHTS, STATS_RANGE);

    @Autowired private MockMvc mockMvc;
    @Autowired private AppSessionRepository sessions;
    @Autowired private JdbcClient database;
    @Autowired private TransactionTemplate transaction;
    @Autowired private ClosedDayCache cache;

    @BeforeEach
    void recordADay() throws Exception {
        for (String table : List.of("invoices", "session_reviews", "timesheet_notes", "exclusions", "app_sessions", "title_events", "browser_events",
            "client_rules", "client_blocks", "billed_periods", "client_profiles", "pomodoro_sessions", "client_work")) database.sql("DELETE FROM " + table).update();
        send("PUT", "/api/settings/billing", "{\"enabled\":true}");
        send("PUT", "/api/categories/assignments", "[{\"kind\":\"app\",\"name\":\"editor\",\"category\":\"Code\"}]");
        send("POST", "/api/clients/rules", "[{\"client\":\"Acme\",\"keyword\":\"acme\"},{\"client\":\"Globex\",\"keyword\":\"globex\"}]");
        open("editor", "acme cart", at(10, 0));
        open("google-chrome", "mail", at(10, 40));
        open("editor", "globex api", at(11, 0));
        open("editor", "holiday plan", at(11, 30));
        send("POST", "/api/events/close", "{\"timestamp\":\"" + at(12, 0) + "\"}");
    }

    @Test
    void everyWriteReachesThePastDay() throws Exception {
        after("a session review", Set.of(TIMESHEET, STATEMENT, DELIVERED, REVIEWS), () ->
            send("PUT", "/api/reviews/" + JsonPath.<List<String>>read(read(REVIEWS), "$..blockKey").getFirst() + "?date=2026-03-07", "{\"title\":\"Checkout\"}"));
        after("a new rule", Set.of(TIMESHEET, STATEMENT, BILLING, DELIVERED, DAYS, LOG), () ->
            send("POST", "/api/clients/rules", "[{\"client\":\"Acme\",\"keyword\":\"holiday\"}]"));
        after("a deleted rule", Set.of(TIMESHEET, STATEMENT, BILLING, DELIVERED, DAYS, LOG), () -> send("DELETE", "/api/clients/rules/"
            + JsonPath.<List<Integer>>read(read("/api/clients/rules"), "$[?(@.keyword=='holiday')].id").getFirst(), ""));
        after("a block", Set.of(TIMESHEET, STATEMENT, BILLING, DELIVERED, DAYS, LOG), () -> send("PUT", "/api/clients/blocks",
            "[{\"from\":\"%s\",\"to\":\"%s\",\"client\":\"Acme\"}]".formatted(at(11, 0), at(11, 20))));
        after("a note", Set.of(TIMESHEET, STATEMENT, DELIVERED), () ->
            send("PUT", "/api/clients/timesheet/note", "{\"client\":\"Acme\",\"date\":\"2026-03-07\",\"note\":\"Cart\"}"));
        after("a rate", Set.of(STATEMENT, BILLING), () -> send("PUT", "/api/clients/profiles", "{\"client\":\"Acme\",\"rate\":90,\"archived\":false}"));
        after("a title", Set.of(TIMESHEET, STATEMENT, DAYS, LOG), () -> send("POST", "/api/events/title",
            "{\"bundleId\":\"editor\",\"windowTitle\":\"globex cart\",\"timestamp\":\"%s\"}".formatted(at(10, 20))));
        after("a page", Set.of(LOG, SESSIONS, REVIEWS, CATEGORIES, INSIGHTS, STATS_RANGE), () -> send("POST", "/api/events/browser",
            "{\"domain\":\"github.com\",\"title\":\"Pull\",\"url\":\"https://github.com/\",\"browser\":\"chrome\",\"timestamp\":\"%s\"}".formatted(at(10, 41))));
        after("a category", Set.of(LOG, SESSIONS, REVIEWS, CATEGORIES, INTERRUPTORS, INSIGHTS, STATS_RANGE), () -> {
            open("editor", "acme fix", at(12, 0));
            send("POST", "/api/events/close", "{\"timestamp\":\"" + at(12, 1) + "\"}");
            PATHS.forEach(this::read);
            send("PUT", "/api/categories/assignments", "[{\"kind\":\"app\",\"name\":\"editor\",\"category\":\"Writing\"}]");
        });
        after("an added entry", Set.of(TIMESHEET, STATEMENT, BILLING, DELIVERED, DAYS, LOG, SESSIONS, REVIEWS, CATEGORIES, INSIGHTS), () ->
            send("POST", "/api/clients/entries", "{\"title\":\"Visit\",\"client\":\"Acme\",\"from\":\"%s\",\"to\":\"%s\"}".formatted(at(13, 0), at(14, 0))));
        after("excluded time", Set.of(TIMESHEET, STATEMENT, BILLING, DELIVERED, DAYS, LOG, SESSIONS, REVIEWS, CATEGORIES, INSIGHTS), () ->
            send("POST", "/api/clients/exclusions", "{\"from\":\"%s\",\"to\":\"%s\"}".formatted(at(10, 0), at(10, 10))));
        after("restored time", Set.of(TIMESHEET, STATEMENT, BILLING, DELIVERED, DAYS, LOG, SESSIONS, REVIEWS, CATEGORIES, INSIGHTS), () ->
            send("DELETE", "/api/clients/exclusions/" + JsonPath.<List<Integer>>read(read(LOG), "$[?(@.excluded)].exclusionId").getFirst(), ""));
        after("a billed period", Set.of(BILLING, DELIVERED, LOG), () -> send("POST", "/api/clients/billed",
            "{\"client\":\"Acme\",\"from\":\"2026-03-02\",\"to\":\"2026-03-08\",\"dayStartHour\":0}"));
        after("a reopened period", Set.of(BILLING, DELIVERED, LOG), () ->
            send("DELETE", "/api/clients/billed/" + JsonPath.<List<Integer>>read(read("/api/clients/billed"), "$..id").getFirst(), ""));
        after("the terms of a client", Set.of(STATEMENT), () ->
            send("PUT", "/api/clients/profiles", "{\"client\":\"Acme\",\"rate\":90,\"taxPercent\":7,\"archived\":false}"));
        after("deleted added time", Set.of(TIMESHEET, STATEMENT, BILLING, DELIVERED, DAYS, LOG, SESSIONS, REVIEWS, CATEGORIES, INSIGHTS), () ->
            send("DELETE", "/api/clients/entries/" + JsonPath.<List<Integer>>read(read(LOG), "$[?(@.entryId)].entryId").getFirst(), ""));
        after("ended work for a client", Set.of(TIMESHEET, STATEMENT, BILLING, DELIVERED, DAYS, LOG), () -> {
            database.sql("INSERT INTO client_work VALUES ('Acme', NULL, ?::timestamptz, ?::timestamptz)").params(at(10, 40), at(10, 50)).update();
            send("DELETE", "/api/clients/work", "");
        });
        after("a focus session that is over", Set.of(TIMESHEET, STATEMENT, BILLING, DELIVERED, DAYS, LOG), () -> {
            database.sql("INSERT INTO pomodoro_sessions (goal, started_at, target_seconds, status, client) VALUES ('x', ?::timestamptz, 300, 'running', 'Acme')")
                .param(at(10, 50)).update();
            send("GET", "/api/pomodoro/active", "");
        });
        after("a new name", Set.of(BILLING, DELIVERED, DAYS, LOG), () ->
            send("PUT", "/api/clients/name", "{\"from\":\"Globex\",\"to\":\"Initech\"}"));
    }

    @Test
    void aWriteThatIsRolledBackLeavesNothingInTheCache() {
        String before = read(LOG);
        transaction.executeWithoutResult(status -> {
            sessions.deleteAll(sessions.findAll());
            assertThat(read(LOG)).isEqualTo("[]");
            status.setRollbackOnly();
        });
        assertThat(read(LOG)).isEqualTo(before);
    }

    /** A range day is made from a cached day. A write between the two reads must not leave the old range day behind. */
    @Test
    void aResultOfARemovedDayIsNeverStored() throws Exception {
        LocalDate day = LocalDate.of(2026, 3, 7);
        AppSession session = new AppSession("editor", "editor", "x", Instant.parse(at(10, 0)));
        AtomicInteger source = new AtomicInteger();
        Supplier<Integer> activities = () -> cached("activities", day, source::get);
        Supplier<Integer> range = () -> cached("range", day, activities);
        try (var writer = Executors.newSingleThreadExecutor()) {
            for (int round = 0; round < 300; round++) {
                for (int kind = 0; kind < 200; kind++) cached("filler" + kind, day, Object::new);
                activities.get();
                var write = writer.submit(() -> {
                    source.incrementAndGet();
                    cache.forgetAfterSave(new AfterSaveEvent<>(session, MutableAggregateChange.forSave(session)));
                });
                while (!write.isDone()) range.get();
                write.get();
                assertThat(range.get()).as("round " + round).isEqualTo(source.get());
            }
        }
    }

    private <T> T cached(String kind, LocalDate day, Supplier<T> compute) {
        return cache.days(kind, List.of(day), ZoneOffset.UTC, 0, Instant.now(), (first, last) -> compute, (date, source) -> source.get()).get(day);
    }

    private interface Write {
        void run() throws Exception;
    }

    private void after(String name, Set<String> changed, Write write) throws Exception {
        Map<String, String> before = new LinkedHashMap<>();
        PATHS.forEach(path -> before.put(path, read(path)));
        write.run();
        for (String path : PATHS) {
            String answer = read(path);
            assertThat(answer).as(path + " after " + name).isEqualTo(transaction.execute(status -> read(path)));
            if (changed.contains(path)) assertThat(answer).as(path + " changes after " + name).isNotEqualTo(before.get(path));
        }
    }

    private static String at(int hour, int minute) {
        return LocalDate.of(2026, 3, 7).atTime(LocalTime.of(hour, minute)).atZone(ZoneId.systemDefault()).toInstant().toString();
    }

    private void open(String app, String title, String time) throws Exception {
        send("POST", "/api/events", "{\"appName\":\"%s\",\"bundleId\":\"%s\",\"windowTitle\":\"%s\",\"timestamp\":\"%s\"}".formatted(app, app, title, time));
    }

    private String read(String path) {
        try {
            return send("GET", path, "");
        } catch (Exception e) {
            throw new IllegalStateException(path, e);
        }
    }

    private String send(String method, String path, String body) throws Exception {
        var answer = mockMvc.perform(request(HttpMethod.valueOf(method), path).contentType(MediaType.APPLICATION_JSON).content(body)).andReturn().getResponse();
        assertThat(answer.getStatus()).as(method + " " + path + " " + answer.getErrorMessage()).isLessThan(300);
        return answer.getContentAsString(StandardCharsets.UTF_8);
    }
}
