import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Card {
    id: root
    signal picked(string client, string month)
    readonly property string thisMonth: Session.today.slice(0, 8) + "01"
    readonly property string first: {
        const day = Format.parse(thisMonth)
        day.setMonth(day.getMonth() - 12)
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
                seconds: 0,
                hours: 0
            }
            map[key].seconds += day.seconds
            map[key].hours += Settings.rounding ? Session.roundedHours(day.seconds, Settings.rounding) : day.seconds / 3600
        }
        return Object.values(map).filter(row => row.seconds >= 60).sort((a, b) => b.month.localeCompare(a.month) || b.seconds - a.seconds)
    }
    readonly property real amount: rows.reduce((sum, row) => sum + row.hours * (Session.profileOf(row.client).rate ?? 0), 0)

    visible: rows.length > 0
    title: "Not billed yet"
    hint: amount ? Format.money(amount) : ""
    property bool showsAll: false
    actions: AppButton {
        visible: root.rows.length > 6
        text: root.showsAll ? "Show less" : "Show all " + root.rows.length
        quiet: true
        implicitHeight: 24
        onClicked: root.showsAll = !root.showsAll
    }
    spacing: 2

    Query {
        id: days
        live: false
        path: Session.range("/api/clients/days", root.first, Format.addDays(root.thisMonth, -1))
    }
    Repeater {
        model: root.showsAll ? root.rows : root.rows.slice(0, 6)
        T.AbstractButton {
            id: row
            required property var modelData
            readonly property string month: Qt.formatDate(Format.parse(modelData.month), modelData.month.slice(0, 4) === Session.today.slice(0, 4) ? "MMMM" : "MMMM yyyy")
            readonly property real amount: modelData.hours * (Session.profileOf(modelData.client).rate ?? 0)
            Layout.fillWidth: true
            implicitHeight: 34
            leftPadding: 8
            rightPadding: 8
            focusPolicy: Qt.TabFocus
            Accessible.name: modelData.client + ", " + month + ", " + Format.duration(modelData.seconds)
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
                    Layout.minimumWidth: 60
                    text: row.modelData.client
                }
                Label {
                    text: root.width > 380 ? row.month : row.month.slice(0, 3)
                    color: Theme.muted
                }
                Label {
                    Layout.preferredWidth: root.width > 380 ? 80 : 60
                    horizontalAlignment: Text.AlignRight
                    text: Format.duration(row.modelData.seconds)
                    color: Theme.soft
                }
                Label {
                    visible: root.amount > 0
                    Layout.preferredWidth: root.width > 380 ? 90 : 76
                    horizontalAlignment: Text.AlignRight
                    text: row.amount ? Format.money(row.amount) : ""
                    color: Theme.soft
                }
            }
        }
    }
}
