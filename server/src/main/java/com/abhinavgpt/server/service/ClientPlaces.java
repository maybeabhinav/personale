package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ClientPlace;
import com.abhinavgpt.server.dto.ClientPlace.Part;
import com.abhinavgpt.server.dto.ClientRulePreview;
import com.abhinavgpt.server.dto.NameSuggestion;
import com.abhinavgpt.server.dto.PlaceMark;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.repository.ClientNameRepository;
import com.abhinavgpt.server.repository.ClientPlaceRepository;
import com.abhinavgpt.server.repository.ClientRuleRepository;
import com.abhinavgpt.server.service.ActivityTimeService.Activity;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.stream.Collectors;

/** Projects of T3 Code and folders. A shared one holds work for several clients and never belongs to one by itself. */
@Service
public class ClientPlaces {

    private static final class Time {
        private long all;
        private long open;
        private final Map<String, Long> clients = new HashMap<>();
    }

    private static final int MAX_NAMES = 12;
    private static final Set<String> HOLD_CLIENTS = Set.of("clients", "customers");

    private final ActivityTimeService activities;
    private final ClientNameRepository names;
    private final ClientRuleRepository rules;
    private final ClientOwners owners;
    private final ClientSuggestions suggestions;
    private final ClientPlaceRepository marks;

    ClientPlaces(ActivityTimeService activities, ClientRuleRepository rules, ClientOwners owners, ClientSuggestions suggestions,
                 ClientPlaceRepository marks, ClientNameRepository names) {
        this.names = names;
        this.activities = activities;
        this.rules = rules;
        this.owners = owners;
        this.suggestions = suggestions;
        this.marks = marks;
    }

    public List<ClientPlace> list(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        Owners ownerOf = owners.now();
        ClientSuggestions.Answers known = suggestions.until(to, zone, now, dayStartHour, ownerOf);
        Map<String, Time> times = new HashMap<>();
        Map<String, String> names = new HashMap<>();
        activities.millis(from, to, zone, now, dayStartHour).forEach((activity, millis) -> {
            String name = known.nameOf(activity);
            if (name == null) return;
            names.putIfAbsent(ClientMatcher.fold(name), name);
            Time time = times.computeIfAbsent(ClientMatcher.fold(name), key -> new Time());
            Optional<ClientRule> owner = ownerOf.apply(activity);
            time.all += millis;
            if (owner.isEmpty()) time.open += millis;
            else time.clients.merge(owner.get().client(), millis, Long::sum);
        });
        Map<String, ClientRule> mapped = rules.findAllSorted().stream().filter(rule -> rule.isFor(ClientRule.PROJECT))
            .collect(Collectors.toMap(rule -> ClientMatcher.fold(rule.keyword()), rule -> rule));
        return times.entrySet().stream().sorted(Comparator.comparingLong(place -> -place.getValue().all))
            .map(place -> placeOf(names.get(place.getKey()), place.getValue(), mapped.get(place.getKey()), known.sharedBecause(place.getKey()))).toList();
    }

    private static ClientPlace placeOf(String name, Time time, ClientRule rule, String why) {
        List<Part> clients = time.clients.entrySet().stream().sorted(Map.Entry.<String, Long>comparingByValue().reversed())
            .map(client -> new Part(client.getKey(), client.getValue() / 1000)).toList();
        if (rule != null) return new ClientPlace(name, "mapped", null, rule.client(), rule.project(), rule.id(), time.all / 1000, time.open / 1000, clients);
        return new ClientPlace(name, why == null ? "open" : "shared", why, null, null, null, time.all / 1000, time.open / 1000, clients);
    }

    /** Folders, repositories and projects with time that has no client. In a folder like `~/clients/acme` the name after `clients` is the client. */
    public List<NameSuggestion> suggestNames(LocalDate from, LocalDate to, ZoneId zone, Instant now, int dayStartHour) {
        Owners ownerOf = owners.now();
        Set<String> clients = names.findAll().stream().map(ClientMatcher::fold).collect(Collectors.toSet());
        Map<String, NameSuggestion> found = new HashMap<>();
        Map<String, Set<LocalDate>> days = new HashMap<>();
        Map<String, Long> times = new HashMap<>();
        activities.millisPerDay(from, to, zone, now, dayStartHour).forEach((date, day) -> day.forEach((activity, millis) -> {
            NameSuggestion name = ownerOf.apply(activity).isPresent() ? null : nameIn(activity);
            if (name == null) return;
            String key = ClientMatcher.fold(name.name());
            if (key.length() < 2 || key.startsWith(".") || ProjectFolder.isCommon(key) || clients.contains(key)) return;
            found.putIfAbsent(key, name);
            days.computeIfAbsent(key, k -> new HashSet<>()).add(date);
            times.merge(key, millis, Long::sum);
        }));
        return found.entrySet().stream().sorted(Comparator.comparingLong(entry -> -times.get(entry.getKey()))).limit(MAX_NAMES)
            .map(entry -> new NameSuggestion(entry.getValue().name(), entry.getValue().why(), days.get(entry.getKey()).size(), times.get(entry.getKey()) / 1000)).toList();
    }

    private static NameSuggestion nameIn(Activity activity) {
        ProjectFolder folder = activity.folder();
        if (folder == null) return activity.threadProject() == null ? null : new NameSuggestion(activity.threadProject(), "project " + activity.threadProject(), 0, 0);
        List<String> parts = List.of(folder.root().split("/"));
        for (int at = 0; at < parts.size() - 1; at++) {
            if (HOLD_CLIENTS.contains(ClientMatcher.fold(parts.get(at)))) {
                return new NameSuggestion(parts.get(at + 1), "folder " + String.join("/", parts.subList(0, at + 2)), 0, 0);
            }
        }
        return folder.repository() != null ? new NameSuggestion(folder.repository(), "repo " + folder.repository(), 0, 0)
            : new NameSuggestion(parts.isEmpty() ? "" : parts.getLast(), "folder " + folder.root(), 0, 0);
    }

    /** Answers the mark that was there before, for undo. */
    public PlaceMark mark(PlaceMark mark) {
        if (mark.name() == null || mark.name().isBlank() || mark.name().length() > ClientNames.MAX_LENGTH) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "send the name of a project or folder");
        }
        String name = ClientMatcher.fold(mark.name().strip());
        if (Boolean.TRUE.equals(mark.shared())) rules.findAllSorted().stream()
            .filter(rule -> rule.isFor(ClientRule.PROJECT) && ClientMatcher.fold(rule.keyword()).equals(name)).findFirst().ifPresent(rule -> {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "“" + rule.keyword() + "” counts for " + rule.client() + ". Remove that first.");
            });
        Boolean before = marks.findShared().get(name);
        marks.save(name, mark.shared());
        return new PlaceMark(mark.name().strip(), before);
    }

    /** Null when this name can belong to one client. */
    ClientRulePreview.Shared shared(String name, LocalDate last, ZoneId zone, Instant now, int dayStartHour) {
        ClientSuggestions.Answers known = suggestions.until(last, zone, now, dayStartHour, owners.now());
        String folded = ClientMatcher.fold(name.strip());
        String why = known.sharedBecause(folded);
        return why == null ? null : new ClientRulePreview.Shared(why, known.clientsOf(folded));
    }

    void rejectIfShared(String name, int dayStartHour) {
        ZoneId zone = ZoneId.systemDefault();
        Instant now = Instant.now();
        ClientRulePreview.Shared shared = shared(name, ActivityTimeService.dateOf(now, zone, dayStartHour), zone, now, dayStartHour);
        if (shared == null) return;
        throw new ResponseStatusException(HttpStatus.CONFLICT, "“" + name + "” holds work for several clients"
            + (shared.clients().size() > 1 ? ": " + String.join(", ", shared.clients()) : "") + ". Say that it belongs to one client first.");
    }
}
