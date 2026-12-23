import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Card {
    id: root
    property bool shown: true
    readonly property bool ready: query.ready
    readonly property string error: query.error
    signal picked(string date)
    readonly property var days: query.data?.days ?? []
    readonly property var order: {
        const sums = {}
        for (const day of days)
            for (const entry of day.categories)
                sums[entry.category] = (sums[entry.category] ?? 0) + entry.seconds
        return Object.keys(sums).sort((a, b) => sums[b] - sums[a])
    }
    readonly property real longest: Math.max(3600, ...days.map(day => day.totalTrackedSeconds))
    readonly property real total: days.reduce((sum, day) => sum + day.totalTrackedSeconds, 0)

    Query {
        id: query
        live: root.shown && Session.date === Session.today
        path: !root.shown ? "" : Session.range("/api/stats/range", Format.addDays(Session.date, -6), Session.date)
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        Label {
            text: Format.duration(root.total)
            font.pixelSize: Theme.display
            font.weight: Font.DemiBold
            font.letterSpacing: -0.6
        }
        Label {
            Layout.topMargin: 14
            text: "in 7 days"
            color: Theme.muted
        }
    }
    Row {
        id: chart
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 240
        Repeater {
            model: root.days
            T.AbstractButton {
                id: day
                required property var modelData
                width: chart.width / 7
                height: chart.height
                focusPolicy: Qt.TabFocus
                Accessible.name: Format.longDate(modelData.date) + ", " + Format.duration(modelData.totalTrackedSeconds)
                onClicked: root.picked(modelData.date)
                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                }
                background: Rectangle {
                    radius: Theme.radius
                    color: day.hovered ? Theme.raised : "transparent"
                    FocusRing {
                        control: day
                        anchors.margins: 0
                    }
                }
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: labels.top
                    anchors.bottomMargin: 10
                    spacing: 2
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        bottomPadding: 4
                        visible: day.modelData.totalTrackedSeconds > 0
                        text: day.width < 58 ? Math.round(day.modelData.totalTrackedSeconds / 3600) + "h" : Format.duration(day.modelData.totalTrackedSeconds)
                        color: Theme.soft
                    }
                    Repeater {
                        model: [...root.order].reverse().map(name => day.modelData.categories.find(entry => entry.category === name)).filter(entry => entry)
                        Rectangle {
                            required property var modelData
                            width: Math.min(56, day.width * 0.5)
                            height: Math.max(2, modelData.seconds / root.longest * (chart.height - 90))
                            radius: 2
                            color: Theme.category(modelData.category)
                        }
                    }
                }
                Column {
                    id: labels
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 8
                    anchors.horizontalCenter: parent.horizontalCenter
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Qt.formatDate(Format.parse(day.modelData.date), "ddd")
                        color: day.modelData.date === Session.today ? Theme.accent : Theme.text
                        font.weight: Font.Medium
                    }
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Format.shortDate(day.modelData.date)
                        color: Theme.muted
                        font.pixelSize: Theme.small
                    }
                }
            }
        }
    }
    Flow {
        Layout.fillWidth: true
        spacing: 18
        Repeater {
            model: root.order
            Row {
                id: legend
                required property string modelData
                spacing: 7
                Rectangle {
                    width: 8
                    height: 8
                    radius: 4
                    color: Theme.category(legend.modelData)
                    anchors.verticalCenter: parent.verticalCenter
                }
                Label {
                    text: legend.modelData
                    color: Theme.muted
                }
            }
        }
    }
}
