package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.ClientSettings;
import com.abhinavgpt.server.entity.ClientProfile;
import com.abhinavgpt.server.repository.ClientProfileRepository;
import com.abhinavgpt.server.repository.ProjectRateRepository;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.math.BigDecimal;
import java.util.List;
import java.util.Map;
import java.util.stream.StreamSupport;

@Service
public class ClientProfileService {

    private static final int MAX_CURRENCY = 10;
    private static final int MAX_NAME = 200;

    private final ClientProfileRepository profiles;
    private final ProjectRateRepository projectRates;

    public ClientProfileService(ClientProfileRepository profiles, ProjectRateRepository projectRates) {
        this.profiles = profiles;
        this.projectRates = projectRates;
    }

    public List<ClientSettings> list() {
        Map<String, Map<String, BigDecimal>> rates = projectRates.findAll();
        return StreamSupport.stream(profiles.findAll().spliterator(), false).map(profile -> of(profile, rates)).toList();
    }

    ClientSettings find(String client) {
        return profiles.findById(client).map(profile -> of(profile, projectRates.findAll())).orElse(unknown(client));
    }

    static ClientSettings unknown(String client) {
        return new ClientSettings(client, null, null, false, null, null, Map.of());
    }

    /** A request without project rates keeps the saved ones. An empty object removes them. */
    @Transactional
    public void save(ClientSettings profile) {
        String currency = clean(profile.currency());
        boolean isWrong = profile.client() == null || profile.client().isBlank() || isNegative(profile.rate()) || isNegative(profile.monthlyHours())
            || currency != null && currency.length() > MAX_CURRENCY
            || profile.projectRates() != null && profile.projectRates().entrySet().stream().anyMatch(rate -> rate.getKey().isBlank()
                || rate.getKey().length() > MAX_NAME || rate.getValue() == null || isNegative(rate.getValue()));
        if (isWrong) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                "a profile needs a client, no negative numbers, a currency of at most " + MAX_CURRENCY + " characters and a rate for each named project");
        }
        profiles.upsert(profile.client(), profile.rate(), profile.monthlyHours(), profile.archived(), clean(profile.address()), currency);
        if (profile.projectRates() != null) projectRates.replace(profile.client(), profile.projectRates());
    }

    private static ClientSettings of(ClientProfile profile, Map<String, Map<String, BigDecimal>> rates) {
        return new ClientSettings(profile.client(), profile.rate(), profile.monthlyHours(), profile.archived(), profile.address(),
            profile.currency(), rates.getOrDefault(profile.client(), Map.of()));
    }

    private static boolean isNegative(BigDecimal number) {
        return number != null && number.signum() < 0;
    }

    private static String clean(String text) {
        return text == null || text.isBlank() ? null : text.strip();
    }
}
