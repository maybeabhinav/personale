package com.abhinavgpt.server.entity;

import org.springframework.data.annotation.Id;
import org.springframework.data.relational.core.mapping.Table;

import java.time.Instant;

@Table("app_sessions")
public class AppSession {

    @Id
    private Long id;
    private String appName;
    private String bundleId;
    private String windowTitle;
    private String enrichedContext;
    private String kind = "active";
    private Instant startedAt;
    private Instant endedAt;
    private Integer maxSeconds;
    private boolean endGuessed;
    private String threadId;
    private boolean privateWindow;
    private String pause;

    public AppSession() {}

    public AppSession(String appName, String bundleId, String windowTitle, Instant startedAt) {
        this.appName = appName;
        this.bundleId = bundleId;
        this.windowTitle = windowTitle;
        this.startedAt = startedAt;
    }

    public static AppSession idleBlock(Instant startedAt, Instant endedAt) {
        AppSession session = new AppSession("Away", null, null, startedAt);
        session.setKind("idle");
        session.setEndedAt(endedAt);
        return session;
    }

    public AppSession during(Instant from, Instant to) {
        AppSession part = new AppSession(appName, bundleId, windowTitle, from);
        part.id = id;
        part.enrichedContext = enrichedContext;
        part.kind = kind;
        part.endedAt = to;
        part.maxSeconds = maxSeconds;
        part.threadId = threadId;
        part.privateWindow = privateWindow;
        part.pause = pause;
        return part;
    }

    public Long getId() { return id; }
    public void setId(Long id) { this.id = id; }

    public String getAppName() { return appName; }
    public void setAppName(String appName) { this.appName = appName; }

    public String getBundleId() { return bundleId; }
    public void setBundleId(String bundleId) { this.bundleId = bundleId; }

    public String getWindowTitle() { return windowTitle; }
    public void setWindowTitle(String windowTitle) { this.windowTitle = windowTitle; }

    public String getEnrichedContext() { return enrichedContext; }
    public void setEnrichedContext(String enrichedContext) { this.enrichedContext = enrichedContext; }

    public String getThreadId() { return threadId; }
    public void setThreadId(String threadId) { this.threadId = threadId; }

    /** Its title and its site are never stored. */
    public boolean isPrivateWindow() { return privateWindow; }
    public void setPrivateWindow(boolean privateWindow) { this.privateWindow = privateWindow; }

    /** Set when the time away was only a pause at the computer: `open` until the owner leaves it as a break, then `kept`. */
    public String getPause() { return pause; }
    public void setPause(String pause) { this.pause = pause; }

    public String getKind() { return kind; }
    public void setKind(String kind) { this.kind = kind; }

    public Instant getStartedAt() { return startedAt; }
    public void setStartedAt(Instant startedAt) { this.startedAt = startedAt; }

    public Instant getEndedAt() { return endedAt; }
    public void setEndedAt(Instant endedAt) { this.endedAt = endedAt; }

    public Integer getMaxSeconds() { return maxSeconds; }
    public void setMaxSeconds(Integer maxSeconds) { this.maxSeconds = maxSeconds; }

    public boolean isEndGuessed() { return endGuessed; }
    public void setEndGuessed(boolean endGuessed) { this.endGuessed = endGuessed; }
}
