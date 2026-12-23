pragma Singleton
import QtQuick

Item {
    id: root
    readonly property var sessions: query.data ?? []
    readonly property var running: sessions.find(session => session.status === "running")
    readonly property bool active: running !== undefined
    readonly property real target: running?.targetSeconds ?? 1
    readonly property real endsAt: active ? Date.parse(running.startedAt) + target * 1000 : 0
    property real now: Date.now()
    readonly property real remaining: Math.max(0, (endsAt - now) / 1000)
    readonly property real progress: active ? 1 - remaining / target : 0
    property bool ending: false
    signal finished()

    Query { id: query; path: "/api/pomodoro" + Format.query({ date: Session.today, dayStartHour: Settings.dayStartHour }) }

    onActiveChanged: { now = Date.now(); ending = false }

    Timer {
        interval: 1000
        repeat: true
        running: root.active
        triggeredOnStart: true
        onTriggered: {
            root.now = Date.now()
            if (root.remaining > 0 || root.ending) return
            Desktop.notify("Focus session finished", root.running.goal)
            root.end(false)
        }
    }

    function start(goal, minutes) {
        Api.send("POST", "/api/pomodoro/start", { goal: goal, targetSeconds: minutes * 60 })
    }

    function end(discard) {
        if (!running || ending) return
        ending = true
        Api.send("POST", "/api/pomodoro/" + running.id + "/end?discard=" + discard, undefined, ok => {
            if (ok) finished()
            else ending = false
        })
    }

    function toggle() {
        if (active) end(false)
        else start("", Settings.focusMinutes)
    }
}
