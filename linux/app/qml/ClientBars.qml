import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Card {
    id: root
    required property var report
    property string selected
    property bool monthly: false
    property string from
    property string to
    function clientSeconds(client) {
        return (report?.clients ?? []).filter(entry => entry.client === client).reduce((sum, entry) => sum + entry.seconds, 0)
    }
    property var project
    signal picked(string client, var project)
    readonly property var rows: {
        const isWork = entry => entry.client !== Session.internalClient
        const known = report?.clients ?? []
        const names = [...new Set([...known.filter(isWork), ...known.filter(entry => !isWork(entry))].map(entry => entry.client))]
        const row = (client, name, seconds, part) => ({
                    client: client,
                    project: part ?? "",
                    isPart: part !== undefined,
                    name: name,
                    seconds: seconds,
                    color: Session.clientColor(client)
                })
        const list = []
        for (const client of names.map(name => ({
                    name: name,
                    seconds: clientSeconds(name)
                })).sort((a, b) => (a.name === Session.internalClient) - (b.name === Session.internalClient) || b.seconds - a.seconds)) {
            const parts = known.filter(entry => entry.client === client.name)
            list.push(row(client.name, Session.label(client.name), client.seconds, undefined))
            if (parts.some(entry => entry.project))
                list.push(...parts.map(entry => row(client.name, entry.project || "No project", entry.seconds, entry.project ?? "")))
        }
        if (report?.unmatchedSeconds > 0)
            list.push({
                client: "",
                project: "",
                isPart: false,
                name: "No client",
                seconds: report.unmatchedSeconds,
                color: Theme.strongBorder
            })
        return list
    }
    readonly property real amount: rows.filter(row => !row.isPart && row.client).reduce((sum, row) => sum + Session.amount(row.client, row.seconds), 0)
    title: "Clients"
    actions: Label {
        visible: root.amount > 0
        text: Format.money(root.amount)
        color: Theme.soft
    }
    spacing: 0

    Repeater {
        model: Rows {
            keys: ["client", "project", "isPart"]
            items: root.rows
        }
        T.AbstractButton {
            id: entry
            required property var modelData
            Layout.fillWidth: true
            Layout.leftMargin: -8
            Layout.rightMargin: -8
            implicitHeight: modelData.isPart ? 34 : 48
            topPadding: 8
            bottomPadding: modelData.isPart ? 6 : 10
            enabled: modelData.client !== "" || root.selected !== ""
            focusPolicy: Qt.TabFocus
            checked: root.selected === modelData.client && root.selected !== "" && (modelData.isPart ? root.project === modelData.project : root.project === undefined)
            Accessible.name: modelData.name
            onClicked: root.picked(modelData.client, modelData.isPart ? modelData.project : undefined)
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
                    Layout.leftMargin: entry.modelData.isPart ? 24 : 8
                    Layout.rightMargin: 8
                    spacing: 12
                    Icon {
                        visible: root.from !== "" && !!Session.coveringPeriod(entry.modelData.client, entry.modelData.isPart ? entry.modelData.project : undefined, root.from, root.to)
                        name: "circle-check"
                        size: 14
                        color: Theme.success
                    }
                    Label {
                        Layout.fillWidth: true
                        readonly property real wanted: root.monthly && !entry.modelData.isPart ? Session.profileOf(entry.modelData.client).monthlyHours ?? 0 : 0
                        textFormat: Text.StyledText
                        text: Format.plain(entry.modelData.name) + (wanted > 0 ? "&nbsp;&nbsp;<font color='" + (entry.modelData.seconds > wanted * 3600 ? Theme.destructive : entry.modelData.seconds > wanted * 2880 ? Theme.warning : Theme.muted) + "'>" + Format.percent(entry.modelData.seconds, wanted * 3600) + " of " + wanted + "h</font>" : "")
                        color: entry.modelData.isPart || ["No client", "Not client work"].includes(entry.modelData.name) ? Theme.muted : Theme.text
                    }
                    Label {
                        text: Format.percent(entry.modelData.seconds, root.report.totalSeconds)
                        color: Theme.muted
                    }
                    Label {
                        readonly property real amount: Session.amount(entry.modelData.client, entry.modelData.seconds)
                        visible: root.amount > 0 && root.width > 380
                        Layout.preferredWidth: 80
                        horizontalAlignment: Text.AlignRight
                        text: amount > 0 ? Format.money(amount) : ""
                        color: Theme.muted
                    }
                    Label {
                        Layout.preferredWidth: 70
                        horizontalAlignment: Text.AlignRight
                        text: Format.duration(entry.modelData.seconds)
                        color: Theme.soft
                    }
                }
                Bar {
                    visible: !entry.modelData.isPart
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
