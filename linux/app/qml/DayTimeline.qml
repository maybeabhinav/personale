import QtQuick

Timeline {
    id: root
    property var sessions: []
    property bool byClient: Settings.byClient && !Session.hasNoRules
    readonly property int shortestBreak: 300
    property var log: []
    isToday: Session.date === Session.today
    blocks: [...(byClient ? clientBlocks() : sessions), ...awayBlocks(), ...excludedBlocks()].sort((a, b) => offset(a.startTime) - offset(b.startTime))
    readonly property var legend: {
        if (!byClient)
            return []
        const sums = {}
        for (const entry of log)
            if (!entry.away && !entry.excluded)
                sums[entry.client ?? ""] = (sums[entry.client ?? ""] ?? 0) + entry.seconds
        return Object.entries(sums).sort((a, b) => b[1] - a[1]).map(([client, seconds]) => ({
                    name: Session.label(client) || "No client",
                    color: client ? Session.clientColor(client) : Theme.strongBorder,
                    seconds: seconds
                }))
    }

    function awayBlocks() {
        return log.filter(entry => entry.away && entry.seconds >= shortestBreak).map(entry => ({
                    startTime: Format.timeOf(entry.from),
                    endTime: Format.timeOf(entry.to),
                    from: entry.from,
                    to: entry.to,
                    durationSeconds: entry.seconds,
                    name: "Away",
                    away: entry
                }))
    }

    function excludedBlocks() {
        return log.filter(entry => entry.excluded).map(entry => ({
                    startTime: Format.timeOf(entry.from),
                    endTime: Format.timeOf(entry.to),
                    from: entry.from,
                    to: entry.to,
                    durationSeconds: entry.seconds,
                    name: "Excluded",
                    excluded: entry
                }))
    }

    function clientBlocks() {
        const blocks = []
        let isCut = false
        for (const entry of log) {
            const last = blocks[blocks.length - 1]
            const isNear = last && !isCut && Date.parse(entry.from) - Date.parse(last.to) < 300000
            if (entry.excluded)
                isCut = true
            if (entry.away || entry.excluded)
                continue
            isCut = false
            if (isNear && (last.client === entry.client || entry.seconds < 120)) {
                last.to = entry.to
                last.durationSeconds += entry.seconds
            } else
                blocks.push({
                    client: entry.client,
                    from: entry.from,
                    to: entry.to,
                    durationSeconds: entry.seconds
                })
        }
        return blocks.map(block => ({
                    startTime: Format.timeOf(block.from),
                    endTime: Format.timeOf(block.to),
                    from: block.from,
                    to: block.to,
                    lastTime: Format.timeOf(Math.max(Date.parse(block.from), Date.parse(block.to) - 60000)),
                    durationSeconds: block.durationSeconds,
                    name: Session.label(block.client) || "No client",
                    color: block.client ? Session.clientColor(block.client) : Theme.strongBorder
                }))
    }
}
