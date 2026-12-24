import QtQuick

Item {
    id: root
    readonly property int limit: 100
    readonly property int shortestItem: 120
    readonly property int shortestBreak: 600
    readonly property var report: Given.onReport(reportQuery.data, Session.date, reportQuery.revision)
    readonly property bool ready: reportQuery.ready && logQuery.ready
    readonly property bool confirmed: reportQuery.confirmed && logQuery.confirmed
    /** Every change of this day is saved, and the answers on screen hold it. */
    readonly property bool isSettled: ready && confirmed && !error && !Given.isWaiting(Session.date, Math.min(reportQuery.revision, logQuery.revision))
    readonly property string error: reportQuery.error || logQuery.error
    readonly property var log: Given.onLog(logQuery.data ?? [], logQuery.revision).filter(entry => !entry.excluded)
    readonly property var openLog: log.filter(entry => !entry.away && !entry.client && !entry.point)
    readonly property var times: {
        const times = {}
        for (const entry of openLog)
            times[keyOf(entry)] = [...(times[keyOf(entry)] ?? []),
                {
                    from: entry.from,
                    to: entry.to
                }
            ]
        return times
    }
    readonly property var known: (report?.unmatched ?? []).map(item => Object.assign({}, item, {
            times: times[keyOf(item)] ?? []
        }))
    readonly property var items: known.filter(item => item.seconds >= shortestItem)
    readonly property var breaks: log.filter(entry => entry.away && entry.seconds >= shortestBreak && !answered.includes(keyOf(entry)))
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
    readonly property var open: [...items, ...breaks, ...points, ...(visits.count > 0 && visits.seconds > 0 ? [visits] : [])]

    readonly property real totalSeconds: report?.totalSeconds ?? 0
    readonly property real openSeconds: report?.unmatchedSeconds ?? 0
    readonly property real internalSeconds: sum((report?.clients ?? []).filter(entry => entry.client === Session.internalClient))
    readonly property real clientSeconds: sum(report?.clients ?? []) - internalSeconds
    readonly property string openText: [[items.length, "item", "items"], [visits.count, "short visit", "short visits"], [breaks.length, "break", "breaks"], [points.length, "action without a time", "actions without a time"]].filter(part => part[0] > 0).map(part => Format.plural(...part)).join(", ")

    visible: false

    function sum(entries) {
        return entries.reduce((sum, entry) => sum + entry.seconds, 0)
    }

    function keyOf(entry) {
        return entry.visits ? "visits" : entry.away ? "away" + entry.from : entry.point ? "point" + entry.from : Rules.itemKey(entry)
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
}
