pragma Singleton
import QtQuick

Item {
    id: root
    readonly property var running: query.data ?? null
    readonly property bool active: running !== null
    readonly property bool isKnown: query.confirmed
    readonly property string problem: query.error
    readonly property real target: running?.targetSeconds ?? 1
    readonly property real endsAt: active ? Date.parse(running.startedAt) + target * 1000 : 0
    property real now: Date.now()
    readonly property real remaining: Math.max(0, (endsAt - now) / 1000)
    readonly property real progress: active ? 1 - remaining / target : 0
    property bool isWatched: true
    /** The window is in use, so the end is shown there and not on the desktop. */
    property bool hasFocus: false
    /** An end that is older is history and no news. */
    readonly property int newsMs: 120000
    /** A session belongs to the server that showed it. */
    property int visit: 0
    property bool ending: false
    property bool starting: false
    property var known: null
    property int settled: 0
    property real nextTry: 0
    signal finished

    Connections {
        target: Api
        function onBaseUrlChanged() {
            const wasActive = root.known !== null
            root.visit++
            root.known = null
            root.settled = 0
            root.ending = false
            if (wasActive)
                root.finished()
        }
    }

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
            if (root.now - root.endsAt > root.newsMs)
                root.finished()
            if (root.remaining > 0 || root.now < root.nextTry)
                return
            root.nextTry = root.now + 5000
            Api.refreshLive()
        }
    }

    Timer {
        interval: 300
        running: root.isWatched && Api.online && Session.hasStarted
        onTriggered: {
            const [from, oldest] = [Format.addDays(Settings.focusCheckedOn || Session.today, -1), Format.addDays(Session.today, -60)]
            root.showMissed(from < oldest ? oldest : from)
        }
    }

    function ask(dates, done, failed) {
        Api.ask("GET", "/api/pomodoro" + Format.query(Object.assign({
            dayStartHour: Settings.dayStartHour
        }, dates)), undefined, (ok, sessions) => {
            if (ok)
                done(sessions)
            else
                failed?.()
        }, true)
    }

    function settle(session) {
        settled = session.id
        const origin = visit
        const close = () => {
            if (!active)
                finished()
        }
        ask({
            date: Session.dayOf(session.startedAt)
        }, sessions => {
            if (origin !== visit)
                return
            const ended = sessions.find(other => other.id === session.id)
            if (ended?.given.length)
                Api.changed()
            if (ended)
                announce(ended)
            close()
        }, () => {
            if (origin === visit)
                close()
        })
    }

    function announce(ended) {
        const isNews = ended.status === "completed" && ended.durationSeconds >= ended.targetSeconds && !active && Date.now() - Date.parse(ended.endedAt) <= newsMs
        const [title, text] = ["Focus session finished", Math.floor(ended.durationSeconds / 60) + " min recorded."]
        if (isNews && !hasFocus)
            Desktop.notify(title, text)
        else if (isNews && ended.given.length === 0)
            Session.toast(title + ". " + text, undefined)
        showResult(ended)
    }

    /** Sessions that ended while nobody saw the app, from this date until today. */
    function showMissed(date) {
        ask({
            from: date,
            date: Session.today
        }, sessions => {
            sessions.filter(session => session.id > Settings.focusSeen).sort((a, b) => a.id - b.id).forEach(showResult)
            Settings.focusCheckedOn = Session.today
        })
    }

    function showResult(session) {
        if (!isWatched || session.id === Settings.focusSeen || session.status !== "completed" || session.given.length === 0)
            return
        Settings.focusSeen = session.id
        const seconds = session.given.reduce((sum, range) => sum + (Date.parse(range.to) - Date.parse(range.from)) / 1000, 0)
        Session.toast(Format.duration(seconds) + " of the focus session counts for " + Session.label(session.client), done => Api.send("POST", endPath(session.id, true), undefined, done))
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

    /** After its end a discard takes back only the time that its client still has. */
    function endPath(id, discard) {
        return "/api/pomodoro/" + id + "/end?discard=" + discard
    }

    function end(discard) {
        if (!running || ending)
            return
        ending = true
        const [session, id, origin] = [running, running.id, visit]
        Api.send("POST", endPath(id, discard), undefined, (ok, saved) => {
            if (origin !== visit)
                return
            ending = false
            if (!ok) {
                if (running?.id !== id)
                    settle(session)
                return
            }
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
