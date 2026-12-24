package com.abhinavgpt.server.repository;

import com.abhinavgpt.server.TestcontainersConfig;
import com.abhinavgpt.server.entity.AppSession;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.data.jdbc.test.autoconfigure.DataJdbcTest;
import org.springframework.boot.jdbc.test.autoconfigure.AutoConfigureTestDatabase;
import org.springframework.context.annotation.Import;

import java.time.Instant;
import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

@DataJdbcTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.NONE)
@Import(TestcontainersConfig.class)
class AppSessionRepositoryTest {

    @Autowired
    private AppSessionRepository repository;

    @Test
    void save_persistsSession() {
        AppSession session = new AppSession(
            "Safari", "com.apple.Safari", "Google", Instant.parse("2026-03-07T10:00:00Z"));

        AppSession saved = repository.save(session);

        assertThat(saved.getId()).isNotNull();
        assertThat(saved.getAppName()).isEqualTo("Safari");
        assertThat(saved.getBundleId()).isEqualTo("com.apple.Safari");
        assertThat(saved.getWindowTitle()).isEqualTo("Google");
        assertThat(saved.getStartedAt()).isEqualTo(Instant.parse("2026-03-07T10:00:00Z"));
        assertThat(saved.getEndedAt()).isNull();
    }

    @Test
    void findById_returnsSavedSession() {
        AppSession session = new AppSession(
            "Terminal", "com.apple.Terminal", null, Instant.parse("2026-03-07T11:00:00Z"));
        AppSession saved = repository.save(session);

        Optional<AppSession> found = repository.findById(saved.getId());

        assertThat(found).isPresent();
        assertThat(found.get().getAppName()).isEqualTo("Terminal");
        assertThat(found.get().getBundleId()).isEqualTo("com.apple.Terminal");
    }

    @Test
    void save_withNullOptionalFields() {
        AppSession session = new AppSession(
            "Unknown", null, null, Instant.parse("2026-03-07T12:00:00Z"));

        AppSession saved = repository.save(session);

        assertThat(saved.getId()).isNotNull();
        assertThat(saved.getBundleId()).isNull();
        assertThat(saved.getWindowTitle()).isNull();
    }

    @Test
    void count_reflectsInsertedRows() {
        long before = repository.count();

        AppSession first = repository.save(new AppSession(
            "Safari", "com.apple.Safari", null, Instant.parse("2026-03-07T10:00:00Z")));
        // Close first session before inserting second (unique index enforces single active)
        first.setEndedAt(Instant.parse("2026-03-07T10:01:00Z"));
        repository.save(first);

        repository.save(new AppSession(
            "Terminal", "com.apple.Terminal", null, Instant.parse("2026-03-07T10:01:00Z")));

        assertThat(repository.count()).isEqualTo(before + 2);
    }

    @Test
    void uniqueIndex_rejectsTwoActiveSessions() {
        repository.save(new AppSession(
            "Safari", "com.apple.Safari", null, Instant.parse("2026-03-07T10:00:00Z")));

        assertThatThrownBy(() -> repository.save(new AppSession(
            "Terminal", "com.apple.Terminal", null, Instant.parse("2026-03-07T10:01:00Z"))))
            .isInstanceOf(org.springframework.dao.DuplicateKeyException.class);
    }

    @Test
    void findSessionsOverlapping_isExactAtTheEdgesOfADay() {
        Instant start = Instant.parse("2026-03-07T04:00:00Z");
        Instant end = Instant.parse("2026-03-08T04:00:00Z");
        save("ends before", "2026-03-07T03:00:00Z", "2026-03-07T03:59:59.999Z");
        save("ends at the start", "2026-03-07T03:00:00Z", "2026-03-07T04:00:00Z");
        save("empty at the start", "2026-03-07T04:00:00Z", "2026-03-07T04:00:00Z");
        save("empty at the end", "2026-03-08T04:00:00Z", "2026-03-08T04:00:00Z");
        save("starts at the end", "2026-03-08T04:00:00Z", "2026-03-08T05:00:00Z");
        save("many days", "2026-02-20T00:00:00Z", "2026-03-20T00:00:00Z");
        save("inside", "2026-03-07T10:00:00Z", "2026-03-07T10:30:00Z");
        save("still open", "2026-03-01T10:00:00Z", null);

        assertThat(namesDuring(start, end)).containsExactly("many days", "still open", "ends at the start", "empty at the start", "inside");
        assertThat(namesDuring(start, start)).containsExactly("many days", "still open", "ends at the start");
        assertThat(namesDuring(end, start)).containsExactly("many days", "still open");
        assertThat(namesDuring(Instant.parse("2026-02-19T00:00:00Z"), Instant.parse("2026-02-20T00:00:00Z"))).isEmpty();
    }

    private void save(String name, String from, String to) {
        AppSession session = new AppSession(name, name, null, Instant.parse(from));
        session.setEndedAt(to == null ? null : Instant.parse(to));
        repository.save(session);
    }

    private List<String> namesDuring(Instant start, Instant end) {
        return repository.findSessionsOverlapping(start, end).stream().map(AppSession::getAppName).toList();
    }
}
