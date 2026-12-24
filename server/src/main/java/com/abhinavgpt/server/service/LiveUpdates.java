package com.abhinavgpt.server.service;

import com.abhinavgpt.server.dto.NowChanged;
import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.entity.BrowserEvent;
import com.abhinavgpt.server.entity.ClientBlock;
import com.abhinavgpt.server.entity.ClientRule;
import com.abhinavgpt.server.entity.Exclusion;
import com.abhinavgpt.server.entity.PomodoroSession;
import com.abhinavgpt.server.entity.TitleEvent;
import jakarta.annotation.PreDestroy;
import org.springframework.context.event.ContextClosedEvent;
import org.springframework.context.event.EventListener;
import org.springframework.data.relational.core.mapping.event.AfterDeleteEvent;
import org.springframework.data.relational.core.mapping.event.AfterSaveEvent;
import org.springframework.http.MediaType;
import org.springframework.stereotype.Component;
import org.springframework.transaction.event.TransactionalEventListener;
import org.springframework.web.servlet.mvc.method.annotation.ResponseBodyEmitter;

import java.io.IOException;
import java.time.Instant;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/** Tells every open app that what is recorded now has changed, but not what it is. */
@Component
public class LiveUpdates {

    private static final String COMMENT = ":\n\n";
    private static final long PAUSE_MILLIS = 1000;
    /** The caches forget and the events of one switch arrive in this time. */
    private static final long SETTLE_MILLIS = 25;
    private static final long KEEP_ALIVE_SECONDS = 25;
    private static final Set<Class<?>> SHOWN_NOW = Set.of(AppSession.class, TitleEvent.class, BrowserEvent.class, ClientBlock.class,
        ClientRule.class, Exclusion.class, PomodoroSession.class);

    private final Set<ResponseBodyEmitter> clients = ConcurrentHashMap.newKeySet();
    private final AtomicBoolean isPlanned = new AtomicBoolean();
    private final ScheduledExecutorService sender = Executors.newSingleThreadScheduledExecutor(
        Thread.ofPlatform().name("live-updates").daemon().factory());
    private volatile long nextAt = System.nanoTime();

    LiveUpdates() {
        sender.scheduleWithFixedDelay(() -> send(COMMENT), KEEP_ALIVE_SECONDS, KEEP_ALIVE_SECONDS, TimeUnit.SECONDS);
    }

    /** The first comment sends the headers, so the app knows at once that it is connected. */
    public ResponseBodyEmitter connect() {
        ResponseBodyEmitter client = new ResponseBodyEmitter(0L);
        client.onCompletion(() -> clients.remove(client));
        clients.add(client);
        send(client, COMMENT);
        return client;
    }

    int connected() {
        return clients.size();
    }

    @TransactionalEventListener(fallbackExecution = true)
    public void afterSave(AfterSaveEvent<?> event) {
        if (SHOWN_NOW.contains(event.getType())) plan();
    }

    @TransactionalEventListener(fallbackExecution = true)
    public void afterDelete(AfterDeleteEvent<?> event) {
        if (SHOWN_NOW.contains(event.getType())) plan();
    }

    @TransactionalEventListener(classes = NowChanged.class, fallbackExecution = true)
    public void plan() {
        if (clients.isEmpty() || !isPlanned.compareAndSet(false, true)) return;
        long wait = Math.max(TimeUnit.MILLISECONDS.toNanos(SETTLE_MILLIS), nextAt - System.nanoTime());
        sender.schedule(this::tell, wait, TimeUnit.NANOSECONDS);
    }

    private void tell() {
        nextAt = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(PAUSE_MILLIS);
        isPlanned.set(false);
        send("event: change\ndata: {\"at\":\"" + Instant.now() + "\"}\n\n");
    }

    private void send(String text) {
        clients.forEach(client -> send(client, text));
    }

    private void send(ResponseBodyEmitter client, String text) {
        try {
            client.send(text, MediaType.TEXT_PLAIN);
        } catch (IOException | IllegalStateException gone) {
            clients.remove(client);
        }
    }

    /** An open stream would hold the end of the server for 30 seconds. */
    @EventListener(ContextClosedEvent.class)
    public void disconnect() {
        clients.forEach(ResponseBodyEmitter::complete);
    }

    @PreDestroy
    void stop() {
        sender.shutdownNow();
    }
}
