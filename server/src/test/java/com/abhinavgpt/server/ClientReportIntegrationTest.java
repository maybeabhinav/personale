package com.abhinavgpt.server;

import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.repository.AppSessionRepository;
import com.abhinavgpt.server.repository.BrowserEventRepository;
import com.abhinavgpt.server.repository.CategoryMappingRepository;
import com.abhinavgpt.server.repository.ClientBlockRepository;
import com.abhinavgpt.server.repository.ClientRuleRepository;
import com.abhinavgpt.server.repository.TitleEventRepository;
import com.abhinavgpt.server.repository.TrackingRuleRepository;
import com.abhinavgpt.server.service.SessionReviewService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig.class)
class ClientReportIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired private AppSessionRepository sessions;
    @Autowired private BrowserEventRepository pages;
    @Autowired private TitleEventRepository titles;
    @Autowired private ClientRuleRepository clientRules;
    @Autowired private ClientBlockRepository blocks;
    @Autowired private TrackingRuleRepository trackingRules;
    @Autowired private CategoryMappingRepository appCategories;

    @BeforeEach
    void setUp() {
        sessions.deleteAll();
        pages.deleteAll();
        titles.deleteAll();
        clientRules.deleteAll();
        blocks.deleteAll();
        trackingRules.deleteAll();
    }

    private static String at(int hour, int minute) {
        return LocalDate.of(2026, 3, 7).atTime(LocalTime.of(hour, minute))
            .atZone(ZoneId.systemDefault()).toInstant().toString();
    }

    private ResultActions send(String path, String json) throws Exception {
        return mockMvc.perform(post(path).contentType(MediaType.APPLICATION_JSON).content(json));
    }

    private void open(String app, String title, String time) throws Exception {
        send("/api/events", """
            {"appName":"%s","bundleId":"%s","windowTitle":"%s","timestamp":"%s"}
            """.formatted(app, app, title, time)).andExpect(status().isOk());
    }

    private void title(String app, String title, String time) throws Exception {
        send("/api/events/title", """
            {"bundleId":"%s","windowTitle":"%s","timestamp":"%s"}
            """.formatted(app, title, time)).andExpect(status().isOk());
    }

    private void page(String domain, String title, String time) throws Exception {
        send("/api/events/browser", """
            {"domain":"%s","title":"%s","url":"https://%s/","browser":"unknown","timestamp":"%s"}
            """.formatted(domain, title, domain, time)).andExpect(status().isOk());
    }

    private void close(String time) throws Exception {
        send("/api/events/close", """
            {"timestamp":"%s"}
            """.formatted(time)).andExpect(status().isOk());
    }

    private ResultActions report() throws Exception {
        return mockMvc.perform(get("/api/clients/report").param("from", "2026-03-07").param("to", "2026-03-07"));
    }

    @Test
    void previewShowsWhatARuleWouldGainAndTakeFromOthers() throws Exception {
        open("foot", "acme website", at(10, 0));
        title("foot", "acme website for globex", at(10, 20));
        title("foot", "notes", at(10, 30));
        close(at(11, 0));
        send("/api/clients/rules", """
            [{"client":"Acme","keyword":"acme"}]
            """).andExpect(status().isOk());

        send("/api/clients/rules/preview", """
            {"from":"2026-03-07","to":"2026-03-07","dayStartHour":0,"rules":[
              {"client":"Globex","keyword":"globex"},{"client":"Globex","keyword":"acme website"},
              {"client":"Globex","keyword":"notes"},{"client":"Acme","keyword":"website"}]}
            """)
            .andExpect(status().isOk())
            .andExpect(jsonPath("$[0].seconds").value(0))
            .andExpect(jsonPath("$[0].tie.seconds").value(600))
            .andExpect(jsonPath("$[0].tie.rules[0].client").value("Acme"))
            .andExpect(jsonPath("$[1].seconds").value(1800))
            .andExpect(jsonPath("$[1].movedSeconds").value(1800))
            .andExpect(jsonPath("$[2].seconds").value(1800))
            .andExpect(jsonPath("$[2].movedSeconds").value(0))
            .andExpect(jsonPath("$[3].seconds").value(0));
        assertThat(clientRules.findAllSorted()).hasSize(1);
    }

    @Test
    void aFinishedDayChangesWhenLateEventsOrNewCategoriesArrive() throws Exception {
        open("unknown-app", "draft", at(10, 0));
        close(at(10, 30));
        apps().andExpect(jsonPath("$[0].seconds").value(1800)).andExpect(jsonPath("$[0].category").value("Other"));

        open("unknown-app", "draft", at(12, 0));
        close(at(12, 10));
        apps().andExpect(jsonPath("$[0].seconds").value(2400));

        mockMvc.perform(put("/api/categories/assignments").contentType(MediaType.APPLICATION_JSON).content("""
            [{"kind":"app","name":"unknown-app","category":"Writing"}]
            """)).andExpect(status().isNoContent());
        apps().andExpect(jsonPath("$[0].category").value("Writing"));
        mockMvc.perform(get("/api/stats/range").param("from", "2026-03-07").param("to", "2026-03-07"))
            .andExpect(jsonPath("$.days[0].categories[0].category").value("Writing"));
        appCategories.findByBundleId("unknown-app").ifPresent(appCategories::delete);
    }

    @Test
    void aClientOpensToItsActivitiesAndTheLogNamesTheClient() throws Exception {
        open("editor", "acme cart", at(10, 0));
        title("editor", "notes", at(10, 30));
        close(at(11, 0));
        send("/api/clients/rules", """
            [{"client":"Acme","keyword":"acme"}]
            """).andExpect(status().isOk());
        mockMvc.perform(get("/api/clients/activities?client=Acme&from=2026-03-07&to=2026-03-07"))
            .andExpect(jsonPath("$.length()").value(1))
            .andExpect(jsonPath("$[0].detail").value("acme cart"))
            .andExpect(jsonPath("$[0].keyword").value("acme"))
            .andExpect(jsonPath("$[0].lastDate").value("2026-03-07"))
            .andExpect(jsonPath("$[0].seconds").value(1800));
        mockMvc.perform(get("/api/clients/log?date=2026-03-07"))
            .andExpect(jsonPath("$.length()").value(2))
            .andExpect(jsonPath("$[0].client").value("Acme"))
            .andExpect(jsonPath("$[1].client").isEmpty())
            .andExpect(jsonPath("$[1].time").value("10:30:00"));
    }

    @Test
    void oneBlockOfTimeBelongsToAClientAgainstTheRulesUntilItIsCleared() throws Exception {
        open("foot", "htop acme", at(10, 0));
        close(at(12, 0));
        send("/api/clients/rules", """
            [{"client":"Acme","keyword":"acme"}]
            """).andExpect(status().isOk());
        assignBlock(at(10, 30), at(11, 30), "\"Globex\"").andExpect(jsonPath("$.length()").value(0));
        clientSeconds("Acme", 3600);
        clientSeconds("Globex", 3600);
        mockMvc.perform(get("/api/clients/log?date=2026-03-07")).andExpect(jsonPath("$.length()").value(3));
        assignBlock(at(11, 0), at(12, 0), "\"Initech\"")
            .andExpect(jsonPath("$[0].client").value("Globex")).andExpect(jsonPath("$.length()").value(1));
        clientSeconds("Globex", 1800);
        clientSeconds("Initech", 3600);
        mockMvc.perform(put("/api/clients/name").contentType(MediaType.APPLICATION_JSON)
            .content("{\"from\":\"Globex\",\"to\":\"acme\"}")).andExpect(status().isConflict());
        mockMvc.perform(put("/api/clients/name").contentType(MediaType.APPLICATION_JSON)
            .content("{\"from\":\"Globex\",\"to\":\"Umbrella\"}")).andExpect(status().isNoContent());
        clientSeconds("Umbrella", 1800);
        mockMvc.perform(put("/api/clients/name").contentType(MediaType.APPLICATION_JSON)
            .content("{\"from\":\"Acme\",\"to\":\"umbrella\"}")).andExpect(status().isConflict());
        mockMvc.perform(put("/api/clients/name").contentType(MediaType.APPLICATION_JSON)
            .content("{\"from\":\"Acme\",\"to\":\"Internal\"}")).andExpect(status().isConflict());
        assignBlock(at(10, 0), at(12, 0), "null").andExpect(jsonPath("$.length()").value(2));
        clientSeconds("Acme", 7200);
    }

    private ResultActions assignBlock(String from, String to, String client) throws Exception {
        return mockMvc.perform(put("/api/clients/blocks").contentType(MediaType.APPLICATION_JSON).content("""
            [{"from":"%s","to":"%s","client":%s}]
            """.formatted(from, to, client))).andExpect(status().isOk());
    }

    private void clientSeconds(String client, int seconds) throws Exception {
        report().andExpect(jsonPath("$.clients[?(@.client == '" + client + "')].seconds").value(seconds));
    }

    @Test
    void partOfALongBreakBecomesWorkAndTheRestStaysABreak() throws Exception {
        send("/api/events/idle", """
            {"startedAt":"%s","endedAt":"%s"}
            """.formatted(at(9, 0), at(15, 0)));
        String log = "/api/clients/log?date=2026-03-07";
        String body = mockMvc.perform(get(log)).andExpect(jsonPath("$[0].seconds").value(21600)).andReturn().getResponse().getContentAsString();
        int id = com.jayway.jsonpath.JsonPath.read(body, "$[0].breakId");
        String range = ",\"from\":\"" + at(10, 0) + "\",\"to\":\"" + at(11, 0) + "\"}";
        mockMvc.perform(put("/api/clients/breaks/" + id).contentType(MediaType.APPLICATION_JSON)
            .content("{\"title\":\"Workshop\"" + range)).andExpect(status().isOk());
        mockMvc.perform(get(log)).andExpect(jsonPath("$.length()").value(3))
            .andExpect(jsonPath("$[1].detail").value("Workshop")).andExpect(jsonPath("$[1].seconds").value(3600))
            .andExpect(jsonPath("$[2].away").value(true));
        mockMvc.perform(put("/api/clients/breaks/" + id).contentType(MediaType.APPLICATION_JSON)
            .content("{\"title\":null" + range)).andExpect(status().isOk());
        mockMvc.perform(get(log)).andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].seconds").value(21600));
    }

    @Test
    void aRuleIsReplacedInPlaceOrNotAtAll() throws Exception {
        String saved = send("/api/clients/rules", """
            [{"client":"Acme","keyword":"acme"},{"client":"Globex","keyword":"globex"}]
            """).andReturn().getResponse().getContentAsString();
        int id = com.jayway.jsonpath.JsonPath.read(saved, "$[0].id");
        mockMvc.perform(put("/api/clients/rules/" + id).contentType(MediaType.APPLICATION_JSON)
            .content("{\"client\":\"Acme\",\"keyword\":\"Globex\"}")).andExpect(status().isConflict());
        mockMvc.perform(put("/api/clients/rules/" + id).contentType(MediaType.APPLICATION_JSON)
            .content("{\"client\":\"Acme\",\"keyword\":\"shop\"}")).andExpect(jsonPath("$.id").value(id));
        mockMvc.perform(get("/api/clients/rules")).andExpect(jsonPath("$.length()").value(2)).andExpect(jsonPath("$[0].keyword").value("shop"));
    }

    @Test
    void aSecondFocusSessionIsRejected() throws Exception {
        String start = "{\"goal\":\"Write\",\"targetSeconds\":1500}";
        String first = send("/api/pomodoro/start", start).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        send("/api/pomodoro/start", start).andExpect(status().isConflict());
        send("/api/pomodoro/" + com.jayway.jsonpath.JsonPath.read(first, "$.id") + "/end?discard=true", "").andExpect(status().isOk());
    }

    @Test
    void aSessionNamesItsMainActivity() throws Exception {
        open("editor", "acme cart", at(10, 0));
        title("editor", "notes", at(10, 40));
        close(at(11, 0));
        mockMvc.perform(get("/api/stats/sessions?date=2026-03-07")).andExpect(jsonPath("$[0].main.detail").value("acme cart"));
    }

    @Test
    void aWebsiteInTwoBrowsersIsOneRow() throws Exception {
        open("firefox", "Pull request", at(10, 0));
        page("github.com", "Pull request", at(10, 0));
        open("chromium", "Pull request", at(10, 30));
        page("github.com", "Pull request", at(10, 30));
        close(at(11, 0));
        apps().andExpect(jsonPath("$[?(@.domain == 'github.com')].seconds").value(3600));
    }

    @Test
    void anIgnoredBrowserStoresNoPages() throws Exception {
        String body = "{\"browser\":\"Brave\",\"enabled\":%s}";
        String event = """
            {"domain":"example.com","title":"x","url":"https://example.com","browser":"brave","timestamp":"%s"}
            """.formatted(at(10, 0));
        mockMvc.perform(put("/api/tracking-rules/browsers").contentType(MediaType.APPLICATION_JSON).content(body.formatted("false"))).andExpect(status().isNoContent());
        send("/api/events/browser", event).andExpect(status().isOk());
        assertThat(pages.count()).isZero();
        mockMvc.perform(put("/api/tracking-rules/browsers").contentType(MediaType.APPLICATION_JSON).content(body.formatted("true"))).andExpect(status().isNoContent());
        send("/api/events/browser", event).andExpect(status().isOk());
        assertThat(pages.count()).isEqualTo(1);
    }

    @Test
    void theLogDoesNotCountAShortGapAndAProjectOpensAlone() throws Exception {
        open("editor", "acme shop", at(10, 0));
        close(at(10, 5));
        open("editor", "acme shop", Instant.parse(at(10, 5)).plusSeconds(50).toString());
        close(at(10, 10));
        open("editor", "acme api", at(10, 20));
        close(at(10, 30));
        send("/api/clients/rules", """
            [{"client":"Acme","project":"Shop","keyword":"acme shop"},{"client":"Acme","keyword":"acme"}]
            """).andExpect(status().isOk());
        mockMvc.perform(get("/api/clients/log?date=2026-03-07"))
            .andExpect(jsonPath("$.length()").value(2)).andExpect(jsonPath("$[0].seconds").value(550));
        String path = "/api/clients/activities?client=Acme&from=2026-03-07&to=2026-03-07";
        mockMvc.perform(get(path)).andExpect(jsonPath("$.length()").value(2));
        mockMvc.perform(get(path + "&project=Shop")).andExpect(jsonPath("$[0].detail").value("acme shop")).andExpect(jsonPath("$.length()").value(1));
        mockMvc.perform(get(path + "&project=")).andExpect(jsonPath("$[0].detail").value("acme api")).andExpect(jsonPath("$.length()").value(1));
    }

    @Test
    void aRuleEditShowsWhatItMatchesAndWhatItLoses() throws Exception {
        open("editor", "acme shop", at(10, 0));
        title("editor", "acme api", at(10, 30));
        close(at(11, 0));
        String saved = send("/api/clients/rules", """
            [{"client":"Acme","keyword":"acme"}]
            """).andReturn().getResponse().getContentAsString();
        int id = com.jayway.jsonpath.JsonPath.read(saved, "$[0].id");
        send("/api/clients/rules/preview", """
            {"from":"2026-03-07","to":"2026-03-07","dayStartHour":0,"replaces":%d,"rules":[{"client":"Acme","keyword":"shop"}]}
            """.formatted(id))
            .andExpect(jsonPath("$[0].matchedSeconds").value(1800))
            .andExpect(jsonPath("$[0].lostSeconds").value(1800))
            .andExpect(jsonPath("$[0].seconds").value(0));
    }

    @Test
    void aBreakCanBecomeOfflineWorkAndABreakAgain() throws Exception {
        AppSession away = sessions.save(AppSession.idleBlock(Instant.parse(at(12, 0)), Instant.parse(at(12, 45))));
        send("/api/clients/rules", """
            [{"client":"Acme","keyword":"acme"}]
            """).andExpect(status().isOk());
        String days = "/api/clients/days?from=2026-03-06&to=2026-03-07";
        mockMvc.perform(get(days)).andExpect(jsonPath("$.length()").value(0));
        describeBreak(away.getId(), "\"Call with Acme\"").andExpect(status().isOk());
        mockMvc.perform(get(days))
            .andExpect(jsonPath("$[0].date").value("2026-03-07"))
            .andExpect(jsonPath("$[0].client").value("Acme"))
            .andExpect(jsonPath("$[0].seconds").value(2700));
        describeBreak(away.getId(), "null").andExpect(status().isOk());
        mockMvc.perform(get(days)).andExpect(jsonPath("$.length()").value(0));
        open("editor", "notes", at(13, 0));
        close(at(13, 30));
        long work = sessions.findSessionsOverlapping(Instant.parse(at(13, 0)), Instant.parse(at(14, 0))).stream().filter(s -> "editor".equals(s.getAppName())).findFirst().orElseThrow().getId();
        describeBreak(work, "\"x\"").andExpect(status().isNotFound());
    }

    private ResultActions describeBreak(long id, String title) throws Exception {
        return mockMvc.perform(put("/api/clients/breaks/" + id).contentType(MediaType.APPLICATION_JSON)
            .content("{\"title\":" + title + "}"));
    }

    @Test
    void aWebsiteCountsForItsOwnCategoryOnEveryPage() throws Exception {
        open("firefox", "Pull request", at(10, 0));
        page("github.com", "Pull request", at(10, 0));
        page("unknown.example", "Something", at(10, 40));
        close(at(11, 0));
        String day = "?from=2026-03-07&to=2026-03-07";
        mockMvc.perform(get("/api/clients/apps" + day))
            .andExpect(jsonPath("$[?(@.domain == 'github.com' && @.category == 'Code')].seconds").value(2400));
        mockMvc.perform(get("/api/stats/range" + day))
            .andExpect(jsonPath("$.days[0].categories[?(@.category == 'Code')].seconds").value(2400))
            .andExpect(jsonPath("$.days[0].categories[?(@.category == 'Browsing')].seconds").value(1200));
        mockMvc.perform(get("/api/insights/overview" + day))
            .andExpect(jsonPath("$.categoryBreakdown[?(@.category == 'Code')].totalSeconds").value(2400))
            .andExpect(jsonPath("$.totalProductiveSeconds").value(2400))
            .andExpect(jsonPath("$.topDistractions[0].domain").value("unknown.example"));
    }

    @Test
    void aTitleSavedWithTheKeyOfAShorterSessionIsKept() throws Exception {
        open("dev.zed.Zed", "cart.ts", at(10, 0));
        close(at(11, 0));
        String earlier = SessionReviewService.blockKey(LocalDate.of(2026, 3, 7), "10:00", "10:58", "Code");
        mockMvc.perform(put("/api/reviews/" + earlier + "?date=2026-03-07").contentType(MediaType.APPLICATION_JSON)
            .content("{\"title\":\"Cart fix\"}")).andExpect(status().isOk());
        mockMvc.perform(get("/api/reviews?date=2026-03-07")).andExpect(jsonPath("$[0].title").value("Cart fix"));
    }

    @Test
    void aBrowserKeepsItsWebsitesWhenItsCategoryChanges() throws Exception {
        open("firefox", "start", at(10, 0));
        page("example.org", "Docs", at(10, 10));
        close(at(10, 30));
        mockMvc.perform(put("/api/categories/assignments").contentType(MediaType.APPLICATION_JSON).content("""
            [{"kind":"app","name":"firefox","category":"Code"}]
            """)).andExpect(status().isNoContent());
        apps().andExpect(jsonPath("$[0].domain").value("example.org")).andExpect(jsonPath("$[0].seconds").value(1200))
            .andExpect(jsonPath("$[1].category").value("Code"));
        mockMvc.perform(put("/api/categories/assignments").contentType(MediaType.APPLICATION_JSON).content("""
            [{"kind":"app","name":"firefox","category":"Browsing"}]
            """)).andExpect(status().isNoContent());
    }

    @Test
    void anUnknownCategoryIsRejected() throws Exception {
        mockMvc.perform(put("/api/categories/assignments").contentType(MediaType.APPLICATION_JSON).content("""
            [{"kind":"app","name":"foot","category":"Nonsense"}]
            """)).andExpect(status().isBadRequest());
    }

    private ResultActions apps() throws Exception {
        return mockMvc.perform(get("/api/clients/apps").param("from", "2026-03-07").param("to", "2026-03-07"));
    }

    @Test
    void splitsOneAppSessionByTitleAndAppliesNewRulesToPastTime() throws Exception {
        open("foot", "acme-website", at(10, 0));
        title("foot", "globex api", at(10, 30));
        title("foot", "notes", at(10, 45));
        close(at(11, 0));

        report().andExpect(jsonPath("$.unmatchedSeconds").value(3600));
        send("/api/clients/rules", """
            [{"client":"Acme","keyword":"acme"},{"client":"Globex","project":"API","keyword":"globex"}]
            """).andExpect(status().isOk());

        report()
            .andExpect(jsonPath("$.totalSeconds").value(3600))
            .andExpect(jsonPath("$.clients[0].client").value("Acme"))
            .andExpect(jsonPath("$.clients[0].seconds").value(1800))
            .andExpect(jsonPath("$.clients[0].percent").value(50.0))
            .andExpect(jsonPath("$.clients[1].project").value("API"))
            .andExpect(jsonPath("$.clients[1].seconds").value(900))
            .andExpect(jsonPath("$.unmatchedSeconds").value(900))
            .andExpect(jsonPath("$.unmatched[0].detail").value("notes"));
    }

    @Test
    void browserTimeFollowsTheSiteUntilAPageThatIsNotReported() throws Exception {
        send("/api/clients/rules", """
            [{"client":"Acme","keyword":"acme.com"}]
            """).andExpect(status().isOk());
        open("google-chrome", "New Tab", at(10, 0));
        page("acme.com", "Pricing", at(10, 10));
        title("google-chrome", "Pricing - Chrome", at(10, 11));
        title("google-chrome", "(2) New message - Chrome", at(10, 20));
        page("", "", at(10, 30));
        title("google-chrome", "My bank - Chrome", at(10, 30));
        close(at(11, 0));

        report()
            .andExpect(jsonPath("$.clients[0].seconds").value(1200))
            .andExpect(jsonPath("$.unmatchedSeconds").value(2400));
    }

    @Test
    void thePageStaysWhenTheSameWindowIsReportedAgain() throws Exception {
        send("/api/clients/rules", """
            [{"client":"Acme","keyword":"acme.com"}]
            """).andExpect(status().isOk());
        page("acme.com", "Pricing", Instant.parse(at(10, 0)).minusMillis(900).toString());
        open("google-chrome", "Pricing - Chrome", at(10, 0));
        open("google-chrome", "Pricing - Chrome", at(10, 4));
        open("editor", "notes", at(10, 8));
        open("google-chrome", "New Tab", at(10, 10));
        close(at(10, 20));
        report().andExpect(jsonPath("$.clients[0].seconds").value(480)).andExpect(jsonPath("$.unmatchedSeconds").value(720));
    }

    @Test
    void savingAKeywordAgainMovesItAndDeleteRemovesIt() throws Exception {
        send("/api/clients/rules", """
            [{"client":"Acme","keyword":"Shared"}]
            """).andExpect(status().isOk());
        send("/api/clients/rules", """
            [{"client":"Globex","keyword":"shared"}]
            """).andExpect(jsonPath("$.length()").value(1)).andExpect(jsonPath("$[0].client").value("Globex"));
        long id = clientRules.findAllSorted().getFirst().id();
        mockMvc.perform(delete("/api/clients/rules/" + id)).andExpect(status().isNoContent());
        mockMvc.perform(delete("/api/clients/rules/" + id)).andExpect(status().isNotFound());
        send("/api/clients/rules", """
            [{"client":"Acme","keyword":" "}]
            """).andExpect(status().isBadRequest());
        assertThat(clientRules.count()).isZero();
    }

    private void hideTitles(String kind, String name) throws Exception {
        mockMvc.perform(put("/api/tracking-rules/titles").contentType(MediaType.APPLICATION_JSON).content("""
            {"kind":"%s","name":"%s","enabled":false}
            """.formatted(kind, name))).andExpect(status().isNoContent());
    }

    @Test
    void hiddenAppTitlesAreNotStoredByNameOrId() throws Exception {
        hideTitles("app", "SLACK");
        open("Slack", "private", at(10, 0));
        title("Slack", "private too", at(10, 5));

        assertThat(sessions.findAll().iterator().next().getWindowTitle()).isNull();
        assertThat(titles.count()).isZero();
        assertThat(trackingRules.findAll().iterator().next().getCategory()).isEqualTo("Communication");
    }

    @Test
    void anAppIsHiddenByItsNameWhenTheIdDiffers() throws Exception {
        hideTitles("app", "telegram");
        send("/api/events", """
            {"appName":"telegram","bundleId":"org.telegram.desktop","windowTitle":"private","timestamp":"%s"}
            """.formatted(at(10, 0))).andExpect(status().isOk());
        send("/api/events/title", """
            {"appName":"telegram","bundleId":"org.telegram.desktop","windowTitle":"private","timestamp":"%s"}
            """.formatted(at(10, 5))).andExpect(status().isOk());

        assertThat(sessions.findAll().iterator().next().getWindowTitle()).isNull();
        assertThat(titles.count()).isZero();
        mockMvc.perform(put("/api/tracking-rules/titles").contentType(MediaType.APPLICATION_JSON).content("""
            {"kind":"app","name":"org.telegram.desktop","enabled":true}
            """)).andExpect(status().isNotFound());
    }

    @Test
    void hiddenWebsiteTitlesAreNotStoredFromThePageOrTheBrowserWindow() throws Exception {
        hideTitles("website", "Mail.Google.com");
        open("google-chrome", "Inbox - Chrome", at(10, 0));
        title("google-chrome", "Secret mail - Chrome", at(10, 5));
        page("mail.google.com", "Secret mail", at(10, 6));
        page("notmail.google.com", "Public", at(10, 7));
        open("mail.google.com", "Secret mail", at(10, 8));

        assertThat(sessions.findAll()).extracting("windowTitle").containsOnlyNulls();
        assertThat(titles.count()).isZero();
        assertThat(pages.findAll()).extracting("title").containsExactlyInAnyOrder(null, "Public");
        assertThat(trackingRules.findAll().iterator().next().getCategory()).isEqualTo("Communication");
    }

    @Test
    void aKeywordMatchesTheAppNameAndAPageWithAnUnreadCount() throws Exception {
        send("/api/clients/rules", """
            [{"client":"Acme","keyword":"acme.com"}]
            """).andExpect(status().isOk());
        open("acme.com", null, at(9, 0));
        close(at(9, 30));
        open("google-chrome", "New Tab", at(10, 0));
        page("mail.acme.com", "(3) Inbox", at(10, 0));
        title("google-chrome", "Inbox - Chrome", at(10, 1));
        close(at(11, 0));

        report().andExpect(jsonPath("$.clients[0].seconds").value(5400));
    }

    @Test
    void aSessionAcrossTheRangeStartKeepsItsLatestTitle() throws Exception {
        send("/api/clients/rules", """
            [{"client":"Acme","keyword":"acme"},{"client":"Globex","keyword":"globex"}]
            """).andExpect(status().isOk());
        String before = LocalDate.of(2026, 3, 6).atTime(23, 50).atZone(ZoneId.systemDefault()).toInstant().toString();
        String later = LocalDate.of(2026, 3, 6).atTime(23, 55).atZone(ZoneId.systemDefault()).toInstant().toString();
        open("foot", "acme", before);
        title("foot", "globex", later);
        close(at(0, 20));

        report()
            .andExpect(jsonPath("$.totalSeconds").value(1200))
            .andExpect(jsonPath("$.clients.length()").value(1))
            .andExpect(jsonPath("$.clients[0].client").value("Globex"));
    }

    @Test
    void rejectsABadRange() throws Exception {
        mockMvc.perform(get("/api/clients/report").param("from", "2026-03-07").param("to", "2026-03-06"))
            .andExpect(status().isBadRequest());
    }
}
