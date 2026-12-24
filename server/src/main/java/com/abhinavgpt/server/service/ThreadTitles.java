package com.abhinavgpt.server.service;

import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.entity.TitleEvent;
import com.abhinavgpt.server.repository.TitleEventRepository;
import com.abhinavgpt.server.service.ActivityTimeService.Activity;
import org.springframework.data.relational.core.mapping.event.AfterSaveEvent;
import org.springframework.stereotype.Component;
import org.springframework.transaction.event.TransactionalEventListener;

import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.Map;
import java.util.Set;

/** All titles that each recorded T3 Code thread had, the last one last. */
@Component
class ThreadTitles {

    private final TitleEventRepository titles;
    private Map<String, Set<Activity>> known;

    ThreadTitles(TitleEventRepository titles) {
        this.titles = titles;
    }

    /** The same object as long as no thread has a new title. */
    synchronized Map<String, Set<Activity>> all() {
        if (known == null) {
            Map<String, Set<Activity>> found = new HashMap<>();
            titles.findThreadTitles().forEach(title -> add(found, title));
            known = found;
        }
        return known;
    }

    /** Null for a thread that was never recorded. */
    String lastOf(String thread) {
        Set<Activity> names = all().get(thread);
        return names == null ? null : names.stream().toList().getLast().title();
    }

    @TransactionalEventListener(fallbackExecution = true)
    public void learn(AfterSaveEvent<?> event) {
        if (event.getEntity() instanceof AppSession s) learn(new TitleEvent(null, s.getBundleId(), s.getWindowTitle(), null, s.getThreadId(), s.getStartedAt()));
        if (event.getEntity() instanceof TitleEvent title) learn(title);
    }

    private synchronized void learn(TitleEvent title) {
        if (known == null || title.threadId() == null || known.getOrDefault(title.threadId(), Set.of()).contains(Activity.of(title))) return;
        Map<String, Set<Activity>> more = new HashMap<>(known);
        add(more, title);
        known = more;
    }

    private static void add(Map<String, Set<Activity>> found, TitleEvent title) {
        found.merge(title.threadId(), Set.of(Activity.of(title)), (old, one) -> {
            Set<Activity> both = new LinkedHashSet<>(old);
            both.addAll(one);
            return both;
        });
    }
}
