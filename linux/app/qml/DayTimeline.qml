import QtQuick

Timeline {
    id: root
    property bool byClient: Settings.byClient && !Session.hasNoRules
    readonly property int shortestBreak: 300
    readonly property int longestSeam: 60000
    tintOf: item => colorOf(ownerOf(item))
    property var log: []
    isToday: Session.date === Session.today
    points: log.filter(entry => entry.point)
    blocks: [...ownedBlocks(), ...awayBlocks(), ...excludedBlocks()].sort((a, b) => Date.parse(a.from) - Date.parse(b.from))
    readonly property var legend: {
        const sums = {}
        for (const entry of log.filter(entry => !entry.away && !entry.excluded && !entry.point)) {
            const owner = ownerOf(entry)
            sums[owner] = (sums[owner] ?? 0) + entry.seconds
        }
        return Object.entries(sums).sort((a, b) => b[1] - a[1]).map(([owner, seconds]) => ({
                    name: nameOf(owner),
                    color: colorOf(owner),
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
                    owner: "\nAway",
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
                    owner: "\nExcluded",
                    excluded: entry
                }))
    }

    function ownerOf(entry) {
        return byClient ? entry.client ?? "" : entry.category || "Other"
    }
    function nameOf(owner) {
        return byClient ? Session.label(owner) || "No client" : owner
    }
    function colorOf(owner) {
        return !byClient ? Theme.category(owner) : owner ? Session.clientColor(owner) : Theme.strongBorder
    }

    /** Only visits of one owner without a gap between them are one block. */
    function ownedBlocks() {
        const blocks = []
        let last = null
        for (const entry of log.filter(entry => !entry.point)) {
            if (entry.away || entry.excluded) {
                last = null
                continue
            }
            const owner = ownerOf(entry)
            if (last?.owner === owner && Date.parse(entry.from) - Date.parse(last.to) < longestSeam) {
                last.to = entry.to
                last.durationSeconds += entry.seconds
            } else
                blocks.push(last = {
                    owner: owner,
                    from: entry.from,
                    to: entry.to,
                    durationSeconds: entry.seconds
                })
        }
        return blocks.map(block => Object.assign({
                startTime: Format.timeOf(block.from),
                endTime: Format.timeOf(block.to),
                name: nameOf(block.owner),
                color: colorOf(block.owner)
            }, block))
    }
}
