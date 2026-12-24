package com.abhinavgpt.server;

import com.abhinavgpt.server.repository.AppSessionRepository;
import com.abhinavgpt.server.repository.BilledPeriodRepository;
import com.abhinavgpt.server.repository.ClientBlockRepository;
import com.abhinavgpt.server.repository.ClientRuleRepository;
import com.abhinavgpt.server.repository.TitleEventRepository;
import com.jayway.jsonpath.JsonPath;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.request;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig.class)
class ClientBillingIntegrationTest {

    private static final String DAY = "from=2026-03-07&to=2026-03-07";

    @Autowired private MockMvc mockMvc;
    @Autowired private AppSessionRepository sessions;
    @Autowired private TitleEventRepository titles;
    @Autowired private ClientRuleRepository rules;
    @Autowired private ClientBlockRepository blocks;
    @Autowired private BilledPeriodRepository billed;

    @BeforeEach
    void recordADay() throws Exception {
        sessions.deleteAll();
        titles.deleteAll();
        rules.deleteAll();
        blocks.deleteAll();
        billed.deleteAll();
        send("PUT", "/api/settings/billing", "{\"enabled\":true}");
        send("POST", "/api/clients/rules", "[{\"client\":\"Acme\",\"project\":\"Shop\",\"keyword\":\"acme\"}]");
        record("editor", "acme cart", 10, 0);
        record("editor", "acme notes", 10, 30);
        record("reader", "holiday plan", 11, 0);
        send("POST", "/api/events/close", "{\"timestamp\":\"" + at(12, 0) + "\"}");
    }

    private static String at(int hour, int minute) {
        return LocalDate.of(2026, 3, 7).atTime(LocalTime.of(hour, minute)).atZone(ZoneId.systemDefault()).toInstant().toString();
    }

    private ResultActions send(String method, String path, String body) throws Exception {
        return mockMvc.perform(request(HttpMethod.valueOf(method), path).contentType(MediaType.APPLICATION_JSON).content(body));
    }

    private void record(String app, String title, int hour, int minute) throws Exception {
        send("POST", "/api/events", "{\"appName\":\"%s\",\"bundleId\":\"%s\",\"windowTitle\":\"%s\",\"timestamp\":\"%s\"}"
            .formatted(app, app, title, at(hour, minute))).andExpect(status().isOk());
    }

    private void expectSeconds(String client, int seconds) throws Exception {
        mockMvc.perform(get("/api/clients/report?" + DAY))
            .andExpect(jsonPath("$.clients[?(@.client == '" + client + "')].seconds",
                org.hamcrest.Matchers.hasItem(seconds)));
    }

    @Test
    void aBilledPeriodKeepsItsHoursUntilItIsReopened() throws Exception {
        String bill = "{\"client\":\"Acme\",\"from\":\"2026-03-07\",\"to\":\"2026-03-07\",\"dayStartHour\":0}";
        String period = send("POST", "/api/clients/billed", bill).andExpect(status().isOk())
            .andExpect(jsonPath("$.seconds").value(3600)).andReturn().getResponse().getContentAsString();
        send("POST", "/api/clients/billed", bill).andExpect(status().isConflict());

        send("POST", "/api/clients/rules", "[{\"client\":\"Globex\",\"keyword\":\"acme cart\"},{\"client\":\"Acme\",\"keyword\":\"holiday\"}]");
        expectSeconds("Acme", 3600);
        mockMvc.perform(get("/api/clients/report?" + DAY)).andExpect(jsonPath("$.unmatchedSeconds").value(3600));
        String range = "[{\"from\":\"%s\",\"to\":\"%s\",\"client\":\"%s\"}]";
        send("PUT", "/api/clients/blocks", range.formatted(at(10, 0), at(10, 10), "Globex")).andExpect(status().isConflict());
        send("PUT", "/api/clients/blocks", range.formatted(at(11, 0), at(11, 10), "Acme")).andExpect(status().isConflict());
        send("PUT", "/api/clients/blocks", range.formatted(at(11, 0), at(11, 10), "Globex")).andExpect(status().isOk());

        send("DELETE", "/api/clients/billed/" + JsonPath.read(period, "$.id"), "").andExpect(status().isNoContent());
        expectSeconds("Globex", 1800 + 600);
        expectSeconds("Acme", 1800);
        expectSeconds("Acme", 3000);
    }

    @Test
    void addedTimeFillsOnlyFreeTimeAndUndoRestoresTheBreak() throws Exception {
        send("POST", "/api/events/idle", "{\"startedAt\":\"" + at(12, 0) + "\",\"endedAt\":\"" + at(13, 0) + "\"}");
        String log = "/api/clients/log?date=2026-03-07";
        String before = mockMvc.perform(get(log)).andReturn().getResponse().getContentAsString().replaceAll("\"breakId\":\\d+", "");
        String entry = "{\"title\":\"Visit\",\"client\":\"Acme\",\"from\":\"%s\",\"to\":\"%s\",\"fillGaps\":%s}";
        send("POST", "/api/clients/entries", entry.formatted(at(11, 30), at(12, 30), false)).andExpect(status().isConflict());
        String undo = send("POST", "/api/clients/entries", entry.formatted(at(11, 30), at(12, 30), true)).andExpect(status().isOk())
            .andReturn().getResponse().getContentAsString();
        expectSeconds("Acme", 1800);
        mockMvc.perform(get("/api/clients/timesheet?client=Acme&" + DAY))
            .andExpect(jsonPath("$[?(@.project == 'Shop')].seconds").value(3600))
            .andExpect(jsonPath("$[*].descriptions[*]", org.hamcrest.Matchers.hasItem("Visit")));
        send("POST", "/api/clients/entries/undo", undo).andExpect(status().isNoContent());
        String after = mockMvc.perform(get(log)).andReturn().getResponse().getContentAsString().replaceAll("\"breakId\":\\d+", "");
        org.assertj.core.api.Assertions.assertThat(after).isEqualTo(before);
    }

    @Test
    void aSessionTitleSurvivesANewCategory() throws Exception {
        String reviews = mockMvc.perform(get("/api/reviews?date=2026-03-07")).andReturn().getResponse().getContentAsString();
        send("PUT", "/api/reviews/" + JsonPath.read(reviews, "$[0].blockKey") + "?date=2026-03-07", "{\"title\":\"Cart fix\"}").andExpect(status().isOk());
        send("PUT", "/api/categories/assignments", "[{\"kind\":\"app\",\"name\":\"editor\",\"category\":\"Writing\"}]").andExpect(status().is2xxSuccessful());
        mockMvc.perform(get("/api/reviews?date=2026-03-07")).andExpect(jsonPath("$[?(@.title == 'Cart fix')].startTime").value("10:00"));
        send("PUT", "/api/categories/assignments", "[{\"kind\":\"app\",\"name\":\"editor\",\"category\":\"Other\"}]");
    }

    @Test
    void aProjectRulePreviewShowsTheTimeItMoves() throws Exception {
        send("POST", "/api/clients/rules/preview", """
            {"from":"2026-03-07","to":"2026-03-07","dayStartHour":0,"rules":[{"client":"Acme","project":"Checkout","keyword":"acme cart"}]}
            """).andExpect(jsonPath("$[0].seconds").value(1800)).andExpect(jsonPath("$[0].movedSeconds").value(0));
    }

    @Test
    void theReservedNameIsNeverAClient() throws Exception {
        send("POST", "/api/clients/rules", "[{\"client\":\"not client work\",\"keyword\":\"holiday\"}]")
            .andExpect(jsonPath("$[?(@.keyword == 'holiday')].client").value("Internal"));
        send("PUT", "/api/clients/blocks", "[{\"from\":\"%s\",\"to\":\"%s\",\"client\":\"internal\"}]".formatted(at(10, 0), at(10, 10)))
            .andExpect(status().isOk());
        expectSeconds("Internal", 3600 + 600);
    }

    @Test
    void timeWithoutRecordedWorkCannotGetAClient() throws Exception {
        String body = "[{\"from\":\"%s\",\"to\":\"%s\",\"client\":\"Acme\"}]";
        send("PUT", "/api/clients/blocks", body.formatted(at(14, 0), at(15, 0))).andExpect(status().isConflict());
        send("PUT", "/api/clients/blocks", body.formatted(at(11, 30), at(15, 0))).andExpect(status().isOk());
    }

    @Test
    void searchFindsRecordedTimeWithItsLastDay() throws Exception {
        mockMvc.perform(get("/api/clients/search?text=plan holi&from=2026-01-01&to=2026-04-01"))
            .andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].lastDate").value("2026-03-07"))
            .andExpect(jsonPath("$[0].seconds").value(3600));
    }

    @Test
    void twoPartsOfABreakAreUndoneInOrder() throws Exception {
        send("POST", "/api/events/idle", "{\"startedAt\":\"" + at(12, 0) + "\",\"endedAt\":\"" + at(13, 0) + "\"}");
        String id = String.valueOf((int) JsonPath.<java.util.List<Integer>>read(mockMvc.perform(get("/api/clients/log?date=2026-03-07"))
            .andReturn().getResponse().getContentAsString(), "$[?(@.away == true)].breakId").getFirst());
        String part = "{\"title\":%s,\"from\":\"%s\",\"to\":\"%s\"}";
        send("PUT", "/api/clients/breaks/" + id, part.formatted("\"Call\"", at(12, 5), at(12, 20))).andExpect(status().isOk());
        send("PUT", "/api/clients/breaks/" + id, part.formatted("null", at(12, 5), at(12, 20))).andExpect(status().isOk());
        send("PUT", "/api/clients/breaks/999999", part.formatted("\"Call\"", at(12, 5), at(12, 20))).andExpect(status().isOk());
        mockMvc.perform(get("/api/clients/log?date=2026-03-07")).andExpect(jsonPath("$[?(@.detail == 'Call')].seconds").value(900));
    }

    @Test
    void undoOfAReopenedPeriodFixesTheSameHours() throws Exception {
        String bill = "{\"client\":\"Acme\",\"project\":%s,\"from\":\"2026-03-07\",\"to\":\"2026-03-07\",\"dayStartHour\":0,\"rate\":85.5,\"rounding\":15}";
        send("POST", "/api/clients/billed", bill.formatted("\"\"")).andExpect(status().isConflict());
        int id = JsonPath.read(send("POST", "/api/clients/billed", bill.formatted("\"Shop\"")).andExpect(jsonPath("$.seconds").value(3600))
            .andExpect(jsonPath("$.rate").value(85.5)).andReturn().getResponse().getContentAsString(), "$.id");
        send("POST", "/api/clients/billed", bill.formatted("null")).andExpect(status().isConflict());
        send("DELETE", "/api/clients/billed/" + id, "").andExpect(status().isNoContent());
        send("POST", "/api/clients/rules", "[{\"client\":\"Globex\",\"keyword\":\"acme cart\"},{\"client\":\"Acme\",\"project\":\"Shop\",\"keyword\":\"holiday\"}]");
        expectSeconds("Acme", 1800 + 3600);
        send("POST", "/api/clients/billed/" + id + "/restore", "").andExpect(jsonPath("$.seconds").value(3600));
        expectSeconds("Acme", 3600);
        send("DELETE", "/api/clients/billed/" + id, "");
        send("PUT", "/api/clients/blocks", "[{\"from\":\"%s\",\"to\":\"%s\",\"client\":\"Globex\"}]".formatted(at(10, 0), at(10, 10))).andExpect(status().isOk());
        send("POST", "/api/clients/billed/" + id + "/restore", "").andExpect(status().isConflict());
    }

    @Test
    void aWrittenDescriptionStaysOnItsDayAndProject() throws Exception {
        String note = "{\"client\":\"Acme\",\"project\":\"Shop\",\"date\":\"2026-03-07\",\"note\":\"%s\"}";
        String sheet = "/api/clients/timesheet?client=Acme&project=Shop&" + DAY;
        send("PUT", "/api/clients/timesheet/note", note.formatted("Built the cart")).andExpect(status().isNoContent());
        mockMvc.perform(get(sheet)).andExpect(jsonPath("$[0].note").value("Built the cart")).andExpect(jsonPath("$[0].seconds").value(3600));
        send("PUT", "/api/clients/timesheet/note", note.formatted("")).andExpect(status().isNoContent());
        mockMvc.perform(get(sheet)).andExpect(jsonPath("$[0].note").doesNotExist());
        mockMvc.perform(get("/api/clients/timesheet?client=Acme&project=&" + DAY)).andExpect(jsonPath("$.length()").value(0));
    }

    @Test
    void anInvoiceKeepsItsPageAndCannotUseANumberTwice() throws Exception {
        String invoice = """
            {"number":"%s","bill":{"client":"Acme","from":"2026-03-07","to":"2026-03-07","dayStartHour":0,"rate":85,"rounding":0},
             "issuedOn":"2026-03-08","dueOn":"2026-03-22","net":85.00,"tax":16.15,"taxPercent":19,"currency":"€","page":"<h1>Invoice</h1>"}
            """;
        int id = JsonPath.read(send("POST", "/api/invoices", invoice.formatted("2026-1")).andExpect(status().isOk()).andReturn().getResponse().getContentAsString(), "$.id");
        send("POST", "/api/invoices", invoice.formatted("2026-1")).andExpect(status().isConflict());
        send("POST", "/api/invoices", invoice.formatted("2026-2")).andExpect(status().isConflict());
        send("PUT", "/api/clients/timesheet/note", "{\"client\":\"Acme\",\"project\":\"Shop\",\"date\":\"2026-03-07\",\"note\":\"New\"}").andExpect(status().isConflict());
        mockMvc.perform(get("/api/invoices/" + id + "/page")).andExpect(jsonPath("$.page").value("<h1>Invoice</h1>"));
        send("PUT", "/api/invoices/" + id, "{\"paidOn\":\"2026-03-20\",\"canceled\":false}").andExpect(jsonPath("$.paidOn").value("2026-03-20"));
        send("PUT", "/api/invoices/" + id, "{\"paidOn\":null,\"canceled\":true}").andExpect(jsonPath("$.canceled").value(true));
        mockMvc.perform(get("/api/clients/billed")).andExpect(jsonPath("$.length()").value(0));
        send("PUT", "/api/invoices/" + id, "{\"paidOn\":null,\"canceled\":false}").andExpect(status().isOk());
        mockMvc.perform(get("/api/clients/billed")).andExpect(jsonPath("$[0].seconds").value(3600));
        send("DELETE", "/api/invoices/" + id, "").andExpect(status().isNoContent());
        mockMvc.perform(get("/api/clients/billed")).andExpect(jsonPath("$.length()").value(0));
    }

    @Autowired private com.abhinavgpt.server.service.EventService events;

    @Test
    void aServerRestartKeepsAWindowThatIsStillOpen() throws Exception {
        for (int minutes : new int[]{2, 40}) {
            java.time.Instant start = java.time.Instant.now().minusSeconds(minutes * 60L);
            send("POST", "/api/events", "{\"appName\":\"live\",\"bundleId\":\"live\",\"windowTitle\":\"x\",\"timestamp\":\"" + start + "\"}");
            events.closeOrphanedSessions();
            org.assertj.core.api.Assertions.assertThat(sessions.readActiveSession().isPresent()).isEqualTo(minutes == 2);
            sessions.deleteAll();
        }
    }
}
