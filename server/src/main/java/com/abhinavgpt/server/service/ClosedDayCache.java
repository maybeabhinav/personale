package com.abhinavgpt.server.service;

import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.entity.BilledPeriod;
import com.abhinavgpt.server.entity.BrowserEvent;
import com.abhinavgpt.server.entity.CategoryMapping;
import com.abhinavgpt.server.entity.CategoryThreshold;
import com.abhinavgpt.server.entity.ClientBlock;
import com.abhinavgpt.server.entity.DomainCategoryMapping;
import com.abhinavgpt.server.entity.Exclusion;
import com.abhinavgpt.server.entity.TitleEvent;
import com.abhinavgpt.server.entity.TrackingRule;
import org.springframework.core.annotation.Order;
import org.springframework.data.relational.core.mapping.event.AfterDeleteEvent;
import org.springframework.data.relational.core.mapping.event.AfterSaveEvent;
import org.springframework.stereotype.Component;
import org.springframework.transaction.event.TransactionalEventListener;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.BiFunction;
import java.util.function.Supplier;

@Component
public class ClosedDayCache {

    private static final int MAX_ENTRIES = 4_000;
    static final int DAYS_PER_READ = 31;
    private static final Set<String> WITHOUT_THRESHOLDS = Set.of("activities", "range");
    private static final Set<Class<?>> TIMED = Set.of(
        AppSession.class, BrowserEvent.class, TitleEvent.class, ClientBlock.class,
        BilledPeriod.class, Exclusion.class);
    private static final Set<Class<?>> CATEGORY_SETTINGS = Set.of(
        CategoryMapping.class, DomainCategoryMapping.class, CategoryThreshold.class, TrackingRule.class);

    private record Key(String kind, LocalDate date, ZoneId zone, int dayStartHour) {
        Instant end() {
            return date.plusDays(1).atStartOfDay(zone).plusHours(dayStartHour).toInstant();
        }
    }

    private final Map<Key, Object> results = new ConcurrentHashMap<>();
    private final AtomicLong version = new AtomicLong();
    private final Object filling = new Object();

    @SuppressWarnings("unchecked")
    public <T> T get(String kind, LocalDate date, ZoneId zone, int dayStartHour, Instant now, Supplier<T> compute) {
        Key key = new Key(kind, date, zone, dayStartHour);
        if (now.isBefore(key.end())) return compute.get();
        Object known = results.get(key);
        if (known != null) return (T) known;
        long before = version.get();
        T result = compute.get();
        keep(key, result, before);
        return result;
    }

    /** Computes all missing closed days of a range from a few large reads instead of several reads per day. */
    public <S, T> void fill(String kind, LocalDate from, LocalDate to, ZoneId zone, int dayStartHour, Instant now,
                            BiFunction<LocalDate, LocalDate, S> load, BiFunction<LocalDate, S, T> compute) {
        if (missing(kind, from, to, zone, dayStartHour, now).size() < 2) return;
        synchronized (filling) {
            List<LocalDate> missing = missing(kind, from, to, zone, dayStartHour, now);
            for (int at = 0; at < missing.size(); at += DAYS_PER_READ) {
                List<LocalDate> part = missing.subList(at, Math.min(missing.size(), at + DAYS_PER_READ));
                long before = version.get();
                S loaded = load.apply(part.getFirst(), part.getLast());
                part.forEach(date -> keep(new Key(kind, date, zone, dayStartHour), compute.apply(date, loaded), before));
            }
        }
    }

    private List<LocalDate> missing(String kind, LocalDate from, LocalDate to, ZoneId zone, int dayStartHour, Instant now) {
        return from.datesUntil(to.plusDays(1)).filter(date -> {
            Key key = new Key(kind, date, zone, dayStartHour);
            return !now.isBefore(key.end()) && !results.containsKey(key);
        }).toList();
    }

    private void keep(Key key, Object result, long before) {
        if (results.size() >= MAX_ENTRIES) results.clear();
        results.put(key, result);
        if (version.get() != before) results.remove(key, result);
    }

    @Order(2)
    @TransactionalEventListener(fallbackExecution = true)
    public void forgetAfterSave(AfterSaveEvent<?> event) {
        if (TIMED.contains(event.getType())) {
            forgetDaysAfter(startOf(event.getEntity()));
        } else if (event.getType() == CategoryThreshold.class) {
            version.incrementAndGet();
            results.keySet().removeIf(key -> !WITHOUT_THRESHOLDS.contains(key.kind()));
        } else if (CATEGORY_SETTINGS.contains(event.getType())) {
            forgetAll();
        }
    }

    @Order(2)
    @TransactionalEventListener(fallbackExecution = true)
    public void forgetAfterDelete(AfterDeleteEvent<?> event) {
        if (TIMED.contains(event.getType()) && event.getEntity() != null) {
            forgetDaysAfter(startOf(event.getEntity()));
        } else if (TIMED.contains(event.getType()) || CATEGORY_SETTINGS.contains(event.getType())) {
            forgetAll();
        }
    }

    private void forgetDaysAfter(Instant start) {
        version.incrementAndGet();
        results.keySet().removeIf(key -> key.end().isAfter(start));
    }

    private void forgetAll() {
        version.incrementAndGet();
        results.clear();
    }

    private static Instant startOf(Object entity) {
        return switch (entity) {
            case AppSession session -> session.getStartedAt();
            case BrowserEvent page -> page.getTimestamp();
            case TitleEvent title -> title.timestamp();
            case ClientBlock block -> block.startedAt();
            case BilledPeriod period -> period.startedAt();
            case Exclusion exclusion -> exclusion.startedAt();
            default -> Instant.MIN;
        };
    }
}
