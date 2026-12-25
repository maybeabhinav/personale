import QtQuick

Item {
    id: root
    readonly property int limit: 100
    readonly property int shortestItem: 120
    readonly property int shortestBreak: 600
    /** All of it changes at once, so a row is never made from the new report and the old log. */
    readonly property var day: {
        if (!reportQuery.data || !logQuery.data)
            return {
                log: [],
                openLog: [],
                known: []
            }
        const report = Given.onReport(reportQuery.data, Session.date, reportQuery.revision)
        const log = Given.onLog(logQuery.data, logQuery.revision).filter(entry => !entry.excluded)
        const openLog = log.filter(entry => !entry.away && !entry.client && !entry.point)
        const times = {}
        for (const entry of openLog)
            times[keyOf(entry)] = [...(times[keyOf(entry)] ?? []),
                {
                    from: entry.from,
                    to: entry.to
                }
            ]
        return {
            report: report,
            log: log,
            openLog: openLog,
            known: report.unmatched.map(item => Object.assign({}, item, {
                    times: times[keyOf(item)] ?? []
                }))
        }
    }
    readonly property var report: day.report
    readonly property bool ready: reportQuery.ready && logQuery.ready
    readonly property bool confirmed: reportQuery.confirmed && logQuery.confirmed
    /** Every change of this day is saved, and the answers on screen hold it. */
    readonly property bool isSettled: ready && confirmed && !error && [inputQuery, pauseQuery].every(query => !query.path || query.confirmed) && !Given.isWaiting(Session.date, Math.min(reportQuery.revision, logQuery.revision))
    readonly property string error: reportQuery.error || logQuery.error || inputQuery.error || pauseQuery.error
    readonly property var log: day.log
    readonly property var openLog: day.openLog
    readonly property var known: day.known
    readonly property var items: known.filter(item => item.seconds >= shortestItem)
    readonly property var breaks: log.filter(entry => entry.away && entry.seconds >= shortestBreak && !answered.includes(keyOf(entry)))
    /** Time that counts although nobody touched the computer for so long that the server wants an answer. */
    readonly property var untouched: (inputQuery.data ?? []).filter(time => time.review && !Given.isAnswered("input" + time.id, inputQuery.revision)).map(time => Object.assign({
            untouched: true
        }, time))
    /** All pauses of 3 to 10 minutes that nobody answered are one item. They are in no sum. The sides are copied, because an object inside an answer follows the next answer. */
    readonly property var pauses: {
        const parts = (pauseQuery.path && pauseQuery.data?.[0]?.parts || []).filter(pause => !Given.isAnswered("pause" + pause.id, pauseQuery.revision)).map(pause => Object.assign({}, pause, {
                    pause: true,
                    app: "",
                    detail: "Short pause",
                    client: null,
                    before: Object.assign({}, pause.before),
                    after: Object.assign({}, pause.after),
                    suggestion: pause.client ? {
                        client: pause.client,
                        project: pause.project,
                        why: "before and after"
                    } : null
                }))
        return parts.length === 0 ? [] : [
            {
                pauses: true,
                parts: parts,
                seconds: sum(parts),
                times: parts.map(pause => ({
                            away: true,
                            from: pause.from,
                            to: pause.to
                        }))
            }
        ]
    }
    /** What was done on another device once. Its time is not known, so it is in no sum. */
    readonly property var points: log.filter(entry => entry.point && !answered.includes(keyOf(entry)))
    readonly property var answered: Settings.answered[Session.date] ?? []
    readonly property var visits: {
        const isCut = known.length >= limit
        const keys = known.filter(item => item.seconds >= shortestItem === isCut).map(keyOf)
        const small = openLog.filter(entry => keys.includes(keyOf(entry)) !== isCut)
        return {
            visits: true,
            count: small.length,
            entries: small,
            seconds: openSeconds - sum(items),
            times: small.map(entry => ({
                        from: entry.from,
                        to: entry.to
                    })),
            rows: known.filter(item => item.seconds < shortestItem)
        }
    }
    /** What is not an item of unassigned time. */
    readonly property var others: [...untouched, ...breaks, ...pauses, ...points]
    readonly property string othersText: textOf([[untouched.length, "time without input", "times without input"], [breaks.length, "break", "breaks"], [pauses[0]?.parts.length ?? 0, "short pause", "short pauses"], [points.length, "action without a time", "actions without a time"]])
    readonly property var open: [...items, ...others, ...(visits.count > 0 && visits.seconds > 0 ? [visits] : [])]

    readonly property real totalSeconds: report?.totalSeconds ?? 0
    readonly property real openSeconds: report?.unmatchedSeconds ?? 0
    readonly property real internalSeconds: sum((report?.clients ?? []).filter(entry => entry.client === Session.internalClient))
    readonly property real clientSeconds: sum(report?.clients ?? []) - internalSeconds
    readonly property real awaySeconds: sum(log.filter(entry => entry.away && entry.seconds >= Entries.shortestAway))
    /** The recorded time and its parts, in the order of the timeline. */
    readonly property var totals: {
        const seconds = {}
        for (const entry of report?.clients ?? [])
            seconds[entry.client] = (seconds[entry.client] ?? 0) + entry.seconds
        const line = (name, seconds, extra) => Object.assign({
                name: name,
                seconds: seconds
            }, extra)
        const openItems = textOf([[items.length, "item", "items"], [visits.count, "short visit", "short visits"]])
        return [line("Recorded", totalSeconds, {
                isStrong: true
            }), line("Client time", clientSeconds), ...Session.inOrder(Object.keys(seconds)).filter(name => name !== Session.internalClient).map(name => line(name, seconds[name], {
                    client: name
                })), ...(internalSeconds ? [line("Not client work", internalSeconds)] : []), ...(openSeconds ? [line("Unassigned", openSeconds, {
                        detail: openItems
                    })] : []), ...(awaySeconds ? [line("Away", awaySeconds, {
                        detail: "not in recorded time"
                    })] : [])]
    }
    readonly property string openText: [textOf([[items.length, "item", "items"], [visits.count, "short visit", "short visits"]]), othersText].filter(part => part).join(", ")

    visible: false

    function textOf(counts) {
        return counts.filter(count => count[0] > 0).map(count => Format.plural(...count)).join(", ")
    }

    function sum(entries) {
        return entries.reduce((sum, entry) => sum + entry.seconds, 0)
    }

    function nameOf(entry) {
        return entry.visits ? Format.plural(entry.count, "short visit", "short visits") : entry.pauses ? Format.plural(entry.parts.length, "short pause", "short pauses") : entry.away ? "Away " + Entries.timesOf(entry) : entry.untouched ? "No input " + Entries.timesOf(entry) : Session.nameOf(entry)
    }

    /** A break that was a break, or an action that stays without a time. */
    function settle(entry) {
        if (entry.pauses) {
            Entries.answerPauses(entry.parts, () => null)
            return
        }
        if (entry.untouched) {
            Entries.answerInput(entry, "break")
            return
        }
        const [date, key] = [Session.date, keyOf(entry)]
        Entries.answer(key)
        Session.toast(entry.away ? "It was a break" : "It stays without a time", done => {
            Entries.takeBack(date, key)
            done(true)
        })
    }

    /** The log has the time of this action already, and the report does not. */
    function awaits(key) {
        const isIt = entry => "point" + entry.from === key
        return known.length < limit && openLog.some(isIt) && !known.some(item => item.times.some(isIt))
    }

    function keyOf(entry) {
        return entry.visits ? "visits" : entry.pauses ? "pauses" : entry.away ? "away" + entry.from : entry.point ? "point" + entry.from : entry.untouched ? "untouched" + entry.id : Rules.itemKey(entry)
    }

    Query {
        id: reportQuery
        live: Session.date === Session.today
        path: Session.range("/api/clients/report", Session.date, Session.date, {
            unmatchedLimit: root.limit
        })
    }
    Query {
        id: logQuery
        live: Session.date === Session.today
        path: Session.day("/api/clients/log")
    }
    Query {
        id: inputQuery
        live: Session.date === Session.today
        waits: !Session.hasStarted
        path: root.log.some(entry => entry.noInput?.some(part => !part.answer)) ? Session.range("/api/clients/no-input", Session.date, Session.date) : ""
    }
    Query {
        id: pauseQuery
        live: Session.date === Session.today
        waits: !Session.hasStarted
        path: root.log.some(entry => entry.away && entry.seconds >= 180 && entry.seconds < root.shortestBreak) ? Session.range("/api/clients/pauses", Session.date, Session.date) : ""
    }
}
