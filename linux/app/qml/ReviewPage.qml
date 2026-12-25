import QtQuick
import QtQuick.Layouts

Page {
    id: root
    readonly property bool wide: width > 860
    maximumWidth: wide ? 1100 : Theme.narrowPage
    property var passed: []
    property var visited: []
    property string shown
    property bool hasStarted: false
    readonly property bool isConfirmed: day.confirmed
    isBlank: !day.ready
    readonly property string problem: day.error
    readonly property var queue: !day.ready ? [] : day.open.filter(entry => !passed.includes(day.keyOf(entry)))
    /** While its parts are open, the item stays in view until each of them has a client. */
    readonly property var entry: opened?.item ?? queue.find(entry => day.keyOf(entry) === shown) ?? (day.awaits(shown) ? lastEntry : undefined)
    property var lastEntry: null
    readonly property string entryKey: entry ? day.keyOf(entry) : ""
    readonly property bool isThrough: day.ready && queue.length === 0 && !entry
    /** The end is shown only when every change is saved and the server's answers hold it. */
    readonly property int shownNext: wide ? 10 : 5
    readonly property bool isDone: isThrough && day.isSettled
    readonly property bool isItem: !!entry && !entry.away && !entry.visits && !entry.point && !entry.untouched && !entry.pauses
    /** In a high window the log around the item is below it. */
    readonly property bool hasRoom: wide && height >= Theme.sized(800) && !opened && !!entry && !entry.visits && !entry.pauses
    readonly property bool hasParts: !!entry?.pauses || isItem && entry?.times?.length > 1
    /** The item with its parts from the moment they were opened. All that is given to them has one undo. */
    property var opened: null
    property int partIndex: 0
    readonly property var parts: opened?.item.pauses ? opened.parts.map(pause => Object.assign({}, pause, Given.answerTo("pause" + pause.id), {
            bundle: opened.bundle
        })) : [].concat(...(opened?.parts ?? []).map(part => day.log.filter(row => !row.away && Date.parse(row.from) <= Date.parse(part.from) && Date.parse(row.to) > Date.parse(part.from)).map(row => Object.assign({}, row, {
                from: part.from,
                to: part.to,
                seconds: part.seconds,
                bundle: opened.bundle
            }))))
    readonly property var part: parts[partIndex] ?? null
    readonly property int unsettled: day.open.length - queue.length
    readonly property var suggestions: queue.filter(entry => entry.times?.length && !entry.visits && Rules.offerOf(entry))
    readonly property alias bar: assignBar
    readonly property QtObject list: QtObject {
        readonly property var current: root.isItem ? root.part ?? root.entry : null
        readonly property string currentGroup: root.entry?.visits ? "visits" : !root.isDone || [days, untouchedDays].some(query => !query.ready && !query.error) ? "" : root.nextDay ? "next" : delivered.canWrite ? "delivered" : ""
        readonly property Item currentRow: root.part ? partRows.itemAt(root.partIndex) : heading
        function step(count) {
            if (root.opened)
                root.showPart(Math.max(0, Math.min(root.parts.length - 1, root.partIndex + count)))
            else if (count > 0 && root.isDone && delivered.canWrite)
                delivered.write(0)
            else if (count > 0)
                root.skip()
            else
                root.unskip()
        }
    }

    readonly property var nextDay: {
        const open = Session.openDays(days.data ?? [], untouchedDays.data ?? []).filter(day => day.date !== Session.date && !visited.includes(day.date))
        return open.find(day => day.date < Session.date) ?? open[0] ?? null
    }
    readonly property string nextText: {
        return nextDay ? "Next day to review: " + Session.nameOfDay(nextDay.date) + ", " + nextDay.text : ""
    }

    onQueueChanged: Qt.callLater(keepShown)
    onIsConfirmedChanged: Qt.callLater(keepShown)

    onEntryKeyChanged: {
        visitRows.visible = false
        lastEntry = entry
    }
    onPartsChanged: if (opened && !parts.some(isOpen))
        Qt.callLater(closeParts)

    /** The first item of the last known data is only a proposal, until the server answers or the owner acts. */
    function keepShown() {
        if (opened)
            return
        const isProposal = !hasStarted && passed.length === 0 && !assignBar.always
        hasStarted = hasStarted || isConfirmed
        if (isProposal || !day.awaits(shown) && !queue.some(entry => day.keyOf(entry) === shown)) {
            const measured = queue.find(entry => entry.times?.some(time => "point" + time.from === shown))
            shown = queue.length ? day.keyOf(measured ?? queue[0]) : ""
        }
    }

    onVisibleChanged: if (!visible)
        visited = []

    function back() {
        if (opened)
            closeParts()
        else
            Session.show("today")
    }

    /** The next item, or the next part without a client, is there for the next key. */
    function moveOn() {
        hasStarted = true
        const isNext = (part, at) => isOpen(part) && at !== partIndex
        const next = parts.findIndex((part, at) => isNext(part, at) && at > partIndex)
        if (opened)
            showPart(next >= 0 ? next : Math.max(0, parts.findIndex(isNext)))
        keepShown()
    }

    /** What is known about the item besides its time. */
    function noteOf(entry, part) {
        if (part?.pause)
            return Format.sentence(Entries.sidesOf(part, side => side.detail || side.app))
        if (entry?.pauses)
            return "Pauses of 3 to 10 minutes without a key or a mouse move"
        if (!entry || !isItem && !entry.point)
            return ""
        const days = entry.openDays ? "Unassigned on " + entry.openDays + " of the last 14 days" : ""
        return [days, Rules.evidence(entry)].filter(note => note).join(". ") || [Session.fullName(entry.client, entry.project), Rules.reasonText(entry.reason)].filter(note => note).join(", ")
    }

    function isOpen(part) {
        return !part.client && !part.isBreak
    }

    /** From Today. */
    function openPauses() {
        hasStarted = true
        opened = null
        shown = "pauses"
        if (entry?.pauses)
            toggleParts()
    }

    function toggleParts() {
        if (opened) {
            closeParts()
            return
        }
        hasStarted = true
        partIndex = 0
        opened = {
            item: entry,
            parts: entry.parts ?? day.openLog.filter(row => day.keyOf(row) === entryKey),
            bundle: {
                given: {},
                undo: null
            }
        }
    }

    function closeParts() {
        opened = null
        keepShown()
    }

    function showPart(at) {
        partIndex = at
        reveal(partRows.itemAt(at))
    }

    /** Another item first. The others keep their order. */
    function look(entry) {
        hasStarted = true
        opened = null
        shown = day.keyOf(entry)
    }

    function acceptAll() {
        if (suggestions.length < 2)
            return
        opened = null
        if (!shows(acceptButton))
            reveal(acceptButton)
        else
            Rules.takeAll(suggestions)
        moveOn()
    }

    function skip() {
        if (entry)
            passed = [...passed, entryKey]
        opened = null
        keepShown()
    }

    function unskip() {
        opened = null
        shown = passed[passed.length - 1] ?? shown
        passed = passed.slice(0, -1)
    }

    function openNext() {
        visited = [...visited, Session.date]
        Session.date = nextDay.date
    }

    function openGroup(group) {
        if (group === "visits")
            visitRows.visible = !visitRows.visible
        else if (group === "next")
            openNext()
        else
            delivered.write(0)
    }

    function step(direction) {
        Session.stepDate(direction, 1)
    }

    Connections {
        target: Session
        function onDateChanged() {
            root.passed = []
            root.opened = null
            root.shown = ""
            root.hasStarted = false
            Qt.callLater(root.keepShown)
        }
    }

    Connections {
        target: Given
        function onReturned(item) {
            const back = root.queue.find(entry => day.keyOf(entry) === Rules.itemKey(item))
            if (back)
                root.shown = day.keyOf(back)
        }
    }

    DayWork {
        id: day
    }
    Query {
        id: days
        live: false
        snapshot: false
        path: root.isDone ? Session.recentPath("/api/clients/days") : ""
    }
    Query {
        id: untouchedDays
        live: false
        snapshot: false
        path: root.isDone ? Session.recentPath("/api/clients/no-input") : ""
    }

    header: PageHeader {
        title: "Review"
        detail: Format.longDate(Session.date)
        shortDetail: Qt.formatDate(Format.parse(Session.date), "ddd, d MMM")
        isTimed: true
        isNow: Session.date === Session.today
        onStepped: direction => root.step(direction)
        origin: "Today"
        onReturned: root.back()
    }

    Card {
        visible: !root.isBlank && day.log.length > 0
        Layout.fillWidth: true
        DayTimeline {
            Layout.fillWidth: true
            byClient: true
            log: day.log
            isLanes: false
            marked: !root.entry ? [] : root.part ? [Object.assign({
                        away: !!root.part.pause
                    }, root.part)] : root.entry.away || root.entry.point || root.entry.untouched ? [root.entry] : root.entry.times
            onPicked: instant => Session.momentRequested(Session.date, instant)
            onOpened: (from, to) => Session.stretchRequested(Session.date, from, to)
        }
    }

    GridLayout {
        visible: !!root.entry
        Layout.fillWidth: true
        columns: root.wide ? 2 : 1
        columnSpacing: Theme.gap
        rowSpacing: Theme.gap

        Card {
            visible: !!root.entry
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            spacing: Theme.pad
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.gap
                Label {
                    Layout.fillWidth: true
                    text: root.queue.length + " to go" + (day.openSeconds ? "  ·  " + Format.duration(day.openSeconds) + " unassigned" : "")
                    color: Theme.muted
                }
                AppButton {
                    visible: root.hasParts
                    keys: "P"
                    text: "Parts"
                    hint: root.entry?.pauses ? "Give each pause to its own client" : "Give each part to its own client"
                    variant: "quiet"
                    compact: true
                    checked: !!root.opened
                    onClicked: root.toggleParts()
                }
                AppButton {
                    keys: "S"
                    text: "Skip"
                    hint: "It stays unassigned. K shows the last one again"
                    variant: "quiet"
                    compact: true
                    onClicked: root.skip()
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.snug
                Label {
                    id: heading
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    maximumLineCount: 3
                    font.pixelSize: Theme.title
                    font.weight: Theme.strong
                    text: root.entry ? day.nameOf(root.entry) : ""
                }
                Label {
                    Layout.fillWidth: true
                    readonly property int count: root.entry?.times?.length ?? 0
                    text: !root.entry ? "" : root.entry.point ? "Activity at " + Format.timeOf(root.entry.from) + ", time not measured  ·  " + Session.appName(root.entry) : Format.duration(root.entry.seconds) + (root.entry.visits ? " in total, each item under 2 minutes" : root.entry.away || root.entry.pauses ? ", not in your recorded time" : root.entry.untouched ? " without input  ·  " + Session.nameOf(root.entry) : (count > 1 ? " in " + count + " parts" : "") + "  ·  " + Session.appName(root.entry))
                    color: Theme.soft
                }
                Label {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: Entries.placeOf(root.entry, day.log)
                    color: Theme.muted
                }
                Label {
                    Layout.fillWidth: true
                    visible: text !== ""
                    wrapMode: Text.WordWrap
                    text: root.noteOf(root.entry, root.part)
                    color: Theme.muted
                }
            }
            AssignBar {
                id: assignBar
                isReview: true
                isPart: !!root.part
                entry: root.part ?? root.entry
                dayWork: day
                onGiven: root.moveOn()
                onOpened: root.openGroup("visits")
            }
            ColumnLayout {
                visible: !!root.opened
                Layout.fillWidth: true
                spacing: 0
                Repeater {
                    id: partRows
                    model: Rows {
                        keys: ["from"]
                        items: root.parts
                    }
                    RowButton {
                        id: partRow
                        required property var modelData
                        required property int index
                        checked: index === root.partIndex
                        Accessible.name: [partLine.name, partLine.detail, partLine.trailing].join(", ")
                        onClicked: root.partIndex = index
                        contentItem: DayLine {
                            id: partLine
                            readonly property string client: partRow.modelData.client ?? ""
                            name: Entries.timesOf(partRow.modelData)
                            detail: partRow.modelData.isBreak ? "Break" : client ? Session.fullName(client, partRow.modelData.project) : partRow.modelData.pause ? Entries.sidesOf(partRow.modelData, side => Session.label(side.client) || "Unassigned") : Format.sentence(Entries.nearTo(partRow.modelData, day.log))
                            seconds: partRow.modelData.seconds
                            swatch: client ? Session.clientColor(client) : Theme.strongBorder
                            isSplit: Session.sharesColor(client)
                        }
                    }
                }
            }
            ColumnLayout {
                id: visitRows
                visible: false
                Layout.fillWidth: true
                spacing: 0
                Repeater {
                    model: root.entry?.visits ? root.entry.rows : []
                    DayLine {
                        required property var modelData
                        name: day.nameOf(modelData)
                        detail: Session.appName(modelData)
                        seconds: modelData.seconds
                    }
                }
            }
        }

        Card {
            id: context
            visible: root.hasRoom && around.length > 1
            readonly property var around: root.hasRoom ? Entries.around(root.entry, day.log, 3) : []
            Layout.row: 1
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            title: "Before and after"
            spacing: 0
            Repeater {
                model: context.around
                DayLine {
                    required property var modelData
                    Layout.preferredHeight: Theme.smallHeight
                    name: modelData.point ? Format.timeOf(modelData.from) : Entries.timesOf(modelData)
                    detail: modelData.away ? "Away" : [Session.nameOf(modelData), Session.fullName(modelData.client, modelData.project) || "Unassigned"].join("  ·  ")
                    seconds: modelData.seconds
                    trailing: modelData.point ? "–" : Format.duration(seconds)
                    strong: !!modelData.isChosen
                }
            }
        }

        Card {
            visible: root.queue.length > 1
            Layout.row: root.wide ? 0 : 1
            Layout.column: root.wide ? 1 : 0
            Layout.rowSpan: root.wide ? 2 : 1
            Layout.fillWidth: !root.wide
            Layout.preferredWidth: root.wide ? 360 : -1
            Layout.alignment: Qt.AlignTop
            title: "Next"
            hint: root.queue.length > root.shownNext + 1 && !(root.wide && acceptButton.visible) ? Format.plural(root.queue.length - root.shownNext - 1, "more item", "more items") + " after these" : ""
            actions: AppButton {
                id: acceptButton
                visible: root.suggestions.length > 1
                compact: true
                keys: "Shift Enter"
                text: "Accept " + root.suggestions.length + " suggestions  ·  " + Format.duration(day.sum(root.suggestions))
                hint: [...root.suggestions.slice(0, 12).map(item => day.nameOf(item).slice(0, 60) + ": " + Rules.suggested(item)), ...(root.suggestions.length > 12 ? [root.suggestions.length - 12 + " more"] : [])].join("\n")
                onClicked: root.acceptAll()
            }
            spacing: 0
            Repeater {
                model: root.queue.filter(entry => day.keyOf(entry) !== root.entryKey).slice(0, root.shownNext)
                RowButton {
                    id: later
                    required property var modelData
                    Accessible.name: line.name
                    onClicked: root.look(modelData)
                    contentItem: DayLine {
                        id: line
                        name: day.nameOf(later.modelData)
                        detail: Rules.suggested(later.modelData) || Rules.conflictText(later.modelData)
                        trailing: later.modelData.point ? "–" : Format.duration(seconds)
                        seconds: later.modelData.seconds
                    }
                }
            }
        }
    }

    Card {
        visible: root.isThrough && !root.isDone
        Layout.fillWidth: true
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: Api.writes > 0 ? "Saving " + Format.plural(Api.writes, "change", "changes") + "…" : day.error ? "The end of the review needs an answer of the server. " + day.error : "Checking the day…"
            color: Theme.soft
        }
    }
    Card {
        visible: root.isDone && day.totalSeconds > 0
        Layout.fillWidth: true
        spacing: Theme.pad
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gap
            Icon {
                visible: root.unsettled === 0
                name: "circle-check"
                size: Theme.largeIcon
                color: Theme.success
            }
            Label {
                Layout.fillWidth: true
                text: root.unsettled === 0 ? "Finished" : day.openSeconds ? Format.duration(day.openSeconds) + " unassigned" : day.openText + " left"
                font.pixelSize: Theme.title
                font.weight: Theme.strong
            }
        }
        Flow {
            visible: root.nextText !== "" || root.unsettled > 0
            Layout.fillWidth: true
            spacing: Theme.snug
            AppButton {
                visible: root.nextText !== ""
                keys: "Enter"
                text: root.nextText
                variant: "primary"
                onClicked: root.openNext()
            }
            AppButton {
                visible: root.unsettled > 0
                text: "Show skipped again"
                variant: root.nextText === "" ? "primary" : ""
                onClicked: root.passed = []
            }
        }
        DaySums {
            dayWork: day
        }
    }
    DeliveredCard {
        id: delivered
        startKey: root.nextDay ? "↓" : "Enter"
        isShown: (root.isDone || isWriting) && day.clientSeconds > 0
        Layout.fillWidth: true
    }

    Card {
        visible: root.isDone && day.totalSeconds === 0
        Layout.fillWidth: true
        EmptyState {
            minimumHeight: 200
            glyph: "calendar"
            title: "Nothing recorded"
            action: root.nextText
            onTriggered: root.openNext()
        }
    }
}
