import QtQuick
import QtQuick.Layouts

Page {
    id: root
    readonly property bool wide: width > 860
    readonly property bool isToday: Session.date === Session.today
    readonly property bool byClient: Settings.byClient && !Session.hasNoRules
    readonly property var report: day.report
    readonly property var apps: appsQuery.data ?? []
    readonly property real total: day.totalSeconds
    readonly property bool isEmpty: report !== undefined && total === 0
    readonly property alias list: work
    isBlank: !day.ready
    readonly property string problem: day.error || appsQuery.error

    function step(direction) {
        Session.stepDate(direction, 1)
    }
    function back() {
        work.client = ""
    }
    readonly property string target: {
        const missing = Settings.targetHours * 3600 - total
        return !Settings.targetHours ? "" : missing > 0 ? ", " + Format.duration(missing) + " left of " + Settings.targetHours + "h" : ", target reached"
    }

    component Figure: ColumnLayout {
        id: figure
        required property string name
        required property real seconds
        spacing: Theme.tight
        Label {
            text: day.ready ? Format.duration(figure.seconds) : "–"
            font.pixelSize: Theme.title
            font.weight: Theme.strong
            color: figure.seconds > 0 ? Theme.text : Theme.muted
        }
        Label {
            text: figure.name
            color: Theme.muted
        }
    }

    DayWork {
        id: day
    }
    Query {
        id: appsQuery
        live: root.isToday
        path: root.byClient ? "" : Session.range("/api/clients/apps", Session.date, Session.date)
    }

    header: PageHeader {
        readonly property int back: Math.round((Format.parse(Session.today) - Format.parse(Session.date)) / 86400000)
        title: back === 0 ? "Today" : back === 1 ? "Yesterday" : back < 7 ? Qt.formatDate(Format.parse(Session.date), "dddd") : Format.shortDate(Session.date)
        detail: Format.longDate(Session.date)
        shortDetail: Qt.formatDate(Format.parse(Session.date), "ddd, d MMM")
        isTimed: true
        isNow: root.isToday
        onStepped: direction => root.step(direction)
    }

    Card {
        visible: !root.isEmpty
        Layout.fillWidth: true
        spacing: Theme.pad
        GridLayout {
            Layout.fillWidth: true
            columns: root.width > 760 ? 3 : 1
            columnSpacing: Theme.wide
            rowSpacing: Theme.pad
            ColumnLayout {
                spacing: Theme.tight
                Label {
                    text: day.ready ? Format.duration(root.total) : "–"
                    font.pixelSize: Theme.display
                    font.weight: Theme.strong
                }
                Label {
                    text: (root.isToday ? "recorded so far" : "recorded") + root.target
                    color: Theme.muted
                }
            }
            RowLayout {
                visible: !Session.hasNoRules
                Layout.alignment: Qt.AlignBottom
                Layout.fillWidth: true
                spacing: root.width > 480 ? Theme.wide : Theme.loose
                Figure {
                    name: "Client time"
                    seconds: day.clientSeconds
                }
                Figure {
                    name: "No client"
                    seconds: day.openSeconds
                }
                Figure {
                    visible: day.internalSeconds > 0
                    name: "Not client work"
                    seconds: day.internalSeconds
                }
                Item {
                    Layout.fillWidth: true
                }
            }
            AppButton {
                readonly property bool isOpen: day.open.length > 0
                visible: !Session.hasNoRules
                enabled: isOpen || day.isSettled
                Layout.fillWidth: root.width <= 760
                Layout.alignment: Qt.AlignBottom
                keys: isOpen ? "R" : ""
                text: !isOpen ? (day.isSettled ? "Nothing to review" : Api.writes ? "Saving…" : "Checking…") : "Review " + (day.openSeconds ? Format.duration(day.openSeconds) + "  ·  " + Format.plural(day.open.length, "item", "items") : day.openText)
                glyph: isOpen || !day.isSettled ? "" : "circle-check"
                variant: isOpen ? "primary" : "quiet"
                hint: isOpen ? day.openText : "See the day and write what you delivered  R"
                onClicked: Session.show("review")
            }
        }
        DayTimeline {
            Layout.fillWidth: true
            log: day.log
            onPicked: time => Session.momentRequested(Session.date, time)
            onOpened: (from, to) => Session.stretchRequested(Session.date, from, to)
        }
        Label {
            visible: root.isToday && !!Work.running
            Layout.fillWidth: true
            Layout.topMargin: -Theme.tight
            wrapMode: Text.WordWrap
            text: Work.running ? "Working for " + Work.name + " since " + Format.timeOf(Work.running.startedAt) + ": time with no client goes to it when you stop" : ""
            color: Theme.muted
        }
    }

    Loader {
        active: Settings.billing && root.isToday
        visible: !!(item as OverdueLine)?.isLate
        sourceComponent: OverdueLine {}
    }

    SetupCard {
        visible: root.isToday && Session.clientsReady && !Settings.setupDone && !isDone
        Layout.fillWidth: true
        hasTime: root.total > 0 || Session.hasTime
        items: root.report?.unmatched ?? []
    }

    Card {
        visible: root.isEmpty && !(root.isToday && Session.hasNoRules)
        Layout.fillWidth: true
        EmptyState {
            minimumHeight: 240
            glyph: root.isToday ? "timer" : "calendar"
            title: root.isToday ? "No tracked time yet" : "Nothing recorded on " + Format.shortDate(Session.date)
            detail: root.isToday ? "Keep working. Your time appears here within a minute." : ""
            action: root.isToday ? "" : "Go to today"
            onTriggered: Session.date = Session.today
        }
    }

    GridLayout {
        id: area
        readonly property real space: Math.min(root.width - 2 * root.margin, root.maximumWidth)
        readonly property real side: root.wide ? Math.round((space - Theme.gap) * 0.46) : space
        visible: !root.isEmpty
        Layout.fillWidth: true
        columns: root.wide ? 2 : 1
        columnSpacing: Theme.gap
        rowSpacing: Theme.gap

        ColumnLayout {
            Layout.preferredWidth: area.side
            Layout.maximumWidth: area.side
            Layout.alignment: Qt.AlignTop
            spacing: Theme.gap
            ClientBars {
                visible: root.byClient
                Layout.fillWidth: true
                actions: ByClientSwitch {}
                report: root.report
                selected: work.client
                project: work.project
                onPicked: (client, project) => work.show(client, project)
            }
            AppList {
                visible: !root.byClient
                Layout.fillWidth: true
                actions: ByClientSwitch {
                    visible: !Session.hasNoRules
                }
                apps: root.apps
                query: appsQuery
                total: root.total
            }
            WeekCard {
                Layout.fillWidth: true
                isShown: !root.isBlank && root.wide && !Session.hasNoRules
            }
        }
        WorkList {
            id: work
            Layout.fillWidth: true
            Layout.preferredWidth: root.wide ? area.space - area.side - Theme.gap : area.space
            Layout.alignment: Qt.AlignTop
            report: root.report
            items: day.known
            shortest: day.shortestItem
            isSettled: day.isSettled
            limit: 8
            isOneDay: true
            page: root
            from: Session.date
            to: Session.date
        }
    }
}
