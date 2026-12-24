pragma Singleton
import QtQuick

Item {
    id: root
    readonly property var sessions: query.data ?? []
    readonly property var running: sessions.find(session => session.status === "running")
    readonly property bool ready: query.ready
    readonly property string problem: query.error
    readonly property bool active: running !== undefined
    readonly property real target: running?.targetSeconds ?? 1
    readonly property real endsAt: active ? Date.parse(running.startedAt) + target * 1000 : 0
    property real now: Date.now()
    readonly property real remaining: Math.max(0, (endsAt - now) / 1000)
    readonly property real progress: active ? 1 - remaining / target : 0
    property bool ending: false
    property bool starting: false
    property int announced: -1
    property real nextTry: 0
    signal finished

    Query {
        id: query
        snapshot: false
        path: "/api/pomodoro" + Format.query({
            date: Session.today,
            dayStartHour: Settings.dayStartHour
        })
    }

    onActiveChanged: {
        now = Date.now()
        ending = false
        nextTry = 0
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.active
        triggeredOnStart: true
        onTriggered: {
            root.now = Date.now()
            if (root.remaining > 0 || root.ending || root.now < root.nextTry)
                return
            if (root.announced !== root.running.id)
                Desktop.notify("Focus session finished", root.running.goal)
            root.announced = root.running.id
            root.nextTry = root.now + 30000
            root.end(false)
        }
    }

    function start(goal, minutes, client, done) {
        if (starting || active)
            return
        starting = true
        Api.send("POST", "/api/pomodoro/start", {
            goal: goal,
            targetSeconds: minutes * 60,
            client: client || null
        }, ok => {
            starting = false
            if (ok)
                done?.()
        })
    }

    function end(discard) {
        if (!running || ending)
            return
        ending = true
        const session = running
        Api.send("POST", "/api/pomodoro/" + running.id + "/end?discard=" + discard, undefined, (ok, saved) => {
            if (ok && !discard && session.client)
                Session.showGiven(saved)
            if (ok)
                finished()
            else
                ending = false
        })
    }

    function extend(minutes) {
        if (running && !ending)
            Api.send("POST", "/api/pomodoro/" + running.id + "/extend?minutes=" + minutes, undefined, undefined)
    }

    function toggle() {
        if (active)
            end(false)
        else
            start("", Settings.focusMinutes, "")
    }
}
