package com.abhinavgpt.server.service;

import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.entity.TitleEvent;
import com.abhinavgpt.server.repository.AppSessionRepository;
import org.springframework.data.relational.core.mapping.event.AfterSaveEvent;
import org.springframework.stereotype.Component;
import org.springframework.transaction.event.TransactionalEventListener;

import java.util.Comparator;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

/** The shortest name of a project folder that is a keyword for no other recorded folder. */
@Component
class FolderNames {

    private final AppSessionRepository sessions;
    private final Set<ProjectFolder> known = ConcurrentHashMap.newKeySet();
    private final Map<String, String> names = new ConcurrentHashMap<>();
    private volatile boolean isLoaded;

    FolderNames(AppSessionRepository sessions) {
        this.sessions = sessions;
    }

    /** Null without a folder. A folder that is no repository has its whole path as its name. */
    String of(ProjectFolder folder) {
        if (folder == null) return null;
        if (folder.repository() == null) return folder.root();
        if (!isLoaded) load();
        return names.computeIfAbsent(folder.root(), root -> shortest(folder));
    }

    /** What the tracker sent for this path, for a folder in it, or for a folder with this name. Null when none is known. */
    String contextOf(String text) {
        if (!isLoaded) load();
        String folded = ClientMatcher.fold(text);
        return known.stream().filter(folder -> folder.isAt(folded) || (folded + "/").startsWith(ClientMatcher.fold(folder.root()) + "/"))
            .max(Comparator.comparingInt(folder -> folder.root().length()))
            .map(folder -> (folder.repository() == null ? "" : folder.repository() + ": ") + (folder.isAt(folded) ? folder.root() : text)).orElse(null);
    }

    @TransactionalEventListener(fallbackExecution = true)
    public void learn(AfterSaveEvent<?> event) {
        if (event.getEntity() instanceof AppSession session) learn(session.getEnrichedContext());
        if (event.getEntity() instanceof TitleEvent title) learn(title.enrichedContext());
    }

    private void load() {
        sessions.findContexts().forEach(this::learn);
        isLoaded = true;
    }

    private void learn(String context) {
        ProjectFolder folder = ProjectFolder.of(context);
        if (folder != null && known.add(folder)) names.clear();
    }

    private String shortest(ProjectFolder folder) {
        String root = folder.root();
        for (int slash = root.lastIndexOf('/'); slash > 0; slash = root.lastIndexOf('/', slash - 1)) {
            String name = root.substring(slash + 1);
            if (isOnlyFor(folder, ClientMatcher.fold(name))) return name;
        }
        return root;
    }

    private boolean isOnlyFor(ProjectFolder folder, String keyword) {
        return known.stream().noneMatch(other -> !ProjectFolder.isSame(folder, other) && other.matches(keyword));
    }
}
