import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Card {
    id: root
    required property var report
    property string selected
    property bool monthly: false
    property var project
    signal picked(string client, string project)
    readonly property var rows: {
        const isWork = entry => entry.client !== Session.internalClient
        const known = report?.clients ?? []
        const list = [...known.filter(isWork), ...known.filter(entry => !isWork(entry))].map(entry => ({
                    client: entry.client,
                    project: entry.project ?? "",
                    name: !isWork(entry) ? Session.label(entry.client) : entry.project ? entry.client + " · " + entry.project : entry.client,
                    seconds: entry.seconds,
                    color: Session.clientColor(entry.client)
                }))
        if (report?.unmatchedSeconds > 0)
            list.push({
                client: "",
                project: "",
                name: "No client",
                seconds: report.unmatchedSeconds,
                color: Theme.strongBorder
            })
        return list
    }
    title: "Clients"
    spacing: 0

    Repeater {
        model: Rows {
            keys: ["client", "project"]
            items: root.rows
        }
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
            checked: root.selected === modelData.client && root.selected !== "" && (root.project === undefined || root.project === modelData.project)
            Accessible.name: modelData.name
            onClicked: root.picked(modelData.client, modelData.project)
            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
            background: Rectangle {
                radius: Theme.controlRadius
                color: entry.checked ? Theme.secondary : entry.hovered ? Theme.raised : "transparent"
                FocusRing {
                    control: entry
                }
            }
            contentItem: ColumnLayout {
                spacing: 6
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    Layout.rightMargin: 8
                    spacing: 12
                    Label {
                        Layout.fillWidth: true
                        text: entry.modelData.name
                        color: ["No client", "Not client work"].includes(entry.modelData.name) ? Theme.muted : Theme.text
                    }
                    Label {
                        text: Format.percent(entry.modelData.seconds, root.report.totalSeconds)
                        color: Theme.muted
                    }
                    Label {
                        readonly property real amount: Session.amount(entry.modelData.client, entry.modelData.seconds)
                        visible: amount > 0 && root.width > 380
                        text: Format.money(amount)
                        color: Theme.muted
                    }
                    Label {
                        Layout.preferredWidth: 70
                        horizontalAlignment: Text.AlignRight
                        text: Format.duration(entry.modelData.seconds)
                        color: Theme.soft
                    }
                    Label {
                        readonly property real wanted: root.monthly && !entry.modelData.project ? Session.profileOf(entry.modelData.client).monthlyHours ?? 0 : 0
                        visible: wanted > 0
                        text: "of " + wanted + "h"
                        color: entry.modelData.seconds > wanted * 3600 ? Theme.warning : Theme.muted
                    }
                }
                Bar {
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    Layout.rightMargin: 8
                    value: entry.modelData.seconds / Math.max(1, root.report.totalSeconds)
                    fill: entry.modelData.color
                }
            }
        }
    }
    EmptyState {
        visible: root.report !== undefined && root.rows.length === 0
        title: "Nothing recorded"
    }
    Item {
        Layout.fillHeight: true
    }
}
