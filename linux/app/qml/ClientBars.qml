import QtQuick
import QtQuick.Layouts

Card {
    id: root
    required property var report
    readonly property var rows: {
        const list = (report?.clients ?? []).map(entry => ({
            name: entry.project ? entry.client + " · " + entry.project : entry.client,
            seconds: entry.seconds, color: Session.clientColor(entry.client) }))
        if (report?.unmatchedSeconds > 0) list.push({ name: "No client", seconds: report.unmatchedSeconds, color: Theme.strongBorder })
        return list
    }
    readonly property real longest: Math.max(1, ...rows.map(row => row.seconds))
    title: "Clients"
    spacing: 10

    Repeater {
        model: root.rows
        ColumnLayout {
            id: entry
            required property var modelData
            Layout.fillWidth: true
            spacing: 6
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Label { Layout.fillWidth: true; text: entry.modelData.name; color: entry.modelData.name === "No client" ? Theme.muted : Theme.text }
                Label { text: Format.percent(entry.modelData.seconds, root.report.totalSeconds); color: Theme.muted }
                Label { Layout.preferredWidth: 60; horizontalAlignment: Text.AlignRight; text: Format.duration(entry.modelData.seconds); color: Theme.soft }
            }
            Bar { Layout.fillWidth: true; value: entry.modelData.seconds / root.longest; fill: entry.modelData.color }
        }
    }
    EmptyState {
        visible: root.report !== undefined && root.rows.length === 0
        title: "Nothing recorded"
    }
    Item { Layout.fillHeight: true }
}
