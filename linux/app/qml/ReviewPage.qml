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
    readonly property var entry: queue.find(entry => day.keyOf(entry) === shown)
    readonly property string entryKey: entry ? day.keyOf(entry) : ""
    readonly property bool isThrough: day.ready && queue.length === 0
    /** The end is shown only when every change is saved and the server's answers hold it. */
    readonly property int shownNext: wide ? 10 : 5
    readonly property bool isDone: isThrough && day.isSettled
    readonly property bool isItem: !!entry && !entry.away && !entry.visits && !entry.point && !entry.untouched
    readonly property int unsettled: day.open.length - queue.length
    readonly property var suggestions: queue.filter(entry => entry.times?.length && !entry.visits && Rules.offerOf(entry))
    readonly property alias bar: assignBar
    readonly property QtObject list: QtObject {
        readonly property var current: root.isItem ? root.entry : null
        readonly property string currentGroup: root.entry?.visits ? "visits" : !root.isDone || !days.ready && !days.error ? "" : root.nextDay ? "next" : delivered.canWrite ? "delivered" : ""
        readonly property Item currentRow: heading
        function step(count) {
            if (count > 0 && root.isDone && delivered.canWrite)
                delivered.write(0)
            else if (count > 0)
                root.skip()
            else
                root.unskip()
        }
    }

    readonly property var nextDay: {
        const open = Session.openDays(days.data ?? []).filter(day => day.date !== Session.date && !visited.includes(day.date))
        return open.find(day => day.date < Session.date) ?? open[0] ?? null
    }
    readonly property string nextText: {
        if (!nextDay)
            return ""
        const isNear = nextDay.date > Format.addDays(Session.today, -7)
        const name = nextDay.date === Session.today ? "today" : Qt.formatDate(Format.parse(nextDay.date), isNear ? "dddd" : "ddd d MMM")
        return "Next day to review: " + name + ", " + Format.duration(nextDay.seconds)
    }

    onQueueChanged: Qt.callLater(keepShown)
    onIsConfirmedChanged: Qt.callLater(keepShown)

    onEntryKeyChanged: visitRows.visible = false

    /** The first item of the last known data is only a proposal, until the server answers or the owner acts. */
    function keepShown() {
        const isProposal = !hasStarted && passed.length === 0 && !assignBar.always
        hasStarted = hasStarted || isConfirmed
        if (isProposal || !queue.some(entry => day.keyOf(entry) === shown)) {
            const measured = queue.find(entry => entry.times?.some(time => "point" + time.from === shown))
            shown = queue.length ? day.keyOf(measured ?? queue[0]) : ""
        }
    }

    onVisibleChanged: if (!visible)
        visited = []

    function back() {
        Session.show("today")
    }

    /** The next item is there for the next key. */
    function moveOn() {
        hasStarted = true
        keepShown()
    }

    /** Another item first. The others keep their order. */
    function look(entry) {
        hasStarted = true
        shown = day.keyOf(entry)
    }

    function acceptAll() {
        if (suggestions.length < 2)
            return
        if (!shows(acceptButton))
            reveal(acceptButton)
        else
            Rules.takeAll(suggestions)
        moveOn()
    }

    function skip() {
        if (entry)
            passed = [...passed, entryKey]
        keepShown()
    }

    function unskip() {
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
        path: root.isDone ? Session.recentDaysPath() : ""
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
            marked: !root.entry ? [] : root.entry.away || root.entry.point || root.entry.untouched ? [root.entry] : root.entry.times
            onPicked: time => Session.momentRequested(Session.date, time)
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
                    text: !root.entry ? "" : root.entry.point ? "Activity at " + Format.timeOf(root.entry.from) + ", time not measured  ·  " + Session.appName(root.entry) : Format.duration(root.entry.seconds) + (root.entry.visits ? " in total, each item under 2 minutes" : root.entry.away ? ", not in your recorded time" : root.entry.untouched ? " without input  ·  " + Session.nameOf(root.entry) : (count > 1 ? " in " + count + " parts" : "") + "  ·  " + Session.appName(root.entry))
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
                    text: root.isItem || root.entry?.point ? Rules.evidence(root.entry) || [Session.fullName(root.entry.client, root.entry.project), Rules.reasonText(root.entry.reason)].filter(part => part).join(", ") : ""
                    color: Theme.muted
                }
            }
            AssignBar {
                id: assignBar
                isReview: true
                entry: root.entry
                dayWork: day
                onGiven: root.moveOn()
                onOpened: root.openGroup("visits")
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
            visible: root.queue.length > 1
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
