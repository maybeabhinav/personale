import QtQuick
import QtQuick.Layouts

Page {
    id: root
    maximumWidth: 720
    property var skipped: ({})
    readonly property int shortestBreak: 600
    readonly property int shortestItem: 120
    readonly property bool isBlank: !reportQuery.ready || !logQuery.ready
    readonly property string problem: reportQuery.error || logQuery.error
    readonly property var open: [...(reportQuery.data?.unmatched ?? []).filter(item => item.seconds >= shortestItem), ...(logQuery.data ?? []).filter(entry => entry.away && entry.seconds >= shortestBreak)]
    readonly property var queue: open.filter(entry => !skipped[keyOf(entry)])
    readonly property var entry: queue[0]
    readonly property real unassigned: open.filter(entry => !entry.away).reduce((sum, entry) => sum + entry.seconds, 0)
    readonly property QtObject list: QtObject {
        readonly property var current: root.entry && !root.entry.away ? root.entry : null
        readonly property var currentBreak: root.entry?.away ? root.entry : null
        readonly property Item currentRow: card
        function step(count) {
            root.skip()
        }
    }

    function keyOf(entry) {
        return entry.away ? "away" + entry.from : [entry.app, entry.domain, entry.detail].join("\n")
    }

    function skip() {
        if (entry)
            skipped = Object.assign({}, skipped, {
                [keyOf(entry)]: true
            })
    }

    function step(direction) {
        skipped = {}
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
        DateNavigator {
            isNow: Session.date === Session.today
            onStepped: direction => root.step(direction)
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
                    onClicked: Session.assignClient(root.entry, modelData)
                }
            }
            AppButton {
                text: "0  " + Session.label(Session.internalClient)
                onClicked: Session.assignClient(root.entry, Session.internalClient)
            }
            AppButton {
                text: "C  Other…"
                onClicked: Session.clientRequested(root.entry)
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
            title: root.open.length === 0 ? "Every hour has a place" : "Skipped " + Format.plural(root.open.length, "item", "items")
            detail: root.open.length === 0 ? "Items under 2 minutes and breaks under 10 minutes are not asked." : ""
            action: root.open.length === 0 ? "Back to the day" : "Show them again"
            onTriggered: root.open.length === 0 ? Session.show("today") : root.skipped = {}
        }
    }
}
