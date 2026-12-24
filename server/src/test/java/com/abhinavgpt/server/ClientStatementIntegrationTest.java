package com.abhinavgpt.server;

import com.abhinavgpt.server.entity.BilledPeriod;
import com.abhinavgpt.server.entity.ClientBlock;
import com.abhinavgpt.server.repository.AppSessionRepository;
import com.abhinavgpt.server.repository.BilledPeriodRepository;
import com.abhinavgpt.server.repository.ClientBlockRepository;
import com.abhinavgpt.server.repository.ClientProfileRepository;
import com.abhinavgpt.server.repository.ClientRuleRepository;
import com.abhinavgpt.server.repository.ExclusionRepository;
import com.abhinavgpt.server.repository.TitleEventRepository;
import com.abhinavgpt.server.service.SessionReviewService;
import com.abhinavgpt.server.service.StatsService;
import com.jayway.jsonpath.JsonPath;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.request;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig.class)
class ClientStatementIntegrationTest {

    private static final String DAY = "from=2026-03-07&to=2026-03-07";
    private static final String STATEMENT = "/api/clients/statement?client=Acme&" + DAY + "&currency=€&taxPercent=19&rounding=15";
    private static final String BILLING = "/api/clients/billing?" + DAY + "&currency=€&taxPercent=19&rounding=15";
    private static final String LOG = "/api/clients/log?date=2026-03-07";
    private static final String BILL = "{\"client\":\"Acme\",\"from\":\"2026-03-07\",\"to\":\"2026-03-07\",\"dayStartHour\":0,\"rounding\":15}";

    @Autowired private MockMvc mockMvc;
    @Autowired private AppSessionRepository sessions;
    @Autowired private TitleEventRepository titles;
    @Autowired private ClientRuleRepository rules;
    @Autowired private ClientBlockRepository blocks;
    @Autowired private BilledPeriodRepository billed;
    @Autowired private ClientProfileRepository profiles;
    @Autowired private ExclusionRepository exclusions;
    @Autowired private JdbcClient database;
    @Autowired private StatsService stats;
    @Autowired private SessionReviewService sessionReviews;

    @BeforeEach
    void recordADay() throws Exception {
        for (String table : List.of("invoices", "session_reviews", "timesheet_notes")) database.sql("DELETE FROM " + table).update();
        exclusions.deleteAll();
        sessions.deleteAll();
        titles.deleteAll();
        rules.deleteAll();
        blocks.deleteAll();
        billed.deleteAll();
        profiles.deleteAll();
        send("PUT", "/api/settings/billing", "{\"enabled\":true}");
        send("POST", "/api/clients/rules", """
            [{"client":"Acme","keyword":"acme"},{"client":"Acme","project":"Shop","keyword":"acme cart"},{"client":"Globex","keyword":"globex"}]""");
        record("acme cart", 10, 0);
        record("acme notes", 10, 40);
        record("globex api", 11, 0);
        record("holiday plan", 11, 30);
        send("POST", "/api/events/close", "{\"timestamp\":\"" + at(12, 0) + "\"}");
        profile("90", "120");
    }

    private static String at(int hour, int minute) {
        return LocalDate.of(2026, 3, 7).atTime(LocalTime.of(hour, minute)).atZone(ZoneId.systemDefault()).toInstant().toString();
    }

    private ResultActions send(String method, String path, String body) throws Exception {
        return mockMvc.perform(request(HttpMethod.valueOf(method), path).contentType(MediaType.APPLICATION_JSON).content(body));
    }

    private ResultActions read(String path) throws Exception {
        return send("GET", path, "").andExpect(status().isOk());
    }

    private static String text(ResultActions answer) throws Exception {
        return answer.andReturn().getResponse().getContentAsString();
    }

    private void record(String title, int hour, int minute) throws Exception {
        send("POST", "/api/events", "{\"appName\":\"editor\",\"bundleId\":\"editor\",\"windowTitle\":\"%s\",\"timestamp\":\"%s\"}"
            .formatted(title, at(hour, minute))).andExpect(status().isOk());
    }

    private void profile(String rate, String shopRate) throws Exception {
        send("PUT", "/api/clients/profiles", "{\"client\":\"Acme\",\"rate\":%s,\"archived\":false,\"projectRates\":{\"Shop\":%s}}".formatted(rate, shopRate))
            .andExpect(status().isNoContent());
    }

    private void expectNet(double net) throws Exception {
        read(STATEMENT).andExpect(jsonPath("$.net").value(net));
    }

    private static String exclusion(String from, String to) {
        return "{\"from\":\"%s\",\"to\":\"%s\",\"reason\":\"Private\"}".formatted(from, to);
    }

    @Test
    void theStatementTheBillingRowsAndTheInvoiceHaveTheSameAmounts() throws Exception {
        read(STATEMENT).andExpect(jsonPath("$.hours").value(1.25)).andExpect(jsonPath("$.net").value(0.5 * 90 + 0.75 * 120))
            .andExpect(jsonPath("$.tax").value(25.65)).andExpect(jsonPath("$.gross").value(160.65))
            .andExpect(jsonPath("$.uniformRate").value(false)).andExpect(jsonPath("$.rate").value(90.0)).andExpect(jsonPath("$.missing").value(2));
        read(STATEMENT + "&project=Shop").andExpect(jsonPath("$.net").value(90.0)).andExpect(jsonPath("$.uniformRate").value(true));
        read(STATEMENT + "&rate=100").andExpect(jsonPath("$.net").value(125.0)).andExpect(jsonPath("$.uniformRate").value(true));
        read(BILLING).andExpect(jsonPath("$.rows.length()").value(3)).andExpect(jsonPath("$.rows[0].amount").value(45.0))
            .andExpect(jsonPath("$.rows[1].project").value("Shop")).andExpect(jsonPath("$.rows[1].amount").value(90.0))
            .andExpect(jsonPath("$.unassignedSeconds").value(1800)).andExpect(jsonPath("$.totals[0].openAmount").value(135.0));

        String invoice = """
            {"number":"S-1","bill":%s,"issuedOn":"2026-03-08","dueOn":"2026-03-22","net":%s,"tax":%s,"taxPercent":19,"currency":"€","page":"x"}""";
        send("POST", "/api/invoices", invoice.formatted(BILL, "135.01", "25.65")).andExpect(status().isConflict());
        send("POST", "/api/invoices", invoice.formatted(BILL, "135.00", "25.66")).andExpect(status().isConflict());
        read("/api/clients/billed").andExpect(jsonPath("$.length()").value(0));
        send("POST", "/api/invoices", invoice.formatted(BILL, "135.00", "25.65")).andExpect(status().isOk());

        profile("10", "20");
        expectNet(135.0);
        read(BILLING).andExpect(jsonPath("$.rows[1].rate").value(120.0)).andExpect(jsonPath("$.rows[1].invoice.net").value(135.0))
            .andExpect(jsonPath("$.totals[0].billedAmount").value(135.0)).andExpect(jsonPath("$.totals[0].openAmount").value(0.0));
        read("/api/clients/timesheet/day?date=2026-03-07").andExpect(jsonPath("$.length()").value(3))
            .andExpect(jsonPath("$[0].project").value("Shop")).andExpect(jsonPath("$[0].billed").value(true))
            .andExpect(jsonPath("$[1].client").value("Globex")).andExpect(jsonPath("$[1].billed").value(false));
    }

    @Test
    void theOverviewTotalsAreTheAmountsOfTheInvoices() throws Exception {
        String billing = BILLING.replace("rounding=15", "rounding=0");
        String bill = BILL.replace("\"rounding\":15", "\"rounding\":0");
        send("POST", "/api/clients/exclusions", exclusion(at(10, 0), at(10, 20))).andExpect(status().isOk());

        read(STATEMENT.replace("rounding=15", "rounding=0")).andExpect(jsonPath("$.hours").value(0.67)).andExpect(jsonPath("$.net").value(70.5));
        read(billing).andExpect(jsonPath("$.rows[0].amount").value(29.7)).andExpect(jsonPath("$.rows[1].amount").value(39.6))
            .andExpect(jsonPath("$.clients.length()").value(2)).andExpect(jsonPath("$.clients[0].client").value("Acme"))
            .andExpect(jsonPath("$.clients[0].seconds").value(2400)).andExpect(jsonPath("$.clients[0].hours").value(0.67))
            .andExpect(jsonPath("$.clients[0].amount").value(70.5)).andExpect(jsonPath("$.clients[0].lines").value(2))
            .andExpect(jsonPath("$.clients[0].perProject").value(false)).andExpect(jsonPath("$.totals[0].hours").value(1.17))
            .andExpect(jsonPath("$.totals[0].amount").value(70.5)).andExpect(jsonPath("$.totals[0].openAmount").value(70.5));

        String shop = bill.replace("\"client\":\"Acme\"", "\"client\":\"Acme\",\"project\":\"Shop\"");
        int period = JsonPath.read(text(send("POST", "/api/clients/billed", shop).andExpect(status().isOk())), "$.id");
        read(billing).andExpect(jsonPath("$.clients[0].perProject").value(true)).andExpect(jsonPath("$.clients[0].billed").isEmpty())
            .andExpect(jsonPath("$.clients[0].amount").value(69.3)).andExpect(jsonPath("$.totals[0].hours").value(1.16))
            .andExpect(jsonPath("$.totals[0].amount").value(69.3)).andExpect(jsonPath("$.totals[0].billedAmount").value(39.6))
            .andExpect(jsonPath("$.totals[0].openAmount").value(29.7));
        send("DELETE", "/api/clients/billed/" + period, "").andExpect(status().isNoContent());

        send("POST", "/api/invoices", """
            {"number":"S-2","bill":%s,"issuedOn":"2026-03-08","dueOn":"2026-03-22","net":70.50,"tax":13.40,"taxPercent":19,"currency":"€","page":"x"}"""
            .formatted(bill)).andExpect(status().isOk());
        read(billing).andExpect(jsonPath("$.clients[0].invoice.net").value(70.5)).andExpect(jsonPath("$.clients[0].perProject").value(false))
            .andExpect(jsonPath("$.totals[0].billedAmount").value(70.5)).andExpect(jsonPath("$.totals[0].openAmount").value(0.0));
    }

    @Test
    void aPeriodBilledWithoutProjectRatesKeepsItsOneRate() throws Exception {
        LocalDate day = LocalDate.of(2026, 3, 7);
        billed.save(new BilledPeriod(null, "Acme", null, day, day, Instant.parse(at(0, 0)), Instant.parse(at(0, 0)).plusSeconds(86400), 3600,
            new BigDecimal("80.00"), 0, Instant.now(), null, null));
        send("PUT", "/api/clients/blocks", "[{\"from\":\"%s\",\"to\":\"%s\",\"client\":null}]".formatted(at(10, 0), at(10, 1)));
        long id = billed.findAllSorted().getFirst().id();
        for (String[] block : List.of(new String[]{"Shop", at(10, 0), at(10, 40)}, new String[]{null, at(10, 40), at(11, 0)})) {
            blocks.save(new ClientBlock(null, Instant.parse(block[1]), Instant.parse(block[2]), "Acme", block[0], id));
        }
        read(STATEMENT + "&rate=500").andExpect(jsonPath("$.net").value(80.0)).andExpect(jsonPath("$.uniformRate").value(true))
            .andExpect(jsonPath("$.rounding").value(0)).andExpect(jsonPath("$.billedId").value((int) id));
    }

    @Test
    void excludedTimeCountsNowhereUntilItIsRestored() throws Exception {
        String report = "/api/clients/report?" + DAY;
        String overview = "/api/insights/overview?" + DAY;
        String stats = "/api/stats/day?date=2026-03-07";
        String[] paths = {report, overview, stats, STATEMENT, LOG, "/api/stats/sessions?date=2026-03-07", "/api/stats/categories?date=2026-03-07"};
        List<String> before = new ArrayList<>();
        for (String path : paths) before.add(text(read(path)));

        read("/api/clients/exclusions/preview?from=" + at(10, 10) + "&to=" + at(10, 50))
            .andExpect(jsonPath("$.seconds").value(2400)).andExpect(jsonPath("$.billed").value(false));
        String body = exclusion(at(10, 10), at(10, 50));
        int id = JsonPath.read(text(send("POST", "/api/clients/exclusions", body).andExpect(status().isOk()).andExpect(jsonPath("$.seconds").value(2400))), "$.id");
        read(report).andExpect(jsonPath("$.totalSeconds").value(7200 - 2400));
        read(overview).andExpect(jsonPath("$.totalTrackedSeconds").value(7200 - 2400));
        read(stats).andExpect(jsonPath("$.totalTrackedSeconds").value(7200 - 2400));
        read(STATEMENT).andExpect(jsonPath("$.seconds").value(1200));
        String log = text(read(LOG).andExpect(jsonPath("$[?(@.excluded == true)].seconds").value(2400))
            .andExpect(jsonPath("$[?(@.excluded == true)].detail").value("Private")));
        assertThat(JsonPath.<List<Integer>>read(log, "$[?(!@.excluded)].seconds").stream().mapToInt(Integer::intValue).sum()).isEqualTo(4800);
        send("POST", "/api/clients/exclusions", body).andExpect(status().isConflict());
        send("POST", "/api/clients/exclusions", exclusion(at(14, 0), at(15, 0))).andExpect(status().isConflict());

        send("DELETE", "/api/clients/exclusions/" + id, "").andExpect(status().isNoContent());
        for (int at = 0; at < paths.length; at++) assertThat(text(read(paths[at]))).isEqualTo(before.get(at));
    }

    @Test
    void billedTimeCannotBeExcludedAndTimeExcludedBeforeStaysOut() throws Exception {
        int early = JsonPath.read(text(send("POST", "/api/clients/exclusions", exclusion(at(10, 0), at(10, 10)))), "$.id");
        int period = JsonPath.read(text(send("POST", "/api/clients/billed", BILL).andExpect(jsonPath("$.seconds").value(3000))), "$.id");
        read("/api/clients/exclusions/preview?from=" + at(10, 20) + "&to=" + at(10, 30)).andExpect(jsonPath("$.billed").value(true));
        send("POST", "/api/clients/exclusions", exclusion(at(10, 20), at(10, 30))).andExpect(status().isConflict());
        send("DELETE", "/api/clients/exclusions/" + early, "").andExpect(status().isConflict());
        int later = JsonPath.read(text(send("POST", "/api/clients/exclusions", exclusion(at(11, 40), at(11, 50))).andExpect(status().isOk())), "$.id");
        send("DELETE", "/api/clients/exclusions/" + later, "").andExpect(status().isNoContent());
        send("DELETE", "/api/clients/billed/" + period, "").andExpect(status().isNoContent());
        send("DELETE", "/api/clients/exclusions/" + early, "").andExpect(status().isNoContent());
        read(STATEMENT).andExpect(jsonPath("$.seconds").value(3600));
    }

    @Test
    void anAddedEntryIsChangedAndDeletedWithExactUndo() throws Exception {
        String entry = "{\"title\":\"%s\",\"client\":\"%s\",\"project\":null,\"from\":\"%s\",\"to\":\"%s\"}";
        send("POST", "/api/clients/entries", entry.formatted("Visit", "Acme", at(13, 0), at(14, 0))).andExpect(status().isOk());
        String before = text(read(LOG));
        String nextDay = "/api/clients/report?from=2026-03-08&to=2026-03-08";
        read(nextDay).andExpect(jsonPath("$.totalSeconds").value(0));
        String path = "/api/clients/entries/" + JsonPath.<List<Integer>>read(before, "$[?(@.entryId)].entryId").getFirst();

        String undo = text(send("DELETE", path, "").andExpect(status().isOk()));
        read(LOG).andExpect(jsonPath("$[?(@.entryId)]").isEmpty());
        send("DELETE", path, "").andExpect(status().isNotFound());
        send("POST", "/api/clients/entries/undo", undo).andExpect(status().isNoContent());
        assertThat(text(read(LOG))).isEqualTo(before);

        send("PUT", path, entry.formatted("Call", "Globex", at(11, 0), at(14, 0))).andExpect(status().isConflict());
        String shifted = text(send("PUT", path, entry.formatted("Call", "Globex", at(13, 30), at(14, 30))).andExpect(status().isOk()));
        send("POST", "/api/clients/entries/undo", shifted).andExpect(status().isNoContent());
        assertThat(text(read(LOG))).isEqualTo(before);
        String nextDayTime = Instant.parse(at(13, 0)).plusSeconds(86400).toString();
        String moved = text(send("PUT", path, entry.formatted("Call", "Globex", nextDayTime, Instant.parse(nextDayTime).plusSeconds(1800)))
            .andExpect(status().isOk()));
        read(nextDay).andExpect(jsonPath("$.clients[0].client").value("Globex")).andExpect(jsonPath("$.totalSeconds").value(1800));
        read("/api/clients/report?" + DAY).andExpect(jsonPath("$.totalSeconds").value(7200));
        send("POST", "/api/clients/entries/undo", moved).andExpect(status().isNoContent());
        assertThat(text(read(LOG))).isEqualTo(before);
        read(nextDay).andExpect(jsonPath("$.totalSeconds").value(0));

        send("POST", "/api/clients/billed", BILL).andExpect(status().isOk());
        send("PUT", path, entry.formatted("Call", "Acme", at(13, 0), at(14, 0))).andExpect(status().isConflict());
        send("DELETE", path, "").andExpect(status().isConflict());
    }

    private static String on(String date, int hour) {
        return LocalDate.parse(date).atTime(LocalTime.of(hour, 0)).atZone(ZoneId.systemDefault()).toInstant().toString();
    }

    private String add(String title, String date, int from, int to) throws Exception {
        return text(send("POST", "/api/clients/entries", "{\"title\":\"%s\",\"client\":\"Acme\",\"from\":\"%s\",\"to\":\"%s\"}"
            .formatted(title, on(date, from), on(date, to))).andExpect(status().isOk()));
    }

    private int bill(String from, String to) throws Exception {
        return JsonPath.read(text(send("POST", "/api/clients/billed", "{\"client\":\"Acme\",\"from\":\"%s\",\"to\":\"%s\",\"dayStartHour\":0,\"rounding\":0,\"currency\":\"€\"}"
            .formatted(from, to)).andExpect(status().isOk())), "$.id");
    }

    @Test
    void aBilledAmountIsTheSameInEveryRange() throws Exception {
        String january = "/api/clients/billing?from=2026-01-01&to=2026-01-31&currency=€";
        String statement = "/api/clients/statement?client=Acme&from=2026-01-01&to=2026-01-31&currency=€";
        add("Cart", "2026-01-05", 8, 18);
        bill("2026-01-01", "2026-01-15");
        profile("100", "120");
        add("Checkout", "2026-01-20", 8, 13);
        read(january).andExpect(jsonPath("$.totals[0].amount").value(1400.0)).andExpect(jsonPath("$.totals[0].billedAmount").value(900.0))
            .andExpect(jsonPath("$.totals[0].openAmount").value(500.0)).andExpect(jsonPath("$.clients[0].amount").value(1400.0))
            .andExpect(jsonPath("$.clients[0].billed").isEmpty()).andExpect(jsonPath("$.rows[0].billedParts.length()").value(1));
        read(statement).andExpect(jsonPath("$.net").value(1400.0)).andExpect(jsonPath("$.lines[0].rate").value(90.0))
            .andExpect(jsonPath("$.uniformRate").value(false)).andExpect(jsonPath("$.billedId").isEmpty());
        read(statement + "&rounding=240&rate=200").andExpect(jsonPath("$.lines[0].amount").value(900.0)).andExpect(jsonPath("$.lines[1].amount").value(1600.0));
        read(statement.replace("01-31", "01-15")).andExpect(jsonPath("$.net").value(900.0));

        bill("2026-01-16", "2026-01-31");
        profile("300", "120");
        read(january).andExpect(jsonPath("$.totals[0].amount").value(1400.0)).andExpect(jsonPath("$.totals[0].openAmount").value(0.0));
    }

    @Test
    void aBilledPeriodKeepsItsCurrency() throws Exception {
        String profile = "{\"client\":\"Acme\",\"rate\":90,\"archived\":false,\"currency\":\"%s\"}";
        String statement = "/api/clients/statement?client=Acme&from=2026-01-01&to=2026-01-31&currency=£";
        String billing = "/api/clients/billing?from=2026-01-01&to=2026-02-28&currency=£";
        send("PUT", "/api/clients/profiles", profile.formatted("€")).andExpect(status().isNoContent());
        add("Cart", "2026-01-05", 8, 18);
        add("Checkout", "2026-02-05", 8, 10);
        bill("2026-01-01", "2026-01-31");
        send("PUT", "/api/clients/profiles", profile.formatted("$")).andExpect(status().isNoContent());
        String invoice = """
            {"number":"C-1","bill":{"client":"Acme","from":"2026-01-01","to":"2026-01-31","dayStartHour":0,"rounding":0},"issuedOn":"2026-02-01",
             "dueOn":"2026-02-15","net":900,"tax":171,"taxPercent":19,"currency":"%s","page":"x"}""";
        send("POST", "/api/invoices", invoice.formatted("$")).andExpect(status().isConflict());
        send("POST", "/api/invoices", invoice.formatted("€")).andExpect(status().isOk());
        for (String write : List.of("UPDATE billed_periods SET currency = currency", "UPDATE billed_periods SET currency = NULL")) {
            database.sql(write).update();
            read(statement).andExpect(jsonPath("$.currency").value("€"));
            read(billing).andExpect(jsonPath("$.totals[0].currency").value("€")).andExpect(jsonPath("$.totals[0].billedAmount").value(900.0))
                .andExpect(jsonPath("$.totals[1].currency").value("$")).andExpect(jsonPath("$.totals[1].openAmount").value(180.0))
                .andExpect(jsonPath("$.clients[0].amount").value(180.0)).andExpect(jsonPath("$.clients[0].mixedCurrency").value(true));
        }
    }

    @Test
    void aBilledPeriodKeepsItsDayStart() throws Exception {
        String statement = "/api/clients/statement?client=Acme&from=2026-01-01&to=%s&dayStartHour=4&currency=€";
        add("New year", "2026-01-01", 1, 3);
        add("Cart", "2026-01-05", 8, 18);
        add("Night", "2026-02-01", 1, 3);
        bill("2026-01-01", "2026-01-31");
        read(statement.formatted("2026-01-31")).andExpect(jsonPath("$.net").value(1080.0)).andExpect(jsonPath("$.lines[0].date").value("2026-01-01"))
            .andExpect(jsonPath("$.lines.length()").value(2));
        read(statement.formatted("2026-02-28")).andExpect(jsonPath("$.net").value(1260.0));
        read("/api/clients/billing?from=2026-01-01&to=2026-02-28&dayStartHour=4&currency=€").andExpect(jsonPath("$.totals[0].billedAmount").value(1080.0))
            .andExpect(jsonPath("$.totals[0].openAmount").value(180.0));
    }

    @Test
    void anUndoCannotTouchBilledExcludedOrTrackedTime() throws Exception {
        String undoPath = "/api/clients/entries/undo";
        String added = add("Visit", "2026-01-10", 9, 10);
        int id = JsonPath.read(added, "$.ids[0]");
        send("PUT", "/api/clients/entries/" + id, "{\"title\":\"Visit\",\"client\":\"Acme\",\"from\":\"%s\",\"to\":\"%s\"}"
            .formatted(on("2026-02-10", 9), on("2026-02-10", 10))).andExpect(status().isOk());
        String february = "/api/clients/statement?client=Acme&from=2026-02-01&to=2026-02-28";
        int period = bill("2026-02-01", "2026-02-28");
        String entry = "{\"ids\":[],\"breaks\":[],\"blocks\":[],\"entries\":[{\"id\":%d,\"title\":\"x\",\"from\":\"%s\",\"to\":\"%s\"}]}";
        send("POST", undoPath, added).andExpect(status().isConflict());
        send("POST", undoPath, "{\"ids\":[%d],\"breaks\":[],\"blocks\":[]}".formatted(id)).andExpect(status().isConflict());
        send("POST", undoPath, entry.formatted(id, on("2026-01-10", 9), on("2026-01-10", 10))).andExpect(status().isConflict());
        read(february).andExpect(jsonPath("$.seconds").value(3600));

        send("DELETE", "/api/clients/billed/" + period, "").andExpect(status().isNoContent());
        int exclusion = JsonPath.read(text(send("POST", "/api/clients/exclusions", exclusion(on("2026-02-10", 9), on("2026-02-10", 10)))), "$.id");
        send("POST", undoPath, added).andExpect(status().isConflict());
        send("DELETE", "/api/clients/exclusions/" + exclusion, "").andExpect(status().isNoContent());
        read(february).andExpect(jsonPath("$.seconds").value(3600));

        long tracked = sessions.findSessionsOverlapping(Instant.parse(at(10, 0)), Instant.parse(at(10, 1))).getFirst().getId();
        String before = text(read(LOG));
        send("POST", undoPath, entry.formatted(tracked, on("2026-01-11", 9), on("2026-01-11", 10))).andExpect(status().isNotFound());
        send("POST", undoPath, "{\"ids\":[%d],\"breaks\":[],\"blocks\":[]}".formatted(tracked)).andExpect(status().isNotFound());
        assertThat(text(read(LOG))).isEqualTo(before);
    }

    @Test
    void aTitleCannotChangeBilledTime() throws Exception {
        String reviews = text(read("/api/reviews?date=2026-03-07"));
        String review = "/api/reviews/" + JsonPath.<List<String>>read(reviews, "$..blockKey").getFirst() + "?date=2026-03-07";
        int period = JsonPath.read(text(send("POST", "/api/clients/billed", BILL)), "$.id");
        String before = text(read(STATEMENT));
        read(LOG).andExpect(jsonPath("$[0].billed").value(true)).andExpect(jsonPath("$[2].billed").doesNotExist());
        send("PUT", review, "{\"title\":\"Checkout\"}").andExpect(status().isConflict());
        send("PUT", review, "{\"title\":\"\",\"description\":\"Notes\"}").andExpect(status().isOk());
        LocalDate day = LocalDate.of(2026, 3, 7);
        var session = stats.getFocusSessions(day, ZoneId.systemDefault(), Instant.now(), 0).getFirst();
        sessionReviews.upsertAiInsight("", day, session, "AI title", "AI text", "model");
        assertThat(text(read(STATEMENT))).isEqualTo(before);

        send("DELETE", "/api/clients/billed/" + period, "").andExpect(status().isNoContent());
        send("PUT", review, "{\"title\":\"Checkout\"}").andExpect(status().isOk());
        read(STATEMENT).andExpect(jsonPath("$.lines[0].descriptions[0]").value("Checkout"));
    }

    @Test
    void wrongInputIsABadRequest() throws Exception {
        for (String path : List.of("/api/clients/exclusions/preview?from=-300000-01-01T00:00:00Z&to=-300000-01-02T00:00:00Z",
            "/api/clients/exclusions/preview?from=2026-01-01T00:00:00Z&to=2026-03-01T00:00:00Z",
            "/api/clients/timesheet/day?date=%2B999999-12-31", "/api/clients/statement?client=Acme&from=%2B999999999-12-31&to=%2B999999999-12-31",
            STATEMENT + "&rate=1e1000000000", STATEMENT + "&rate=1e-1000000000", STATEMENT.replace("taxPercent=19", "taxPercent=1e1000000000"),
            "/api/stats/interruptors/range?from=2020-01-01&to=2026-01-01")) {
            assertThat(mockMvc.perform(request(HttpMethod.GET, java.net.URI.create(path.replace("€", "x")))).andReturn().getResponse().getStatus()).as(path).isEqualTo(400);
        }
        send("POST", "/api/clients/entries/undo", "{}").andExpect(status().isBadRequest());
        send("POST", "/api/clients/entries/undo", "{\"ids\":[],\"breaks\":[],\"blocks\":[],\"entries\":[{\"id\":1,\"title\":\"x\",\"from\":\"%s\",\"to\":\"%s\"}]}"
            .formatted(at(14, 0), at(13, 0))).andExpect(status().isBadRequest());
        send("PUT", "/api/clients/profiles", "{\"client\":\"Acme\",\"rate\":100000000,\"archived\":false}").andExpect(status().isBadRequest());
        send("PUT", "/api/clients/profiles", "{\"client\":\"Acme\",\"archived\":false,\"projectRates\":{\"Shop\":1e30}}").andExpect(status().isBadRequest());
        send("POST", "/api/clients/billed", BILL.replace("\"rounding\":15", "\"rate\":-1")).andExpect(status().isBadRequest());
        send("POST", "/api/clients/billed", BILL.replace("\"rounding\":15", "\"rounding\":-15")).andExpect(status().isBadRequest());
    }

    @Test
    void aRulePreviewCountsTheDays() throws Exception {
        send("POST", "/api/clients/rules/preview", """
            {"from":"2026-03-01","to":"2026-03-07","dayStartHour":0,"rules":[{"client":"Globex","keyword":"holiday"},{"client":"Globex","keyword":"nothing"}]}
            """).andExpect(jsonPath("$[0].days").value(1)).andExpect(jsonPath("$[1].days").value(0));
    }
}
