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
        return new ClientMatcher(List.of(rules)).match(text, null, List.of(app)).map(ClientRule::client).orElse(null);
    }

    private static String matchIn(String context, String title, ClientRule... rules) {
        return new ClientMatcher(List.of(rules)).match("foot\n" + title, ProjectFolder.of(context), List.of("foot")).map(ClientRule::client).orElse(null);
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

    @Test
    void theNameOfAFolderOrATitleWinsAgainstAFolderAround() {
        ClientRule personal = rule(1, "Internal", "personal", null);
        ClientRule acme = rule(2, "Acme", "acme", null);
        assertThat(matchIn("acme: ~/code/personal/acme", "zsh", personal, acme)).isEqualTo("Acme");
        assertThat(matchIn("acme: ~/code/personal/acme/src", "~/code/personal/acme/src", personal, acme)).isEqualTo("Acme");
        assertThat(matchIn("site: ~/code/personal/site", "mail to acme", personal, acme)).isEqualTo("Acme");
        assertThat(matchIn("site: ~/code/personal/site", "zsh", personal, acme)).isEqualTo("Internal");
        assertThat(matchIn("site: ~/clients/acme/web/site", "zsh", personal, acme)).isEqualTo("Acme");
    }

    @Test
    void aFolderThatHoldsAllProjectsMatchesNothing() {
        for (String word : List.of("code", "apps", "src", "projects", "work", "home", System.getProperty("user.name"))) {
            String path = "/home/" + System.getProperty("user.name") + "/work/projects/code/apps/";
            assertThat(matchIn("site: " + path + "site/src", "zsh", rule(1, "Acme", word, null))).as(word).isNull();
        }
        assertThat(matchIn("~/code", "zsh", rule(1, "Acme", "code", null))).isNull();
        assertThat(matchIn("code: ~/x/code", "zsh", rule(1, "Acme", "code", null))).isEqualTo("Acme");
    }

    @Test
    void aKeywordWithASlashIsAPartOfThePath() {
        ClientRule acme = rule(1, "Acme", "acme/website", null);
        assertThat(matchIn("website: ~/clients/acme/website/docs", "zsh", acme)).isEqualTo("Acme");
        assertThat(matchIn("website: ~/clients/globex/website", "zsh", acme)).isNull();
        assertThat(matchIn("website-old: ~/clients/acme/website-old", "zsh", acme)).isNull();
        assertThat(matchIn("~/clients/acme/website", "zsh", rule(1, "Acme", "~/clients/acme", null))).isEqualTo("Acme");
        assertThat(match("https://acme/website", "Browser", acme)).isEqualTo("Acme");
    }
}
