import QtQuick
import QtQuick.Layouts

Card {
    id: root
    signal picked(string date)
    readonly property var days: query.data?.days ?? []
    readonly property real longest: Math.max(3600, ...days.map(day => day.totalTrackedSeconds))
    readonly property real total: days.reduce((sum, day) => sum + day.totalTrackedSeconds, 0)

    Query { id: query; path: Session.range("/api/stats/range", Format.addDays(Session.date, -6), Session.date) }

    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        Label { text: Format.duration(root.total); font.pixelSize: Theme.display; font.weight: Font.DemiBold; font.letterSpacing: -0.6 }
        Label { Layout.topMargin: 14; text: "in 7 days"; color: Theme.muted }
    }
    Row {
        id: chart
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 240
        Repeater {
            model: root.days
            Item {
                id: day
                required property var modelData
                width: chart.width / 7
                height: chart.height
                Rectangle { anchors.fill: parent; anchors.margins: 2; radius: Theme.radius; color: hover.hovered ? Theme.raised : "transparent" }
                HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: root.picked(day.modelData.date) }
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: labels.top
                    anchors.bottomMargin: 10
                    spacing: 2
                    Label { anchors.horizontalCenter: parent.horizontalCenter; bottomPadding: 4; visible: day.modelData.totalTrackedSeconds > 0; text: Format.duration(day.modelData.totalTrackedSeconds); color: Theme.soft }
                    Repeater {
                        model: [...day.modelData.categories].reverse()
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
                    Label { anchors.horizontalCenter: parent.horizontalCenter; text: Qt.formatDate(Format.parse(day.modelData.date), "ddd"); color: day.modelData.date === Session.today ? Theme.accent : Theme.text; font.weight: Font.Medium }
                    Label { anchors.horizontalCenter: parent.horizontalCenter; text: Format.shortDate(day.modelData.date); color: Theme.muted; font.pixelSize: Theme.small }
                }
            }
        }
    }
    Flow {
        Layout.fillWidth: true
        spacing: 18
        Repeater {
            model: [...new Set([].concat(...root.days.map(day => day.categories.map(category => category.category))))]
            Row {
                id: legend
                required property string modelData
                spacing: 7
                Rectangle { width: 8; height: 8; radius: 4; color: Theme.category(legend.modelData); anchors.verticalCenter: parent.verticalCenter }
                Label { text: legend.modelData; color: Theme.muted }
            }
        }
    }
}
