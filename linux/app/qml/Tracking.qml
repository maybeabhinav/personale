pragma Singleton
import QtQuick

/** Whether time is recorded now, with the words for the status bar and the banner. The bar widget uses the same words. */
Item {
    id: root
    readonly property bool isLocal: Api.baseUrl === Settings.localUrl
    readonly property var current: Work.current
    /** The tracker reports every 10 minutes. For work on another device it also waits for the next action. */
    readonly property int longestSilence: 720 + (current?.bundleId === "t3code-remote" ? Settings.remoteGapMinutes * 60 : 0)
    readonly property real silence: query.data?.trackerSilentSeconds ?? 0
    readonly property bool isQuiet: Desktop.trackerRunning && silence > longestSilence
    /** After a pause or a sleep the last report is old. The tracker gets this time to send the next one. */
    property int patience: 15000
    property real quietSince: 0
    property bool isSilent: false

    readonly property string kind: !Api.online ? "unreachable" : Desktop.trackerFailed ? "stopped" : Desktop.installed && !Desktop.trackerRunning ? "paused" : isSilent ? "silent" : Work.error ? "error" : current?.app ? "recording" : "away"
    readonly property bool isRecording: kind === "recording"
    readonly property string until: Desktop.resumesAt > 0 ? Format.timeOf(Desktop.resumesAt) : ""
    readonly property string name: ({
            unreachable: "Server not reachable",
            stopped: "Tracker stopped",
            paused: until ? "Paused until " + until : "Paused",
            silent: "Tracker silent",
            error: "Server error",
            recording: "Recording",
            away: "Away"
        })[kind]
    readonly property string problem: {
        if (kind === "unreachable")
            return (isLocal ? "The server is not running." : "Cannot reach " + Api.baseUrl + ".") + (Desktop.trackerRunning ? " New time is kept until it returns." : Desktop.installed ? " New time is not recorded." : "")
        if (kind === "stopped")
            return "The tracker stopped. New time is not recorded."
        if (kind === "silent")
            return "The tracker has sent nothing for " + Format.duration(silence) + ". New time may be missing."
        return kind === "paused" && !until ? "Tracking is paused. New time is not recorded." : ""
    }
    readonly property string remedy: kind === "unreachable" ? (!isLocal ? "Change address" : Desktop.installed ? "Start server" : "") : ({
            stopped: "Start tracker",
            silent: "Restart tracker",
            paused: "Resume tracking"
        })[kind] ?? ""

    readonly property var reason: current?.reason ?? null
    readonly property var owner: reason?.kind === "work" ? Work.running : reason?.kind === "focus" ? FocusTimer.running : current
    readonly property string client: isRecording ? owner?.client ?? "" : ""
    readonly property string clientName: Session.fullName(client, owner?.project) || "No client"
    readonly property string why: !isRecording || !reason ? "" : ({
            rule: "rule “" + reason.keyword + "”",
            block: "given by hand",
            work: "working for " + (Work.running?.client ?? ""),
            focus: "focus session"
        })[reason.kind] ?? ""

    onIsQuietChanged: listen()

    function listen() {
        if (!isQuiet)
            quietSince = 0
        else if (!quietSince)
            quietSince = Date.now()
        isSilent = isQuiet && Date.now() - quietSince >= patience
    }

    function repair() {
        if (kind === "unreachable" && !isLocal)
            Session.serverEditRequested()
        else if (kind === "unreachable")
            Desktop.startBackend()
        else if (kind === "silent")
            Desktop.restartTracker()
        else
            Desktop.startTracker()
    }

    /** Opens the choices for the window that is recorded now. Its last row in the log knows the time and the folder. */
    function change() {
        const shown = current
        if (!shown?.app)
            return
        Api.ask("GET", "/api/clients/log" + Format.query({
            date: Session.today,
            dayStartHour: Settings.dayStartHour
        }), undefined, (ok, log) => {
            const row = ok ? log.filter(entry => !entry.away && !entry.excluded && entry.app === shown.app && entry.domain === shown.domain && entry.detail === shown.detail).pop() : null
            Session.assignRequested(Object.assign({}, shown, row))
        })
    }

    Query {
        id: query
        snapshot: false
        path: "/api/tracking/state"
        onDataChanged: root.listen()
    }
}
