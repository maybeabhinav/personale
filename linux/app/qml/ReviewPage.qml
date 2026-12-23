import QtQuick
import QtQuick.Layouts

Page {
    id: root
    maximumWidth: 720
    readonly property var skipped: Settings.answered[Session.date] ?? []
    property var passed: []
    readonly property int shortestBreak: 600
    readonly property int shortestItem: 120
    readonly property bool isBlank: !reportQuery.ready || !logQuery.ready
    readonly property string problem: reportQuery.error || logQuery.error
    readonly property var open: [...(reportQuery.data?.unmatched ?? []).filter(item => item.seconds >= shortestItem), ...(logQuery.data ?? []).filter(entry => entry.away && entry.seconds >= shortestBreak)]
    readonly property var queue: open.filter(entry => !skipped.includes(keyOf(entry)) && !passed.includes(keyOf(entry)))
    readonly property var entry: queue[0]
    readonly property real unassigned: open.filter(entry => !entry.away).reduce((sum, entry) => sum + entry.seconds, 0)
    property bool onlyToday: false
    readonly property QtObject marks: QtObject {
        readonly property var items: !root.onlyToday || !root.entry || root.entry.away ? [] : (logQuery.data ?? []).filter(other => !other.away && root.keyOf(other) === root.keyOf(root.entry))
        function clear() {
        }
    }
    readonly property QtObject list: QtObject {
        readonly property var marks: root.marks
        readonly property var current: root.entry && !root.entry.away ? root.entry : null
        readonly property var currentBreak: root.entry?.away ? root.entry : null
        readonly property Item currentRow: card
        function step(count) {
            if (count > 0)
                root.skip()
            else
                root.passed = root.passed.slice(0, -1)
        }
    }

    function keyOf(entry) {
        return entry.away ? "away" + entry.from : [entry.app, entry.domain, entry.detail].join("\n")
    }

    function back() {
        Session.show("today")
    }

    function pick(client) {
        if (onlyToday)
            Session.assignMany(marks, client)
        else
            Session.assignClient(entry, client)
    }

    function skip() {
        if (entry)
            passed = [...passed, keyOf(entry)]
    }

    function finish() {
        if (!entry?.away)
            return
        const key = keyOf(entry)
        Session.answer(key)
        Session.toast("It was a break", done => {
            Session.takeBack(key)
            done(true)
        })
    }

    function neighbours(entry) {
        const log = (logQuery.data ?? []).filter(other => !other.away)
        const same = log.filter(other => entry.away ? false : keyOf(other) === keyOf(entry))
        const from = entry.away ? entry : [...same].sort((a, b) => b.seconds - a.seconds)[0]
        if (!from)
            return ""
        const before = [...log].reverse().find(other => other.client && Date.parse(other.to) <= Date.parse(from.from))
        const after = log.find(other => other.client && Date.parse(other.from) >= Date.parse(from.to))
        const sides = [...new Set([before, after].filter(other => other).map(other => Session.label(other.client)))]
        const time = Format.timeOf(from.from) + " – " + Format.timeOf(from.to)
        return (same.length > 1 ? same.length + " times, longest " + time : time) + (sides.length === 2 ? ", between " + sides.join(" and ") : sides.length ? ", next to " + sides[0] : "")
    }

    function step(direction) {
        passed = []
        Session.stepDate(direction, 1)
    }

    Query {
        id: reportQuery
        path: Session.range("/api/clients/report", Session.date, Session.date, {
            unmatchedLimit: 100
        })
    }
    Query {
        id: logQuery
        path: Session.day("/api/clients/log")
    }

    PageHeader {
        title: "Review day"
        detail: Format.longDate(Session.date)
        AppButton {
            text: "Today"
            glyph: "chevron-left"
            quiet: true
            hint: "Esc"
            onClicked: root.back()
        }
        DateNavigator {
            isNow: Session.date === Session.today
            onStepped: direction => root.step(direction)
        }
    }

    Card {
        visible: !root.isBlank
        Layout.fillWidth: true
        DayTimeline {
            Layout.fillWidth: true
            byClient: true
            log: logQuery.data ?? []
            onPicked: block => Session.momentRequested(Session.date, block.endTime)
        }
    }

    Card {
        id: card
        visible: !!root.entry
        Layout.fillWidth: true
        spacing: 16
        Label {
            text: (root.queue.length === 1 ? "Last one" : root.queue.length + " to go") + (root.unassigned ? "  ·  " + Format.duration(root.unassigned) + " without a client" : "")
            color: Theme.muted
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            maximumLineCount: 3
            font.pixelSize: Theme.title
            font.weight: Font.DemiBold
            text: !root.entry ? "" : root.entry.away ? "Away from " + root.entry.time.slice(0, 5) : Session.title(root.entry) || Session.appName(root.entry)
        }
        Label {
            text: !root.entry ? "" : (root.entry.away ? "" : Session.appName(root.entry) + "  ·  ") + Format.duration(root.entry.seconds)
            color: Theme.soft
        }
        Label {
            Layout.fillWidth: true
            visible: text !== ""
            text: root.entry ? root.neighbours(root.entry) : ""
            color: Theme.muted
        }
        Flow {
            visible: !!root.entry && !root.entry.away
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: Session.quickClients
                AppButton {
                    required property string modelData
                    required property int index
                    text: (index + 1) + "  " + modelData
                    onClicked: root.pick(modelData)
                }
            }
            AppButton {
                text: "0  " + Session.label(Session.internalClient)
                onClicked: root.pick(Session.internalClient)
            }
            AppButton {
                text: "C  Other…"
                onClicked: Session.clientRequested(root.entry)
            }
        }
        RowLayout {
            visible: !!root.entry && !root.entry.away
            Layout.fillWidth: true
            spacing: 12
            Segmented {
                implicitHeight: 28
                options: [
                    {
                        label: "Always",
                        value: "always"
                    },
                    {
                        label: "Only this day",
                        value: "day"
                    }
                ]
                value: root.onlyToday ? "day" : "always"
                onPicked: value => root.onlyToday = value === "day"
            }
            Label {
                Layout.fillWidth: true
                text: root.onlyToday ? "Gives exact time and makes no rule." : "Makes a rule for past and future time. Ctrl+Z takes it back."
                color: Theme.muted
                font.pixelSize: Theme.small
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            AppButton {
                visible: !!root.entry?.away
                text: "Say what you did"
                hint: "Enter"
                primary: true
                onClicked: Session.breakRequested(root.entry)
            }
            AppButton {
                visible: !!root.entry?.away
                text: "0  It was a break"
                onClicked: root.finish()
            }
            Item {
                Layout.fillWidth: true
            }
            AppButton {
                text: "S  Skip"
                quiet: true
                onClicked: root.skip()
            }
        }
    }

    Card {
        visible: !root.entry && !root.isBlank
        Layout.fillWidth: true
        EmptyState {
            minimumHeight: 240
            title: root.passed.length === 0 ? "Every hour has a place" : "Skipped " + Format.plural(root.passed.length, "item", "items")
            detail: root.passed.length === 0 ? "Items under 2 minutes and breaks under 10 minutes are not asked." : ""
            action: root.passed.length === 0 ? "Back to the day" : "Show them again"
            onTriggered: root.passed.length === 0 ? Session.show("today") : root.passed = []
        }
    }
}
