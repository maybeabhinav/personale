package com.abhinavgpt.server.service;

import com.abhinavgpt.server.entity.ClientRule;
import org.junit.jupiter.api.Test;

import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

class ClientMatcherTest {

    private static ClientRule rule(long id, String client, String keyword, String app) {
        return new ClientRule(id, client, null, keyword, app, null);
    }

    private static String match(String text, String app, ClientRule... rules) {
        return new ClientMatcher(List.of(rules)).match(text, List.of(app)).map(ClientRule::client).orElse(null);
    }

    @Test
    void matchesWholeWordsInAnyCase() {
        ClientRule acme = rule(1, "Acme", "acme", null);
        assertThat(match("int-ACME (Channel)", "Slack", acme)).isEqualTo("Acme");
        assertThat(match("https://acme.com/pricing", "Browser", acme)).isEqualTo("Acme");
        assertThat(match("acmeology", "Browser", acme)).isNull();
        assertThat(match("acmeology for acme", "Browser", acme)).isEqualTo("Acme");
    }

    @Test
    void matchesComposedAndDecomposedLetters() {
        assertThat(match("Mu\u0308ller shop", "Browser", rule(1, "Müller", "m\u00fcller", null))).isEqualTo("Müller");
    }

    @Test
    void longestKeywordWinsThenTheRuleForTheApp() {
        ClientRule broad = rule(1, "Acme", "acme", null);
        ClientRule narrow = rule(2, "Acme Labs", "acme labs", null);
        ClientRule scoped = rule(3, "Acme Chat", "acme", "slack.com");
        assertThat(match("acme labs website", "Browser", broad, narrow)).isEqualTo("Acme Labs");
        assertThat(match("acme", "app.slack.com", broad, scoped)).isEqualTo("Acme Chat");
        assertThat(match("acme", "Browser", broad, scoped)).isEqualTo("Acme");
        assertThat(match("acme", "notslack.com", scoped)).isNull();
    }
}
