import QtQuick
import QtQuick.Layouts

Page {
    id: root
    readonly property bool wide: width > 860
    readonly property bool isToday: Session.date === Session.today
    readonly property var report: reportQuery.data
    readonly property var apps: appsQuery.data ?? []
    readonly property var sessions: sessionsQuery.data ?? []
    readonly property real total: report?.totalSeconds ?? 0
    readonly property bool isEmpty: report !== undefined && total === 0
    readonly property alias list: work
    readonly property bool isBlank: !reportQuery.ready
    readonly property string problem: reportQuery.error || appsQuery.error || sessionsQuery.error || reviewsQuery.error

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
                    seconds
                })).sort((a, b) => b.seconds - a.seconds)
    }

    Query {
        id: reportQuery
        live: root.isToday
        path: Session.range("/api/clients/report", Session.date, Session.date, {
            unmatchedLimit: 100
        })
    }
    Query {
        id: appsQuery
        live: root.isToday
        path: Session.range("/api/clients/apps", Session.date, Session.date)
    }
    Query {
        id: sessionsQuery
        live: root.isToday
        path: Session.day("/api/stats/sessions")
    }

    Query {
        id: reviewsQuery
        live: root.isToday
        path: Session.day("/api/reviews")
    }

    PageHeader {
        title: root.isToday ? "Today" : Session.date === Format.addDays(Session.today, -1) ? "Yesterday" : Format.longDate(Session.date)
        detail: root.isToday || title === "Yesterday" ? Format.longDate(Session.date) : ""
        DateNavigator {
            isNow: root.isToday
            onStepped: direction => root.step(direction)
        }
    }

    Card {
        Layout.fillWidth: true
        spacing: 16
        RowLayout {
            Layout.fillWidth: true
            spacing: 24
            ColumnLayout {
                spacing: 2
                Label {
                    text: root.report ? Format.duration(root.total) : " "
                    font.pixelSize: Theme.display
                    font.weight: Font.DemiBold
                    font.letterSpacing: -0.6
                }
                Label {
                    text: root.isToday ? "tracked so far" : "tracked"
                    color: Theme.muted
                }
            }
            Item {
                Layout.fillWidth: true
            }
            ColumnLayout {
                visible: Settings.targetHours > 0
                Layout.preferredWidth: 220
                Layout.maximumWidth: 220
                spacing: 8
                RowLayout {
                    readonly property real missing: Settings.targetHours * 3600 - root.total
                    Label {
                        Layout.fillWidth: true
                        text: parent.missing > 0 ? Format.duration(parent.missing) + " left" : "Target reached"
                        color: parent.missing > 0 ? Theme.soft : Theme.success
                    }
                    Label {
                        text: "of " + Settings.targetHours + "h"
                        color: Theme.muted
                    }
                }
                Bar {
                    Layout.fillWidth: true
                    value: root.total / (Settings.targetHours * 3600)
                    fill: value >= 1 ? Theme.success : Theme.primary
                }
            }
        }
        Timeline {
            Layout.fillWidth: true
            Layout.topMargin: 4
            blocks: root.sessions
            isToday: root.isToday
            onPicked: block => Session.activityRequested(block.startTime)
        }
        Flow {
            visible: root.categories.length > 0
            Layout.fillWidth: true
            spacing: 18
            Repeater {
                model: root.categories
                Row {
                    id: legend
                    required property var modelData
                    spacing: 7
                    Rectangle {
                        width: 8
                        height: 8
                        radius: 4
                        color: Theme.category(legend.modelData.name)
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Label {
                        text: legend.modelData.name
                        color: Theme.soft
                    }
                    Label {
                        text: Format.duration(legend.modelData.seconds)
                        color: Theme.muted
                    }
                }
            }
        }
    }

    Card {
        visible: root.isEmpty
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
        visible: !root.isEmpty
        Layout.fillWidth: true
        columns: root.wide ? 2 : 1
        columnSpacing: Theme.gap
        rowSpacing: Theme.gap
        uniformCellWidths: true

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            spacing: Theme.gap
            ClientBars {
                visible: !Session.hasNoRules
                Layout.fillWidth: true
                report: root.report
                selected: work.client
                project: work.project
                onPicked: (client, project) => work.show(client, project)
            }
            Card {
                visible: Session.hasNoRules
                Layout.fillWidth: true
                title: "Clients"
                EmptyState {
                    title: "No clients yet"
                    detail: "Assign one item from the list to a client. Matching time, past and future, follows."
                }
            }
            AppList {
                Layout.fillWidth: true
                apps: root.apps
                total: root.total
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            spacing: Theme.gap
            WorkList {
                id: work
                Layout.fillWidth: true
                report: root.report
                page: root
                from: Session.date
                to: Session.date
            }
            Card {
                Layout.fillWidth: true
                title: "Sessions"
                hint: root.sessions.length || ""
                spacing: 2
                Repeater {
                    model: Rows {
                        keys: ["startTime"]
                        items: [...root.sessions].reverse().slice(0, 8)
                    }
                    SessionRow {
                        required property var modelData
                        session: modelData
                        heading: Session.headingOf(modelData, reviewsQuery.data)
                        onActivated: Session.activityRequested(modelData.startTime)
                    }
                }
                EmptyState {
                    visible: sessionsQuery.ready && root.sessions.length === 0
                    title: "No sessions yet"
                    detail: "A session starts when you stay in one kind of work for a few minutes."
                }
            }
        }
    }
}
