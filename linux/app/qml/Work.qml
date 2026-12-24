pragma Singleton
import QtQuick

Item {
    id: root
    readonly property string path: "/api/clients/work"
    readonly property var current: query.data
    readonly property string error: query.error
    readonly property var running: current?.work ?? null
    readonly property bool isRunning: running !== null
    readonly property string name: running ? Session.fullName(running.client, running.project) : ""
    property bool busy: false

    onIsRunningChanged: if (!isRunning)
        showLast()

    Query {
        id: query
        snapshot: false
        path: "/api/clients/current"
    }

    Timer {
        interval: 300
        running: FocusTimer.isWatched && Api.online && Session.hasStarted
        onTriggered: root.showLast()
    }

    function start(client, project) {
        if (busy)
            return
        busy = true
        Api.send("POST", path, {
            client: client,
            project: project || null,
            dayStartHour: Settings.dayStartHour
        }, (ok, started) => {
            busy = false
            if (!ok)
                return
            if (started.ended)
                Settings.workSeen = started.ended.id
            const given = started.ended?.given.length ? givenText(started.ended, "") : "Unassigned time goes to it when you stop"
            Session.toast("Working for " + Session.fullName(started.client, started.project) + ". " + given, done => takeBack(started, done))
        })
    }

    function end(done) {
        Api.send("DELETE", path, undefined, (ok, ended) => {
            if (ok)
                Settings.workSeen = ended.id
            done(ok, ended)
        })
    }

    function stop() {
        if (busy)
            return
        busy = true
        end((ok, ended) => {
            busy = false
            if (!ok)
                return
            if (ended.given.length)
                showGiven(ended, "")
            else
                Session.toast("All time is assigned since " + Format.timeOf(ended.startedAt) + ", so nothing went to " + Session.fullName(ended.client, ended.project), undefined)
        })
    }

    /** The server or the bar can end the work too. The result is shown once. */
    function showLast() {
        if (!FocusTimer.isWatched)
            return
        Api.ask("GET", path + "/last", undefined, (ok, last) => {
            if (!ok || !last?.given.length || last.id === Settings.workSeen)
                return
            Settings.workSeen = last.id
            showGiven(last, " of the work on " + Format.shortDate(Session.dayOf(last.startedAt)))
        }, true)
    }

    function givenText(ended, source) {
        return Format.duration(ended.seconds) + source + " counts for " + Session.fullName(ended.client, ended.project)
    }

    function showGiven(ended, source) {
        Session.toast(givenText(ended, source), done => undo(ended, done))
    }

    /** Time that was given to somebody else later stays there. */
    function undo(ended, done) {
        Api.send("POST", path + "/" + ended.id + "/undo", undefined, done)
    }

    /** Ends only the work it belongs to. Nobody keeps the time, and the work that ran before runs again. */
    function takeBack(started, done) {
        Api.ask("GET", path, undefined, (ok, now) => {
            if (!ok)
                done(false, now)
            else if (now?.startedAt !== started.startedAt)
                done(false, {
                    status: 409,
                    message: "This work has ended already"
                })
            else
                end((ok, ended) => ok ? undo(ended, (ok, answer) => ok && started.ended ? Api.send("POST", path + "/" + started.ended.id + "/resume", undefined, done) : done(ok, answer)) : done(ok, ended))
        })
    }
}
