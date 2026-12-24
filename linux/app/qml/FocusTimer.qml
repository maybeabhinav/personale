pragma Singleton
import QtQuick

Item {
    id: root
    readonly property var running: query.data ?? null
    readonly property bool active: running !== null
    readonly property real target: running?.targetSeconds ?? 1
    readonly property real endsAt: active ? Date.parse(running.startedAt) + target * 1000 : 0
    property real now: Date.now()
    readonly property real remaining: Math.max(0, (endsAt - now) / 1000)
    readonly property real progress: active ? 1 - remaining / target : 0
    property bool isWatched: true
    property bool ending: false
    property bool starting: false
    property var known: null
    property int settled: 0
    property real nextTry: 0
    signal finished

    Query {
        id: query
        snapshot: false
        path: "/api/pomodoro/active"
    }

    onRunningChanged: {
        const before = known
        known = running
        if (before?.id === running?.id)
            return
        now = Date.now()
        nextTry = 0
        if (before && !ending && before.id !== settled)
            settle(before)
    }

    /** The server ends a session at its planned end. The app only asks for the result. */
    Timer {
        interval: 1000
        repeat: true
        running: root.active
        triggeredOnStart: true
        onTriggered: {
            root.now = Date.now()
            if (root.remaining > 0 || root.now < root.nextTry)
                return
            root.nextTry = root.now + 5000
            Api.refreshLive()
        }
    }

    Timer {
        interval: 300
        running: root.isWatched && Api.online
        onTriggered: {
            const [from, oldest] = [Format.addDays(Settings.focusCheckedOn || Session.today, -1), Format.addDays(Session.today, -60)]
            root.showMissed(from < oldest ? oldest : from)
        }
    }

    function ask(date, done) {
        Api.ask("GET", "/api/pomodoro" + Format.query({
            date: date,
            dayStartHour: Settings.dayStartHour
        }), undefined, (ok, sessions) => {
            if (ok)
                done(sessions)
        }, true)
    }

    function settle(session) {
        settled = session.id
        ask(Session.dayOf(session.startedAt), sessions => {
            const ended = sessions.find(other => other.id === session.id)
            if (ended?.status === "completed" && ended.durationSeconds >= ended.targetSeconds)
                Desktop.notify("Focus session finished", ended.goal)
            if (ended?.given.length)
                Api.changed()
            if (ended)
                showResult(ended)
            if (!active)
                finished()
        })
    }

    /** Sessions that ended while nobody saw the app, from this date until today. */
    function showMissed(date) {
        ask(date, sessions => {
            sessions.filter(session => session.id > Settings.focusSeen).sort((a, b) => a.id - b.id).forEach(showResult)
            if (date < Session.today)
                showMissed(Format.addDays(date, 1))
            else
                Settings.focusCheckedOn = Session.today
        })
    }

    function showResult(session) {
        if (!isWatched || session.id === Settings.focusSeen || session.status !== "completed" || session.given.length === 0)
            return
        Settings.focusSeen = session.id
        const seconds = session.given.reduce((sum, range) => sum + (Date.parse(range.to) - Date.parse(range.from)) / 1000, 0)
        Session.toast(Format.duration(seconds) + " of the focus session counts for " + Session.label(session.client), done => Rules.clearBlocks(session.given, done))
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
        const id = running.id
        Api.send("POST", "/api/pomodoro/" + id + "/end?discard=" + discard, undefined, (ok, saved) => {
            ending = false
            if (!ok)
                return
            settled = id
            showResult(saved)
            finished()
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
