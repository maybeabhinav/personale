import QtQuick
import QtQuick.Layouts

Page {
    id: root
    maximumWidth: 1280
    readonly property bool wide: width > 860
    readonly property bool isToday: Session.date === Session.today
    readonly property bool byClient: Settings.byClient && !Session.hasNoRules
    readonly property var report: day.report
    readonly property var apps: appsQuery.data ?? []
    readonly property real total: day.totalSeconds
    readonly property bool isEmpty: report !== undefined && total === 0
    readonly property alias list: work
    readonly property var late: (invoicesQuery.data ?? []).filter(sum => sum.overdueCount > 0)
    readonly property bool isBlank: !report
    readonly property string problem: day.error || appsQuery.error || sessionsQuery.error

    function step(direction) {
        Session.stepDate(direction, 1)
    }
    function back() {
        work.client = ""
    }
    readonly property var categories: {
        const sums = {}
        for (const app of apps)
            sums[app.category] = (sums[app.category] ?? 0) + app.seconds
        return Object.entries(sums).map(([name, seconds]) => ({
                    name,
                    color: Theme.category(name),
                    seconds
                })).sort((a, b) => b.seconds - a.seconds)
    }
    readonly property string target: {
        const missing = Settings.targetHours * 3600 - total
        return !Settings.targetHours ? "" : missing > 0 ? ", " + Format.duration(missing) + " left of " + Settings.targetHours + "h" : ", target reached"
    }

    component Figure: ColumnLayout {
        id: figure
        required property string name
        required property real seconds
        spacing: 2
        Label {
            text: Format.duration(figure.seconds)
            font.pixelSize: 17
            font.weight: Font.DemiBold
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
    Query {
        id: sessionsQuery
        live: root.isToday
        path: root.byClient ? "" : Session.day("/api/stats/sessions")
    }

    Query {
        id: invoicesQuery
        live: false
        path: root.isToday ? Billing.summaryPath() : ""
    }

    PageHeader {
        title: root.isToday ? "Today" : Session.date === Format.addDays(Session.today, -1) ? "Yesterday" : Format.longDate(Session.date)
        detail: root.isToday || title === "Yesterday" ? Format.longDate(Session.date) : ""
        ByClientSwitch {
            visible: !Session.hasNoRules && !root.isEmpty
            implicitHeight: Theme.controlHeight
        }
        AppButton {
            glyph: "plus"
            quiet: true
            hint: "Add time  N"
            enabled: Api.online
            onClicked: Session.timeRequested()
        }
        DateNavigator {
            isNow: root.isToday
            onStepped: direction => root.step(direction)
        }
    }

    Card {
        visible: !root.isEmpty || root.isToday
        Layout.fillWidth: true
        spacing: 20
        GridLayout {
            Layout.fillWidth: true
            columns: root.width > 760 ? 3 : 1
            columnSpacing: 40
            rowSpacing: 16
            ColumnLayout {
                spacing: 2
                Label {
                    text: root.report ? Format.duration(root.total) : " "
                    font.pixelSize: Theme.display
                    font.weight: Font.DemiBold
                    font.letterSpacing: -0.6
                }
                Label {
                    text: (root.isToday ? "recorded so far" : "recorded") + root.target
                    color: Theme.muted
                }
            }
            RowLayout {
                visible: !Session.hasNoRules && !root.isEmpty
                Layout.alignment: Qt.AlignBottom
                Layout.fillWidth: true
                spacing: root.width > 480 ? 36 : 22
                Figure {
                    name: "Client time"
                    seconds: day.clientSeconds
                }
                Figure {
                    name: "Not client work"
                    seconds: day.internalSeconds
                }
                Figure {
                    name: "Open"
                    seconds: day.openSeconds
                }
                Item {
                    Layout.fillWidth: true
                }
            }
            AppButton {
                readonly property bool isOpen: day.open.length > 0
                visible: day.ready && !Session.hasNoRules && !root.isEmpty
                Layout.fillWidth: root.width <= 760
                Layout.alignment: Qt.AlignBottom
                text: !isOpen ? "Nothing is open" : "R  Review " + (day.openSeconds ? Format.duration(day.openSeconds) + "  ·  " + Format.plural(day.open.length, "item", "items") : day.openText)
                glyph: isOpen ? "" : "circle-check"
                primary: isOpen
                quiet: !isOpen
                hint: isOpen ? day.openText : "See the day and write what you delivered  R"
                onClicked: Session.show("review")
            }
        }
        Label {
            visible: root.isToday && !!Work.running
            Layout.fillWidth: true
            Layout.topMargin: -4
            wrapMode: Text.WordWrap
            text: Work.running ? "Working for " + Work.name + " since " + Format.timeOf(Work.running.startedAt) + ": open time goes to it when you stop" : ""
            color: Theme.muted
        }
        DayTimeline {
            Layout.fillWidth: true
            sessions: sessionsQuery.data ?? []
            log: day.log
            onPicked: block => block.color ? Session.momentRequested(Session.date, block.lastTime) : Session.activityRequested(block.startTime)
        }
        Legend {
            entries: root.byClient ? [] : root.categories
        }
    }

    AppButton {
        visible: root.isToday && root.late.length > 0
        Layout.topMargin: -4
        Layout.bottomMargin: -4
        text: Format.plural(root.late.reduce((sum, late) => sum + late.overdueCount, 0), "invoice", "invoices") + " overdue  ·  " + root.late.map(late => Format.money(late.overdue, late.currency)).join(", ")
        glyph: "briefcase"
        hint: "Opens Billing"
        quiet: true
        onClicked: Session.show("billing")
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
            minimumHeight: 200
            title: root.isToday ? "No tracked time yet" : "Nothing recorded on " + Format.shortDate(Session.date)
            detail: root.isToday ? "Keep working. Your time appears here within a minute." : ""
            action: root.isToday ? "" : "Go to today"
            onTriggered: Session.date = Session.today
        }
    }

    GridLayout {
        id: area
        readonly property real space: Math.min(root.width - 40, root.maximumWidth)
        readonly property real side: root.wide ? Math.round((space - Theme.gap) / 2) : space
        visible: !root.isEmpty
        Layout.fillWidth: true
        columns: root.wide ? 2 : 1
        columnSpacing: Theme.gap
        rowSpacing: Theme.gap

        ClientBars {
            visible: root.byClient
            Layout.preferredWidth: area.side
            Layout.maximumWidth: area.side
            Layout.fillHeight: true
            report: root.report
            selected: work.client
            project: work.project
            onPicked: (client, project) => work.show(client, project)
        }
        AppList {
            visible: !root.byClient
            Layout.preferredWidth: area.side
            Layout.maximumWidth: area.side
            Layout.fillHeight: true
            apps: root.apps
            total: root.total
        }
        WorkList {
            id: work
            Layout.fillWidth: true
            Layout.preferredWidth: root.wide ? area.space - area.side - Theme.gap : area.space
            Layout.fillHeight: true
            report: root.report
            items: day.known
            shortest: day.shortestItem
            limit: 8
            page: root
            from: Session.date
            to: Session.date
        }
    }

    Item {
        id: end
        Layout.fillWidth: true
        implicitHeight: week.visible ? week.implicitHeight : 0
        WeekStrip {
            id: week
            width: parent.width
            isShown: !root.isBlank && root.wide && root.height >= end.y + implicitHeight + 40
        }
    }
}
