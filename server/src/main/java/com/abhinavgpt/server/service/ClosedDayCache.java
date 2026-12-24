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
import org.springframework.transaction.support.TransactionSynchronizationManager;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.BiConsumer;
import java.util.function.BiFunction;
import java.util.function.Supplier;

@Component
public class ClosedDayCache {

    /** Two years, so that a year can be compared with the year before. */
    private static final int MAX_DAYS_PER_KIND = 750;
    private static final int DAYS_PER_READ = 31;
    private static final Set<String> WITHOUT_THRESHOLDS = Set.of("activities", "spans", "points", "range");
    private static final Set<Class<?>> TIMED = Set.of(
        AppSession.class, BrowserEvent.class, TitleEvent.class, ClientBlock.class,
        BilledPeriod.class, Exclusion.class);
    private static final Set<Class<?>> CATEGORY_SETTINGS = Set.of(
        CategoryMapping.class, DomainCategoryMapping.class, CategoryThreshold.class, TrackingRule.class);

    private record Day(LocalDate date, ZoneId zone, int dayStartHour) {
        Instant end() {
            return date.plusDays(1).atStartOfDay(zone).plusHours(dayStartHour).toInstant();
        }
    }

    private final Map<String, Map<Day, Object>> results = new ConcurrentHashMap<>();
    private final AtomicLong version = new AtomicLong();
    private final Object filling = new Object();
    private final Object storing = new Object();

    public <T> T get(String kind, LocalDate date, ZoneId zone, int dayStartHour, Instant now, Supplier<T> compute) {
        Day day = new Day(date, zone, dayStartHour);
        T known = find(kind, day);
        if (known != null) return known;
        long before = version.get();
        T result = compute.get();
        keep(kind, day, result, now, before);
        return result;
    }

    /** The results of several days. The missing ones are computed from a few large reads instead of several reads per day. */
    public <S, T> Map<LocalDate, T> days(String kind, List<LocalDate> dates, ZoneId zone, int dayStartHour, Instant now,
                                         BiFunction<LocalDate, LocalDate, S> load, BiFunction<LocalDate, S, T> compute) {
        Map<LocalDate, T> found = new LinkedHashMap<>();
        Runnable complete = () -> {
            dates.forEach(date -> found.put(date, find(kind, new Day(date, zone, dayStartHour))));
            for (List<LocalDate> part : parts(dates.stream().filter(date -> found.get(date) == null).toList())) {
                long before = version.get();
                S loaded = load.apply(part.getFirst(), part.getLast());
                for (LocalDate date : part) {
                    T result = compute.apply(date, loaded);
                    found.put(date, result);
                    keep(kind, new Day(date, zone, dayStartHour), result, now, before);
                }
            }
        };
        long missing = dates.stream().filter(date -> find(kind, new Day(date, zone, dayStartHour)) == null).count();
        if (missing < 2 || isInTransaction()) {
            complete.run();
        } else {
            synchronized (filling) {
                complete.run();
            }
        }
        return found;
    }

    private static List<List<LocalDate>> parts(List<LocalDate> dates) {
        List<List<LocalDate>> parts = new ArrayList<>();
        for (LocalDate date : dates) {
            if (parts.isEmpty() || !date.isBefore(parts.getLast().getFirst().plusDays(DAYS_PER_READ))) parts.add(new ArrayList<>());
            parts.getLast().add(date);
        }
        return parts;
    }

    /** A transaction must see its own changes, and nobody else may see them before the commit. */
    private static boolean isInTransaction() {
        return TransactionSynchronizationManager.isActualTransactionActive();
    }

    @SuppressWarnings("unchecked")
    private <T> T find(String kind, Day day) {
        return isInTransaction() ? null : (T) results.getOrDefault(kind, Map.of()).get(day);
    }

    private void keep(String kind, Day day, Object result, Instant now, long before) {
        if (isInTransaction() || now.isBefore(day.end())) return;
        synchronized (storing) {
            if (version.get() != before) return;
            Map<Day, Object> known = results.computeIfAbsent(kind, key -> new ConcurrentHashMap<>());
            if (known.size() >= MAX_DAYS_PER_KIND) known.clear();
            known.put(day, result);
        }
    }

    @Order(2)
    @TransactionalEventListener(fallbackExecution = true)
    public void forgetAfterSave(AfterSaveEvent<?> event) {
        if (TIMED.contains(event.getType())) {
            forgetDaysAfter(startOf(event.getEntity()));
        } else if (event.getType() == CategoryThreshold.class) {
            forget((kind, days) -> {
                if (!WITHOUT_THRESHOLDS.contains(kind)) days.clear();
            });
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
        forget((kind, days) -> days.keySet().removeIf(day -> day.end().isAfter(start)));
    }

    void forgetAll() {
        forget((kind, days) -> days.clear());
    }

    /** The new version is visible only after the removal, so nobody can store a result of a removed day under it. */
    private void forget(BiConsumer<String, Map<Day, Object>> removal) {
        synchronized (storing) {
            results.forEach(removal);
            version.incrementAndGet();
        }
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
