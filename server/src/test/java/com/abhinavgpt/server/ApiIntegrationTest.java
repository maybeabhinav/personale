package com.abhinavgpt.server;

import com.jayway.jsonpath.JsonPath;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.test.web.servlet.MockMvc;

import java.nio.charset.StandardCharsets;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.request;

@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig.class)
abstract class ApiIntegrationTest {

    @Autowired private MockMvc mockMvc;
    @Autowired protected JdbcClient database;

    void clear() throws Exception {
        billing(true);
        for (String table : List.of("invoices", "session_reviews", "timesheet_notes", "exclusions", "app_sessions", "title_events", "browser_events",
            "client_rules", "client_blocks", "billed_periods", "client_profiles", "pomodoro_sessions", "client_work", "client_work_ended")) database.sql("DELETE FROM " + table).update();
    }

    void billing(boolean enabled) throws Exception {
        call(200, "PUT", "/api/settings/billing", "{\"enabled\":" + enabled + "}");
    }

    String call(int status, String method, String path, String body) throws Exception {
        var answer = mockMvc.perform(request(HttpMethod.valueOf(method), path).contentType(MediaType.APPLICATION_JSON).content(body)).andReturn().getResponse();
        assertThat(answer.getStatus()).as(method + " " + path + " " + body + " " + answer.getErrorMessage()).isEqualTo(status);
        return answer.getStatus() < 300 ? answer.getContentAsString(StandardCharsets.UTF_8) : answer.getErrorMessage();
    }

    String read(String path) throws Exception {
        return call(200, "GET", path, "");
    }

    static <T> T value(String json, String path) {
        return JsonPath.read(json, path);
    }

    static String at(String date, int hour, int minute) {
        return LocalDate.parse(date).atTime(LocalTime.of(hour, minute)).atZone(ZoneId.systemDefault()).toInstant().toString();
    }

    String add(String title, String client, String project, String from, String to) throws Exception {
        return call(200, "POST", "/api/clients/entries", "{\"title\":\"%s\",\"client\":\"%s\",\"project\":%s,\"from\":\"%s\",\"to\":\"%s\"}"
            .formatted(title, client, project == null ? "null" : "\"" + project + "\"", from, to));
    }
}
