import QtQuick
import QtQuick.Layouts

/** Recorded time per day, by client, by category or by focus. The gray part is all other recorded time. */
ColumnLayout {
    id: root
    property string by: "clients"
    property string from
    property string to
    property string client
    /** Undefined is all projects, an empty text is the time without a project. */
    property var project
    property bool live: false
    property bool hasLegend: false
    property var trend: []
    readonly property bool byMonth: Date.parse(to) - Date.parse(from) > 93 * 86400000
    readonly property var days: {
        if (by === "focus")
            return trend.map(day => ({
                        date: day.date,
                        total: day.totalSeconds,
                        parts: [
                            {
                                name: "Focus categories",
                                seconds: day.productiveSeconds
                            }
                        ]
                    }))
        if (by === "categories")
            return (categoryDays.data?.days ?? []).map(day => ({
                        date: day.date,
                        total: day.totalTrackedSeconds,
                        parts: day.categories.map(part => ({
                                    name: part.category,
                                    seconds: part.seconds
                                }))
                    }))
        const map = {}
        for (const row of (clientDays.data ?? []).filter(row => !client || row.client === client && (project === undefined || (row.project ?? "") === project))) {
            const day = map[row.date] ?? (map[row.date] = {
                    date: row.date,
                    total: 0,
                    parts: []
                })
            day.total += row.seconds
            if (row.client)
                day.parts.push({
                    name: row.client,
                    seconds: row.seconds
                })
        }
        return Object.values(map)
    }
    readonly property var sums: {
        const sums = {}
        for (const day of days)
            for (const part of day.parts)
                sums[part.name] = (sums[part.name] ?? 0) + part.seconds
        return Object.entries(sums).sort((a, b) => b[1] - a[1]).map(([name, seconds]) => ({
                    name: Session.label(name),
                    key: name,
                    color: colorOf(name),
                    isSplit: by === "clients" && Session.sharesColor(name),
                    seconds: seconds
                }))
    }
    readonly property bool isReady: by === "focus" ? trend.length > 0 : by === "clients" ? clientDays.ready : categoryDays.ready
    readonly property var bars: {
        if (!isReady)
            return []
        const map = {}
        for (let date = from; date && date <= to; date = Format.addDays(date, 1))
            map[keyOf(date)] = map[keyOf(date)] ?? {
                date: date,
                total: 0,
                parts: {}
            }
        for (const day of days) {
            const bar = map[keyOf(day.date)]
            if (!bar)
                continue
            bar.total += day.total
            for (const part of day.parts)
                bar.parts[part.name] = (bar.parts[part.name] ?? 0) + part.seconds
        }
        return Object.values(map).map(bar => ({
                    date: bar.date,
                    total: bar.total,
                    summary: summaryOf(bar),
                    parts: [...sums].reverse().filter(sum => bar.parts[sum.key] > 0).map(sum => ({
                                color: sum.color,
                                isSplit: sum.isSplit,
                                seconds: bar.parts[sum.key]
                            }))
                }))
    }
    signal picked(string date)

    function keyOf(date) {
        return byMonth ? date.slice(0, 7) : date
    }
    function colorOf(name) {
        return by === "clients" ? Session.clientColor(name) : by === "categories" ? Theme.category(name) : Theme.accent
    }
    function summaryOf(bar) {
        const head = (byMonth ? Qt.formatDate(Format.parse(bar.date), "MMMM yyyy") : Format.longDate(bar.date)) + "   " + (bar.total ? Format.duration(bar.total) : "nothing recorded")
        const parts = Object.entries(bar.parts).sort((a, b) => b[1] - a[1]).map(([name, seconds]) => ({
                    name: name,
                    seconds: seconds
                }))
        const shown = Format.adding([...parts,
            {
                seconds: bar.total - Format.total(parts)
            }
        ], bar.total).slice(0, -1)
        return [head, ...shown.slice(0, 6).map(part => Session.label(part.name) + "  " + Format.duration(part.seconds))].join("\n")
    }

    spacing: Theme.gap
    Query {
        id: clientDays
        live: root.live
        path: root.by === "clients" && root.from ? Session.range("/api/clients/days", root.from, root.to) : ""
    }
    Query {
        id: categoryDays
        live: root.live
        path: root.by === "categories" && root.from ? Session.range("/api/stats/range", root.from, root.to) : ""
    }
    Placeholder {
        query: root.by === "clients" ? clientDays : root.by === "categories" ? categoryDays : null
        rows: 4
        Layout.fillHeight: true
    }
    DayBars {
        visible: root.isReady
        Layout.fillWidth: true
        Layout.fillHeight: true
        bars: root.bars
        byMonth: root.byMonth
        onPicked: date => {
            if (!root.byMonth)
                root.picked(date)
        }
    }
    Legend {
        readonly property real total: root.days.reduce((sum, day) => sum + day.total, 0)
        readonly property real named: Format.total(root.sums)
        visible: root.hasLegend && entries.length > 0
        entries: [...root.sums, ...(total > named ? [
                    {
                        name: root.by === "clients" ? "Unassigned" : "Other time",
                        color: Theme.strongBorder,
                        seconds: total - named
                    }
                ] : [])]
    }
}
