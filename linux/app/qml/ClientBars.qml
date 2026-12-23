import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Card {
    id: root
    required property var report
    property string selected
    signal picked(string client)
    readonly property var rows: {
        const list = (report?.clients ?? []).map(entry => ({
            client: entry.client, name: entry.project ? entry.client + " · " + entry.project : entry.client,
            seconds: entry.seconds, color: Session.clientColor(entry.client) }))
        if (report?.unmatchedSeconds > 0) list.push({ client: "", name: "No client", seconds: report.unmatchedSeconds, color: Theme.strongBorder })
        return list
    }
    readonly property real longest: Math.max(1, ...rows.map(row => row.seconds))
    title: "Clients"
    spacing: 0

    Repeater {
        model: root.rows
        T.AbstractButton {
            id: entry
            required property var modelData
            Layout.fillWidth: true
            Layout.leftMargin: -8
            Layout.rightMargin: -8
            implicitHeight: 48
            topPadding: 8
            bottomPadding: 10
            enabled: modelData.client !== "" || root.selected !== ""
            focusPolicy: Qt.TabFocus
            checked: root.selected === modelData.client && root.selected !== ""
            Accessible.name: modelData.name
            onClicked: root.picked(modelData.client)
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            background: Rectangle {
                radius: Theme.controlRadius
                color: entry.checked ? Theme.secondary : entry.hovered ? Theme.raised : "transparent"
                FocusRing { control: entry }
            }
            contentItem: ColumnLayout {
                spacing: 6
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    Layout.rightMargin: 8
                    spacing: 12
                    Label { Layout.fillWidth: true; text: entry.modelData.name; color: entry.modelData.name === "No client" ? Theme.muted : Theme.text }
                    Label { text: Format.percent(entry.modelData.seconds, root.report.totalSeconds); color: Theme.muted }
                    Label { Layout.preferredWidth: 70; horizontalAlignment: Text.AlignRight; text: Format.duration(entry.modelData.seconds); color: Theme.soft }
                }
                Bar { Layout.fillWidth: true; Layout.leftMargin: 8; Layout.rightMargin: 8; value: entry.modelData.seconds / root.longest; fill: entry.modelData.color }
            }
        }
    }
    EmptyState {
        visible: root.report !== undefined && root.rows.length === 0
        title: "Nothing recorded"
    }
    Item { Layout.fillHeight: true }
}
