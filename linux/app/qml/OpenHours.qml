import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Card {
    id: root
    signal picked(string client, string month)
    readonly property string thisMonth: Session.today.slice(0, 8) + "01"
    readonly property string first: {
        const day = Format.parse(thisMonth)
        day.setMonth(day.getMonth() - 3)
        return Format.iso(day)
    }
    readonly property var rows: {
        const map = {}
        for (const day of days.data ?? []) {
            if (!day.client || day.client === Session.internalClient)
                continue
            if (Session.billedPeriods(day.client, day.project ?? "", day.date, day.date).length)
                continue
            const month = day.date.slice(0, 8) + "01"
            const key = month + day.client
            map[key] = map[key] ?? {
                month: month,
                client: day.client,
                seconds: 0
            }
            map[key].seconds += day.seconds
        }
        return Object.values(map).filter(row => row.seconds >= 60).sort((a, b) => b.month.localeCompare(a.month) || b.seconds - a.seconds)
    }
    readonly property real amount: rows.reduce((sum, row) => sum + (Session.amount(row.client, row.seconds) || 0), 0)

    visible: rows.length > 0
    title: "Not billed yet"
    hint: amount ? Format.money(amount) : "Last 3 months"
    spacing: 2

    Query {
        id: days
        live: false
        path: Session.range("/api/clients/days", root.first, Format.addDays(root.thisMonth, -1))
    }
    Repeater {
        model: root.rows
        T.AbstractButton {
            id: row
            required property var modelData
            readonly property real amount: Session.amount(modelData.client, modelData.seconds)
            Layout.fillWidth: true
            implicitHeight: 34
            leftPadding: 8
            rightPadding: 8
            focusPolicy: Qt.TabFocus
            Accessible.name: modelData.client + ", " + monthLabel.text + ", " + Format.duration(modelData.seconds)
            onClicked: root.picked(modelData.client, modelData.month)
            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
            background: Rectangle {
                radius: Theme.controlRadius
                color: row.hovered ? Theme.raised : "transparent"
                FocusRing {
                    control: row
                }
            }
            contentItem: RowLayout {
                spacing: 10
                Rectangle {
                    implicitWidth: 8
                    implicitHeight: 8
                    radius: 4
                    color: Session.clientColor(row.modelData.client)
                }
                Label {
                    Layout.fillWidth: true
                    text: row.modelData.client
                }
                Label {
                    id: monthLabel
                    text: Qt.formatDate(Format.parse(row.modelData.month), "MMMM")
                    color: Theme.muted
                }
                Label {
                    Layout.preferredWidth: 80
                    horizontalAlignment: Text.AlignRight
                    text: Format.duration(row.modelData.seconds)
                    color: Theme.soft
                }
                Label {
                    visible: root.amount > 0
                    Layout.preferredWidth: 90
                    horizontalAlignment: Text.AlignRight
                    text: row.amount ? Format.money(row.amount) : ""
                    color: Theme.soft
                }
            }
        }
    }
}
