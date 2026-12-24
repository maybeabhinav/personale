package com.abhinavgpt.server.service;

import com.abhinavgpt.server.TestcontainersConfig;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.simple.JdbcClient;

import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.net.Socket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;

import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@Import(TestcontainersConfig.class)
class LiveUpdatesTest {

    private static final Instant START = Instant.parse("2026-03-07T10:00:00Z");

    @Autowired private LiveUpdates updates;
    @Autowired private JdbcClient database;
    @Value("${local.server.port}") private int port;
    private final HttpClient http = HttpClient.newHttpClient();
    private Stream stream;

    private record Stream(Socket socket, BlockingQueue<String> lines) implements AutoCloseable {

        String next(long millis) throws InterruptedException {
            return lines.poll(millis, TimeUnit.MILLISECONDS);
        }

        @Override
        public void close() throws IOException {
            socket.close();
        }
    }

    @BeforeEach
    void listen() throws Exception {
        for (String table : List.of("app_sessions", "title_events", "client_rules", "client_blocks", "client_work", "client_work_ended", "pomodoro_sessions")) {
            database.sql("DELETE FROM " + table).update();
        }
        stream = connect();
        assertThat(updates.connected()).isEqualTo(1);
    }

    @AfterEach
    void leave() throws Exception {
        stream.close();
        isForgotten(0, 100_000);
    }

    @Test
    void everyChangeOfNowIsToldWithoutItsContent() throws Exception {
        isTold(() -> window("secret-app", 0));
        isTold(() -> send("POST", "/api/events/title", "{\"bundleId\":\"secret-app\",\"windowTitle\":\"secret plan\",\"timestamp\":\"%s\"}".formatted(at(10))));
        isTold(() -> send("POST", "/api/events/close", "{\"timestamp\":\"%s\"}".formatted(at(20))));
        isTold(() -> send("POST", "/api/events/idle", "{\"startedAt\":\"%s\",\"endedAt\":\"%s\"}".formatted(at(20), at(200))));
        isTold(() -> send("POST", "/api/clients/work", "{\"client\":\"Secret Client\"}"));
        isTold(() -> send("DELETE", "/api/clients/work", ""));
        isTold(() -> send("POST", "/api/pomodoro/start", "{\"goal\":\"secret goal\"}"));
        String running = send("GET", "/api/pomodoro/active", "");
        isTold(() -> send("POST", "/api/pomodoro/" + running.replaceAll("\\{\"id\":(\\d+).*", "$1") + "/end", ""));
        isTold(() -> send("POST", "/api/clients/rules", "[{\"client\":\"Secret Client\",\"keyword\":\"secret\"}]"));
        isTold(() -> send("PUT", "/api/clients/blocks", "[{\"from\":\"%s\",\"to\":\"%s\",\"client\":\"Secret Client\"}]".formatted(at(0), at(10))));
        send("POST", "/api/events/close", "{\"timestamp\":\"%s\"}".formatted(at(20)));
        send("GET", "/api/clients/current", "");
        assertThat(stream.next(1500)).as("nothing has changed").isNull();
    }

    @Test
    void manyEventsInOneSecondAreOneOrTwoChanges() throws Exception {
        for (int event = 0; event < 10; event++) window("app" + event, 1000 + event * 10);
        Thread.sleep(2500);
        List<String> told = new ArrayList<>();
        stream.lines().drainTo(told);
        assertThat(told).filteredOn("event: change"::equals).hasSizeBetween(1, 2);
    }

    @Test
    void clientsThatAreGoneAreForgotten() throws Exception {
        for (int client = 0; client < 30; client++) connect().close();
        isForgotten(1, 2000);
    }

    private void isForgotten(int left, long from) throws Exception {
        for (int event = 0; updates.connected() > left && event < 50; event++) {
            window("app" + event, from + event * 10);
            Thread.sleep(100);
        }
        assertThat(updates.connected()).isEqualTo(left);
    }

    private interface Write {
        void run() throws Exception;
    }

    private void isTold(Write write) throws Exception {
        write.run();
        assertThat(stream.next(1500)).isEqualTo("event: change");
        assertThat(stream.next(1500)).matches("data: \\{\"at\":\"[0-9TZ:.-]+\"}");
    }

    private Stream connect() throws Exception {
        Socket socket = new Socket("localhost", port);
        socket.getOutputStream().write("GET /api/live HTTP/1.1\r\nHost: localhost\r\n\r\n".getBytes());
        BufferedReader reader = new BufferedReader(new InputStreamReader(socket.getInputStream()));
        assertThat(reader.readLine()).startsWith("HTTP/1.1 200");
        BlockingQueue<String> lines = new LinkedBlockingQueue<>();
        Thread.ofVirtual().start(() -> {
            try {
                for (String line; (line = reader.readLine()) != null; ) if (line.startsWith("event") || line.startsWith("data")) lines.add(line);
            } catch (IOException closed) {
                lines.clear();
            }
        });
        return new Stream(socket, lines);
    }

    private static String at(long seconds) {
        return START.plusSeconds(seconds).toString();
    }

    private void window(String app, long seconds) throws Exception {
        send("POST", "/api/events", "{\"appName\":\"%s\",\"bundleId\":\"%s\",\"windowTitle\":\"x\",\"timestamp\":\"%s\"}".formatted(app, app, at(seconds)));
    }

    private String send(String method, String path, String body) throws Exception {
        HttpResponse<String> answer = http.send(HttpRequest.newBuilder(URI.create("http://localhost:" + port + path)).timeout(Duration.ofSeconds(10))
            .header("Content-Type", "application/json").method(method, HttpRequest.BodyPublishers.ofString(body)).build(), HttpResponse.BodyHandlers.ofString());
        assertThat(answer.statusCode()).as(method + " " + path + " " + answer.body()).isLessThan(300);
        return answer.body();
    }
}
