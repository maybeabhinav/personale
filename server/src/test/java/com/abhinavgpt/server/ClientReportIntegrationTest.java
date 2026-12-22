package com.abhinavgpt.server;

import com.abhinavgpt.server.repository.AppSessionRepository;
import com.abhinavgpt.server.repository.BrowserEventRepository;
import com.abhinavgpt.server.repository.ClientRuleRepository;
import com.abhinavgpt.server.repository.TitleEventRepository;
import com.abhinavgpt.server.repository.TrackingRuleRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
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
    @Autowired private TrackingRuleRepository trackingRules;

    @BeforeEach
    void setUp() {
        sessions.deleteAll();
        pages.deleteAll();
        titles.deleteAll();
        clientRules.deleteAll();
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
            {"domain":"%s","title":"%s","url":"https://%s/","browser":"chrome","timestamp":"%s"}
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
    void browserTimeFollowsThePageAndForgetsItWhenTheTitleMovesOn() throws Exception {
        send("/api/clients/rules", """
            [{"client":"Acme","keyword":"acme.com"}]
            """).andExpect(status().isOk());
        open("google-chrome", "New Tab", at(10, 0));
        page("acme.com", "Pricing", at(10, 10));
        title("google-chrome", "Pricing - Chrome", at(10, 11));
        title("google-chrome", "My bank - Chrome", at(10, 30));
        close(at(11, 0));

        report()
            .andExpect(jsonPath("$.clients[0].seconds").value(1200))
            .andExpect(jsonPath("$.unmatchedSeconds").value(2400));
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

    @Test
    void titlesAreNotStoredWhenTheUserTurnedThemOff() throws Exception {
        send("/api/tracking-rules", """
            {"source":"macos","appName":"chat","category":"Communication","trackTitles":false}
            """).andExpect(status().isOk());
        send("/api/tracking-rules", """
            {"source":"browser","appName":"bank.com","category":"Browsing","trackTitles":false}
            """).andExpect(status().isOk());
        open("chat", "private", at(10, 0));
        title("chat", "private too", at(10, 5));
        page("www.bank.com", "Balance", at(10, 6));
        page("notbank.com", "Public", at(10, 7));

        assertThat(sessions.findAll().iterator().next().getWindowTitle()).isNull();
        assertThat(titles.count()).isZero();
        assertThat(pages.findAll()).extracting("title").containsExactlyInAnyOrder(null, "Public");
        assertThat(pages.findAll()).extracting("url").contains((Object) null);
    }

    @Test
    void rejectsABadRange() throws Exception {
        mockMvc.perform(get("/api/clients/report").param("from", "2026-03-07").param("to", "2026-03-06"))
            .andExpect(status().isBadRequest());
    }
}
