package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ClientBlockRequest;
import com.abhinavgpt.server.entity.BilledPeriod;
import com.abhinavgpt.server.entity.ClientBlock;
import com.abhinavgpt.server.repository.AppSessionRepository;
import com.abhinavgpt.server.repository.BilledPeriodRepository;
import com.abhinavgpt.server.repository.ClientBlockRepository;
import com.abhinavgpt.server.repository.ClientNameRepository;
import com.abhinavgpt.server.repository.ClientProfileRepository;
import com.abhinavgpt.server.repository.ClientRuleRepository;
import com.abhinavgpt.server.repository.InvoiceRepository;
import com.abhinavgpt.server.repository.TimesheetNoteRepository;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;

@Service
public class ClientBlockService {

    private static final int MAX_BLOCKS = 2000;
    private static final int MAX_NAME = 200;
    private static final Duration LONGEST = Duration.ofHours(48);

    private final AppSessionRepository sessions;
    private final ClientBlockRepository blocks;
    private final ClientRuleRepository rules;
    private final BilledPeriodRepository billed;
    private final ClientProfileRepository profiles;
    private final TimesheetNoteRepository notes;
    private final ClientNameRepository names;
    private final InvoiceRepository invoices;

    public ClientBlockService(AppSessionRepository sessions, ClientBlockRepository blocks, ClientRuleRepository rules, BilledPeriodRepository billed,
                              ClientProfileRepository profiles, TimesheetNoteRepository notes, ClientNameRepository names, InvoiceRepository invoices) {
        this.invoices = invoices;
        this.names = names;
        this.notes = notes;
        this.sessions = sessions;
        this.billed = billed;
        this.profiles = profiles;
        this.blocks = blocks;
        this.rules = rules;
    }

    @Transactional
    public List<ClientBlockRequest> assign(List<ClientBlockRequest> requests) {
        if (requests.isEmpty() || requests.size() > MAX_BLOCKS) throw badRequest("send 1 to " + MAX_BLOCKS + " blocks");
        rejectWithoutTime(requests);
        List<ClientBlockRequest> replaced = new ArrayList<>();
        for (ClientBlockRequest request : requests) {
            rejectIfBilled(request.from(), request.to(), request.client(), request.project());
            for (ClientBlock old : blocks.findOverlapping(request.from(), request.to())) {
                Instant from = latest(old.startedAt(), request.from());
                Instant to = earliest(old.endedAt(), request.to());
                replaced.add(new ClientBlockRequest(from, to, old.client(), old.project()));
                blocks.delete(old);
                save(old.startedAt(), from, old.client(), old.project());
                save(to, old.endedAt(), old.client(), old.project());
            }
            if (request.client() != null) save(request.from(), request.to(), ClientNames.clean(request.client()), request.project());
        }
        return replaced;
    }

    /** Gives time that no client has. Time that a billed period of the client covers stays open, so a timer can always end. */
    @Transactional
    public List<ClientBlockRequest> give(List<ClientBlockRequest> open) {
        List<ClientBlockRequest> given = open.stream().filter(range -> billedBy(range.from(), range.to(), range.client(), range.project()).isEmpty()).toList();
        given.forEach(range -> save(range.from(), range.to(), ClientNames.clean(range.client()), range.project()));
        return given;
    }

    @Transactional
    public void rename(String from, String to) {
        if (from == null || to == null || to.isBlank() || to.length() > MAX_NAME) throw badRequest("send the old and the new name");
        String name = to.strip();
        if (ClientNames.isReserved(name)) throw new ResponseStatusException(HttpStatus.CONFLICT, name + " is reserved");
        boolean isTaken = !name.equalsIgnoreCase(from)
            && names.findAll().stream().anyMatch(known -> known.equalsIgnoreCase(name));
        if (isTaken) throw new ResponseStatusException(HttpStatus.CONFLICT, name + " already exists");
        rules.renameClient(from, name);
        blocks.findByClient(from).forEach(block ->
            blocks.save(new ClientBlock(block.id(), block.startedAt(), block.endedAt(), name, block.project(), block.billedId())));
        billed.findByClient(from).forEach(period -> billed.save(period.named(name)));
        notes.rename(from, name);
        names.renameTimers(from, name);
        invoices.rename(from, name);
        profiles.rename(from, name);
    }

    private void rejectWithoutTime(List<ClientBlockRequest> requests) {
        requests.forEach(ClientBlockService::check);
        boolean onlyGives = requests.stream().allMatch(request -> request.client() != null);
        if (onlyGives && requests.stream().noneMatch(request -> hasTime(request.from(), request.to()))) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "No work is recorded at this time. Add time instead.");
        }
    }

    private boolean hasTime(Instant from, Instant to) {
        return sessions.findSessionsOverlapping(from, to).stream().anyMatch(session -> !"idle".equals(session.getKind()));
    }

    void rejectIfBilled(Instant from, Instant to, String newClient, String newProject) {
        billedBy(from, to, newClient, newProject).ifPresent(period -> { throw isBilledNow(period); });
    }

    private Optional<BilledPeriod> billedBy(Instant from, Instant to, String newClient, String newProject) {
        return billed.findOverlapping(from, to).stream().filter(period -> holdsTime(period, from, to)
            || newClient != null && period.holds(ClientNames.clean(newClient), newProject)).findFirst();
    }

    boolean isBilled(Instant from, Instant to) {
        return billed.findOverlapping(from, to).stream().anyMatch(period -> holdsTime(period, from, to));
    }

    private boolean holdsTime(BilledPeriod period, Instant from, Instant to) {
        return blocks.findOverlapping(latest(from, period.startedAt()), earliest(to, period.endedAt())).stream()
            .anyMatch(block -> period.holds(block.client(), block.project()));
    }

    static ResponseStatusException isBilledNow(BilledPeriod period) {
        return new ResponseStatusException(HttpStatus.CONFLICT, period.client() + " is billed from " + period.fromDate()
            + " to " + period.toDate() + ". Reopen that period on Clients first.");
    }

    private void save(Instant from, Instant to, String client, String project) {
        if (from.isBefore(to)) blocks.save(new ClientBlock(null, from, to, client, project, null));
    }

    private static void check(ClientBlockRequest request) {
        if (request.from() == null || request.to() == null || !request.from().isBefore(request.to())
            || Duration.between(request.from(), request.to()).compareTo(LONGEST) > 0) {
            throw badRequest("a block needs a start before its end and at most " + LONGEST.toHours() + " hours");
        }
        if (request.client() != null && (request.client().isBlank() || request.client().length() > MAX_NAME)) {
            throw badRequest("the client name is empty or too long");
        }
    }

    private static Instant latest(Instant a, Instant b) {
        return a.isAfter(b) ? a : b;
    }

    private static Instant earliest(Instant a, Instant b) {
        return a.isBefore(b) ? a : b;
    }

    private static ResponseStatusException badRequest(String message) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, message);
    }
}
