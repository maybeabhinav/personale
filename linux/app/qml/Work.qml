pragma Singleton
import QtQuick

Item {
    id: root
    readonly property string path: "/api/clients/work"
    readonly property var current: query.data
    readonly property string error: query.error
    readonly property var running: current?.work ?? null
    readonly property string name: running ? Session.fullName(running.client, running.project) : ""
    property bool busy: false

    Query {
        id: query
        snapshot: false
        path: "/api/clients/current"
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
            Session.toast("Working for " + Session.fullName(started.client, started.project) + ". Open time goes to it when you stop", done => takeBack(started, done))
            if (started.ended)
                Rules.showGiven(started.ended.given, started.ended.client, started.ended.project)
        })
    }

    function stop() {
        if (busy)
            return
        busy = true
        Api.send("DELETE", path, undefined, (ok, ended) => {
            busy = false
            if (!ok)
                return
            if (ended.given.length)
                Rules.showGiven(ended.given, ended.client, ended.project)
            else
                Session.toast("No open time since " + Format.timeOf(ended.startedAt) + ", so nothing went to " + Session.fullName(ended.client, ended.project), undefined)
        })
    }

    /** Ends only the work it belongs to, and nobody keeps the time. */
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
                Api.send("DELETE", path, undefined, (ok, ended) => ok && ended.given.length ? Rules.clearBlocks(ended.given, done) : done(ok, ended))
        })
    }
}
