import QtQuick

/** The day from the log: a row for each client, then not client work, unassigned time, time away and excluded time. A narrow one is a strip. */
Timeline {
    id: root
    property bool byClient: Settings.byClient && !Session.hasNoRules
    property var log: []
    /** All clients have a row, also the smallest. */
    property bool isOpen: false
    onLanePicked: lane => {
        if (lane.isMore)
            isOpen = !isOpen
    }
    readonly property int mostClients: 5
    readonly property int longestSeam: 60000
    readonly property string awayKey: "\nAway"
    readonly property string excludedKey: "\nExcluded"
    readonly property var blocks: [...ownedBlocks(), ...otherBlocks(log.filter(entry => entry.away && entry.seconds >= Entries.shortestAway), awayKey, "Away"), ...otherBlocks(log.filter(entry => entry.excluded), excludedKey, "Excluded")].sort((a, b) => Date.parse(a.from) - Date.parse(b.from))
    owners: ownersOf(log)
    function ownersOf(log) {
        const sums = {}
        for (const entry of log.filter(entry => !entry.away && !entry.excluded))
            sums[ownerOf(entry)] = (sums[ownerOf(entry)] ?? 0) + (entry.point ? 0 : entry.seconds)
        const names = Object.keys(sums)
        return (byClient ? Session.inOrder(names) : names.sort((a, b) => sums[b] - sums[a])).map(owner => ({
                    owner: owner,
                    name: nameOf(owner),
                    color: colorOf(owner),
                    isSplit: isSplit(owner),
                    seconds: sums[owner]
                }))
    }
    isLanes: width > 560
    isToday: Session.date === Session.today
    points: log.filter(entry => entry.point)
    tintOf: item => colorOf(ownerOf(item))
    laneOf: item => isLanes && item.group ? -1 : lanes.findIndex(lane => lane.names.includes(keyOf(item)))
    lanes: {
        const names = owners.map(owner => owner.owner)
        if (!isLanes)
            return [laneFor([...names, awayKey, excludedKey], "", undefined)]
        const isFolded = byClient ? Session.isClient : () => true
        const many = names.filter(isFolded)
        const known = owners.map(owner => laneFor([owner.owner], owner.name, owner.color))
        const away = [[awayKey, "Away"], [excludedKey, "Excluded"]].map(([key, name]) => laneFor([key], name, undefined)).filter(lane => lane.blocks.length > 0)
        if (known.length + away.length === 0)
            return [laneFor([""], "Unassigned", Theme.strongBorder)]
        if (many.length <= mostClients)
            return [...known, ...away]
        const small = [...many].sort((a, b) => secondsOf([b]) - secondsOf([a])).slice(mostClients - 1)
        const rest = laneFor(isOpen ? [] : small, isOpen ? "Show less" : small.length + (byClient ? " more clients" : " more categories"), undefined)
        rest.isMore = true
        rest.hint = isOpen ? "" : "Click to show " + Format.list(small.map(nameOf))
        const last = known.filter(lane => !many.includes(lane.names[0]))
        return [...known.filter(lane => many.includes(lane.names[0]) && (isOpen || !small.includes(lane.names[0]))), rest, ...last, ...away]
    }

    function laneFor(names, name, color) {
        return {
            names: names,
            name: name,
            color: color,
            isSplit: names.length === 1 && isSplit(names[0]),
            seconds: secondsOf(names),
            blocks: blocks.filter(block => names.includes(block.owner))
        }
    }
    function secondsOf(names) {
        return owners.filter(owner => names.includes(owner.owner)).reduce((sum, owner) => sum + owner.seconds, 0) || blocks.filter(block => names.includes(block.owner)).reduce((sum, block) => sum + block.durationSeconds, 0)
    }

    function otherBlocks(entries, key, name) {
        return entries.map(entry => ({
                    startTime: Format.timeOf(entry.from),
                    endTime: Format.timeOf(entry.to),
                    from: entry.from,
                    to: entry.to,
                    durationSeconds: entry.seconds,
                    name: name,
                    owner: key,
                    [key === awayKey ? "away" : "excluded"]: entry
                }))
    }

    function keyOf(entry) {
        return entry.away ? awayKey : entry.excluded ? excludedKey : ownerOf(entry)
    }
    function ownerOf(entry) {
        return byClient ? entry.client ?? "" : entry.category || "Other"
    }
    function nameOf(owner) {
        return byClient ? Session.label(owner) || "Unassigned" : owner
    }
    function colorOf(owner) {
        return !byClient ? Theme.category(owner) : owner ? Session.clientColor(owner) : Theme.strongBorder
    }

    function isSplit(owner) {
        return byClient && Session.sharesColor(owner)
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
                last.noInput.push(...(entry.noInput ?? []))
            } else
                blocks.push(last = {
                    owner: owner,
                    from: entry.from,
                    to: entry.to,
                    durationSeconds: entry.seconds,
                    noInput: [...(entry.noInput ?? [])]
                })
        }
        return blocks.map(block => Object.assign({
                startTime: Format.timeOf(block.from),
                endTime: Format.timeOf(block.to),
                name: nameOf(block.owner),
                color: colorOf(block.owner),
                isSplit: isSplit(block.owner),
                untouched: Entries.untouchedIn(block)
            }, block))
    }
}
