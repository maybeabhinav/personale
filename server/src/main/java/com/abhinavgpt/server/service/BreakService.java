package com.abhinavgpt.server.service;

import com.abhinavgpt.server.entity.AppSession;
import com.abhinavgpt.server.repository.AppSessionRepository;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

@Service
public class BreakService {

    static final String OFFLINE_APP = "Offline work";
    static final String OFFLINE_ID = "offline";
    private static final int MAX_TITLE = 200;

    private final AppSessionRepository sessions;

    public BreakService(AppSessionRepository sessions) {
        this.sessions = sessions;
    }

    @Transactional
    public void describe(long id, String title) {
        AppSession session = sessions.findById(id).filter(BreakService::isBreak)
            .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "no break with id " + id));
        if (session.getEndedAt() == null) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "this break has not ended yet");
        }
        String text = title == null ? "" : title.strip();
        if (text.length() > MAX_TITLE) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "title must have at most " + MAX_TITLE + " characters");
        }
        boolean isWork = !text.isEmpty();
        session.setKind(isWork ? "active" : "idle");
        session.setAppName(isWork ? OFFLINE_APP : "Away");
        session.setBundleId(isWork ? OFFLINE_ID : null);
        session.setWindowTitle(isWork ? text : null);
        sessions.save(session);
    }

    static boolean isBreak(AppSession session) {
        return "idle".equals(session.getKind()) || OFFLINE_ID.equals(session.getBundleId());
    }
}
