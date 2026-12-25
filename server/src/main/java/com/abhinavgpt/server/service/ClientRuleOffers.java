package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ClientBlockRequest;
import com.abhinavgpt.server.dto.ClientRulePreview;
import com.abhinavgpt.server.dto.ClientRulePreviewRequest;
import com.abhinavgpt.server.dto.ClientRuleRequest;
import com.abhinavgpt.server.dto.RuleOffer;
import com.abhinavgpt.server.dto.TimeRange;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.RuleRefusalRepository;
import com.abhinavgpt.server.service.ActivityTimeService.Activity;
import com.abhinavgpt.server.service.ActivityTimeService.Span;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.function.Predicate;

/** Offers a rule for work that the owner gave to one client again and again. It never offers one that takes time from another client. */
@Service
public class ClientRuleOffers {

    private static final int DAYS = 60;
    private static final int PREVIEW_DAYS = 365;
    private static final int MIN_DAYS = 3;
    private static final int MAX_KEYWORD = 200;

    private record Kind(String why, String keyword, String scope, Predicate<Activity> isSame) {}

    private record Work(Set<LocalDate> days, long seconds) {}

    private final ActivityTimeService activities;
    private final ClientOwners owners;
    private final FolderNames folders;
    private final ClientReportService reports;
    private final RuleRefusalRepository refusals;

    ClientRuleOffers(ActivityTimeService activities, ClientOwners owners, FolderNames folders, ClientReportService reports, RuleRefusalRepository refusals) {
        this.activities = activities;
        this.owners = owners;
        this.folders = folders;
        this.reports = reports;
        this.refusals = refusals;
    }

    public Optional<RuleOffer> after(RuleOffer.Request request, ZoneId zone, Instant now) {
        if (request.blocks() == null || request.blocks().isEmpty()) throw badRequest("send the blocks that a client got");
        request.blocks().forEach(ClientBlockService::check);
        ClientBlockRequest first = request.blocks().getFirst();
        if (first.client() == null) return Optional.empty();
        String client = ClientNames.clean(first.client());
        int shift = Math.clamp(request.dayStartHour(), 0, 23);
        LocalDate today = ActivityTimeService.dateOf(now, zone, shift);
        LocalDate oldest = today.minusDays(DAYS - 1);
        Map<LocalDate, List<Span>> days = activities.spansPerDay(oldest.datesUntil(today.plusDays(1)).toList(), zone, now, shift);
        Owners ownerOf = owners.now();
        Optional<Activity> subject = largestIn(request.blocks(), client, days)
            .filter(activity -> !BreakService.OFFLINE_ID.equals(activity.bundleId()) && ownerOf.isUnknown(activity.withoutOwner()));
        if (subject.isEmpty()) return Optional.empty();
        List<TimeRange> timers = refusals.findGivenByTimers(ActivityTimeService.startOf(oldest, zone, shift));
        for (Kind kind : kindsOf(subject.get())) {
            Optional<Work> work = byHand(kind, client, days, timers, ownerOf);
            ClientRuleRequest rule = new ClientRuleRequest(client, first.project(), kind.keyword(), null, kind.scope());
            if (work.isEmpty() || !isFree(rule, today, shift, zone, now)) continue;
            return refusals.isRefused(client, kind.keyword(), kind.scope()) ? Optional.empty()
                : Optional.of(new RuleOffer(work.get().days().size(), work.get().seconds(), kind.why(), rule));
        }
        return Optional.empty();
    }

    public void refuse(RuleOffer.Refusal refusal) {
        if (refusal.client() == null || refusal.keyword() == null || refusal.keyword().isBlank()) throw badRequest("send the client and the keyword of the offer");
        refusals.save(ClientNames.clean(refusal.client()), refusal.keyword(), refusal.scope(), refusal.refused());
    }

    private static Optional<Activity> largestIn(List<ClientBlockRequest> blocks, String client, Map<LocalDate, List<Span>> days) {
        Map<Activity, Long> millis = new HashMap<>();
        days.values().forEach(spans -> spans.stream().filter(span -> span.activity() != null && client.equals(span.activity().client())).forEach(span ->
            blocks.forEach(block -> new TimeRange(block.from(), block.to()).shared(new TimeRange(span.from(), span.to()))
                .ifPresent(part -> millis.merge(span.activity(), Duration.between(part.from(), part.to()).toMillis(), Long::sum)))));
        return millis.entrySet().stream().max(Map.Entry.comparingByValue()).map(Map.Entry::getKey);
    }

    /** The place first, because it says most. */
    private List<Kind> kindsOf(Activity activity) {
        List<Kind> kinds = new ArrayList<>();
        ProjectFolder folder = activity.folder();
        String project = activity.threadProject();
        if (folder != null) kinds.add(new Kind((folder.repository() == null ? "folder " : "repo ") + folders.of(folder), folders.of(folder), ClientRule.PROJECT,
            other -> other.folder() != null && ProjectFolder.isSame(folder, other.folder())));
        else if (project != null) kinds.add(new Kind("project " + project, project, ClientRule.PROJECT, other -> project.equals(other.threadProject())));
        if (activity.threadId() != null) kinds.add(new Kind("same thread", activity.threadId(), ClientRule.THREAD, other -> activity.threadId().equals(other.threadId())));
        if (activity.domain() != null) kinds.add(new Kind("site " + activity.domain(), activity.domain(), null, other -> activity.domain().equals(other.domain())));
        String title = activity.pageTitle() != null ? activity.pageTitle() : activity.title();
        if (folder == null && title != null && title.length() <= MAX_KEYWORD && title.strip().matches("(?s)\\S+\\s.*\\p{L}.*")) {
            kinds.add(new Kind("title " + title.strip(), title.strip(), null, other -> title.equals(other.pageTitle() != null ? other.pageTitle() : other.title())));
        }
        return kinds;
    }

    /** Empty when another client has any of this work, when it was not by hand on enough days, or when most of it has no client. */
    private static Optional<Work> byHand(Kind kind, String client, Map<LocalDate, List<Span>> days, List<TimeRange> timers, Owners ownerOf) {
        Set<LocalDate> found = new HashSet<>();
        long all = 0;
        long own = 0;
        long given = 0;
        for (Map.Entry<LocalDate, List<Span>> day : days.entrySet()) {
            for (Span span : day.getValue()) {
                if (span.activity() == null || !kind.isSame().test(span.activity())) continue;
                long millis = Duration.between(span.from(), span.to()).toMillis();
                all += millis;
                Optional<ClientRule> owner = ownerOf.decided(span.activity());
                if (owner.isEmpty()) continue;
                if (!owner.get().client().equals(client)) return Optional.empty();
                own += millis;
                TimeRange time = new TimeRange(span.from(), span.to());
                if (span.activity().client() == null || timers.stream().anyMatch(timer -> timer.shared(time).isPresent())) continue;
                given += millis;
                found.add(day.getKey());
            }
        }
        return found.size() >= MIN_DAYS && own * 2 >= all ? Optional.of(new Work(found, given / 1000)) : Optional.empty();
    }

    private boolean isFree(ClientRuleRequest rule, LocalDate today, int shift, ZoneId zone, Instant now) {
        ClientRulePreview effect = reports.preview(new ClientRulePreviewRequest(today.minusDays(PREVIEW_DAYS), today, shift, List.of(rule), null), zone, now).getFirst();
        return effect.movedSeconds() == 0 && effect.lostSeconds() == 0 && effect.tie() == null && effect.shared() == null && effect.conflict() == null;
    }

    private static ResponseStatusException badRequest(String message) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, message);
    }
}
