pragma Singleton
import QtQuick

/** Whether time is recorded now, with the words for the tracking bar. The bar widget uses the same words. */
Item {
    id: root
    readonly property bool canStartServer: Api.baseUrl === Settings.localUrl && Desktop.installed
    readonly property var current: Work.current
    /** The window before Personale stays the subject while you look at Personale. */
    readonly property bool isSelf: isPersonale(current)
    readonly property var before: (beforeQuery.data ?? []).filter(row => !row.away && !row.excluded && !row.point && row.app && !isPersonale(row)).pop() ?? null
    readonly property var shown: isSelf ? before : current?.app ? current : null
    readonly property string shownName: !shown ? "" : (isSelf ? "Before: " : "") + Session.appName(shown) + (shown.folder ? " · " + shown.folder : "")

    /** The tracker reports every 10 minutes. For work on another device it also waits for the next action. */
    readonly property int longestSilence: 720 + (current?.bundleId === "t3code-remote" ? Settings.remoteGapMinutes * 60 : 0)
    /** Null when the tracker has never sent anything. */
    readonly property var silence: query.data?.trackerSilentSeconds
    readonly property bool hasReported: silence !== null
    readonly property bool hasAnswer: query.ready
    /** Words for the wait only when it is long enough to see. */
    property bool isSlow: false
    Timer {
        running: root.kind === "starting" && !root.isSlow
        interval: 600
        onTriggered: root.isSlow = true
    }
    onKindChanged: isSlow = false
    readonly property bool isQuiet: Desktop.trackerRunning && (!hasReported || silence > longestSilence)
    /** After a pause or a sleep the last report is old. The tracker gets this time to send the next one. */
    property int patience: 15000
    /** Two looks that are this far apart had a sleep between them. */
    property int longestGap: 90000
    property real quietSince: 0
    property real heardAt: 0
    property bool isSilent: false
    readonly property bool isOverdue: Desktop.resumesAt > 0 && Session.clock.getTime() - Desktop.resumesAt > 30000

    /** The bar widget has the same order. */
    readonly property string kind: {
        const isPaused = Desktop.installed && !Desktop.trackerRunning
        if (Desktop.trackerFailed || isPaused && isOverdue)
            return "stopped"
        if (!Api.online)
            return "unreachable"
        if (isPaused)
            return "paused"
        if (isSilent)
            return "silent"
        if (Work.error || query.error)
            return "error"
        if (!Desktop.known || !current || !current.app && !hasAnswer)
            return "starting"
        return current.app ? "recording" : hasReported ? "away" : "waiting"
    }
    readonly property bool isRecording: kind === "recording"
    readonly property string until: Desktop.resumesAt > 0 ? Format.timeOf(Desktop.resumesAt) : ""
    readonly property string name: ({
            starting: isSlow ? "Checking…" : "",
            unreachable: "Server not reachable",
            stopped: "Tracker stopped",
            paused: until ? "Paused until " + until : "Paused",
            silent: "Tracker silent",
            error: "Server error",
            waiting: "Nothing received yet",
            recording: "Tracking",
            away: "Away"
        })[kind] ?? ""
    readonly property string problem: {
        if (kind === "unreachable")
            return (Api.baseUrl === Settings.localUrl ? "The server is not running." : "Cannot reach " + Api.baseUrl + ".") + (Desktop.trackerRunning ? " New time is kept until it returns." : Desktop.installed ? " New time is not recorded." : "")
        if (kind === "stopped")
            return "The tracker stopped. New time is not recorded."
        if (kind === "silent")
            return "The tracker has sent nothing " + (hasReported ? "for " + Format.duration(silence) : "yet") + ". New time may be missing."
        if (kind === "error")
            return "The server could not say what is tracked. Your recorded time is safe."
        return kind === "paused" && !until ? "Tracking is paused. New time is not recorded." : ""
    }
    readonly property string remedy: kind === "unreachable" ? (canStartServer ? "Start server" : "Try again") : ({
            stopped: "Start tracker",
            silent: "Restart tracker",
            paused: "Resume",
            error: "Try again"
        })[kind] ?? ""

    readonly property var reason: current?.reason ?? null
    readonly property var owner: isSelf ? before : reason?.kind === "work" ? Work.running : reason?.kind === "focus" ? FocusTimer.running : current
    readonly property string client: isRecording ? owner?.client ?? "" : ""
    readonly property string clientName: Session.fullName(client, owner?.project) || "Unassigned"
    readonly property string why: !isRecording || isSelf ? "" : !reason ? Rules.conflictText(current) : ({
            work: "working for " + (Work.running?.client ?? ""),
            focus: "focus session"
        })[reason.kind] ?? Rules.reasonText(reason)

    onIsQuietChanged: listen()

    function isPersonale(item) {
        return /^personale(-app)?$/i.test(item?.bundleId ?? item?.app ?? "")
    }

    function listen() {
        const now = Date.now()
        if (!isQuiet)
            quietSince = 0
        else if (!quietSince || now - heardAt > longestGap)
            quietSince = now
        heardAt = now
        isSilent = isQuiet && now - quietSince >= patience
    }

    function repair() {
        if (kind === "unreachable" && canStartServer)
            Desktop.startBackend()
        else if (kind === "unreachable" || kind === "error")
            Api.refresh()
        else if (kind === "silent")
            Desktop.restartTracker()
        else
            Desktop.startTracker()
    }

    function logPath() {
        return "/api/clients/log" + Format.query({
            date: Session.today,
            dayStartHour: Settings.dayStartHour
        })
    }

    /** Opens the choices for the window that is recorded now. Its last row in the log knows the time and the folder. */
    function change() {
        const now = shown
        if (!now)
            return
        Api.ask("GET", logPath(), undefined, (ok, log) => {
            const row = ok ? log.filter(entry => !entry.away && !entry.excluded && !entry.point && entry.app === now.app && entry.domain === now.domain && entry.detail === now.detail).pop() : null
            Session.assignRequested(Object.assign({}, now, row))
        })
    }

    Query {
        id: beforeQuery
        live: false
        snapshot: false
        path: root.isSelf ? root.logPath() : ""
    }
    Connections {
        target: Session
        function onClockChanged() {
            root.listen()
        }
    }
    Query {
        id: query
        snapshot: false
        path: "/api/tracking/state"
        onDataChanged: root.listen()
    }
}
