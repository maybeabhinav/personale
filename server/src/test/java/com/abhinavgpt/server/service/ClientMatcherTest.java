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
        return new ClientMatcher(List.of(rules)).match(text, null, List.of(app)).stream().map(ClientRule::client).reduce((a, b) -> a + " or " + b).orElse(null);
    }

    private static String matchIn(String context, String title, ClientRule... rules) {
        return new ClientMatcher(List.of(rules)).match("foot\n" + title, ProjectFolder.of(context), List.of("foot")).stream().map(ClientRule::client).findFirst().orElse(null);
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
    void twoClientsThatMatchEquallyWellAreBothNamed() {
        ClientRule acme = rule(1, "Acme", "acme", null);
        ClientRule labs = rule(2, "Acme", "labs", null);
        ClientRule umbra = rule(3, "Umbra", "umbra", null);
        ClientRule hooli = rule(4, "Hooli", "hooli", null);
        assertThat(match("umbra and hooli", "Browser", umbra, hooli)).isEqualTo("Umbra or Hooli");
        assertThat(match("acme labs", "Browser", acme, labs)).isEqualTo("Acme");
        assertThat(match("acme for umbra", "Browser", acme, umbra)).isEqualTo("Umbra or Acme");
        assertThat(match("acme for umbra", "Slack", acme, rule(6, "Umbra", "umbra", "slack"))).as("a rule of one app keeps its order").isEqualTo("Umbra");
        assertThat(match("umbra and hooli", "Slack", umbra, rule(5, "Hooli", "hooli", "slack"))).isEqualTo("Hooli");
    }

    @Test
    void aLongerNameWinsOnlyOverTheShorterOneInsideIt() {
        ClientRule acme = rule(1, "Acme", "acme", null);
        ClientRule shop = rule(2, "Globex", "acme-shop", null);
        assertThat(match("acme-shop / cart, acme-shop", "Browser", acme, shop)).isEqualTo("Globex");
        assertThat(match("acme-shop, mail to acme", "Browser", acme, shop)).isEqualTo("Globex or Acme");
        assertThat(both("acme-shop: ~/clients/acme/acme-shop", "zsh", acme, shop)).containsExactly("Globex");
        assertThat(both("acme-shop: ~/code/acme-shop", "umbra notes", shop, rule(3, "Umbra", "umbra", null))).containsExactly("Globex", "Umbra");
        assertThat(both("website: ~/clients/acme/website", "zsh", rule(4, "Umbra", "website", null), rule(5, "Acme", "acme/website", null))).containsExactly("Acme");
    }

    @Test
    void anAppThatIsNeverClientWorkKeepsItsTitles() {
        ClientRule never = new ClientRule(1L, "Internal", null, "slack", "Slack", null, "never", null);
        ClientRule globex = rule(2, "Globex", "globex-api", null);
        ClientRule umbra = rule(3, "Umbra", "umbra", "slack");
        assertThat(match("Slack\nglobex-api and umbra", "Slack", never, globex, umbra)).isEqualTo("Internal");
        assertThat(match("Browser\nglobex-api on slack", "Browser", never, globex, umbra)).isEqualTo("Globex");
        for (ClientRule wholeApp : List.of(rule(1, "Acme", "slack", "Slack"), rule(1, "Internal", "slack", "Slack"), rule(1, "Internal", "slack", "com.example.Slack"))) {
            assertThat(match("Slack\nglobex-api", wholeApp.app(), wholeApp, globex)).isEqualTo("Globex");
            assertThat(match("Slack\nnotes", wholeApp.app(), wholeApp, globex)).isEqualTo(wholeApp.client());
        }
    }

    private static List<String> both(String context, String title, ClientRule... rules) {
        return new ClientMatcher(List.of(rules)).match("foot\n" + title, ProjectFolder.of(context), List.of("foot")).stream().map(ClientRule::client).toList();
    }

    @Test
    void aPartOfACamelCaseNameIsAWord() {
        ClientMatcher matcher = new ClientMatcher(List.of(rule(1, "Internal", "telegram", null)));
        assertThat(matcher.matchParts("TelegramDesktop", List.of("TelegramDesktop"))).hasSize(1);
        assertThat(matcher.matchParts("telegramdesktop", List.of("telegramdesktop"))).isEmpty();
    }

    @Test
    void oneWrongLetterIsAlmostTheWord() {
        ClientMatcher matcher = new ClientMatcher(List.of(rule(1, "Umbrella", "umbrella", null), rule(2, "Acme", "acme", null), rule(3, "Hill Shop", "hill shop", null)));
        for (String title : List.of("Umbrela report", "umbrellas", "Umbrello", "hil-shop")) assertThat(matcher.almost(title)).as(title).hasSize(1);
        for (String title : List.of("Umbra", "acne", "umbrelo", "shop hill")) assertThat(matcher.almost(title)).as(title).isEmpty();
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
