import QtQuick

Timeline {
    id: root
    property var sessions: []
    property bool byClient: Settings.byClient
    property var log: []
    isToday: Session.date === Session.today
    blocks: byClient ? clientBlocks() : sessions

    function clientBlocks() {
        const blocks = []
        for (const entry of log) {
            const last = blocks[blocks.length - 1]
            const isNear = last && Date.parse(entry.from) - Date.parse(last.to) < 300000
            if (entry.away)
                continue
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
                    durationSeconds: block.durationSeconds,
                    name: Session.label(block.client) || "No client",
                    color: block.client ? Session.clientColor(block.client) : Theme.strongBorder
                }))
    }
}
