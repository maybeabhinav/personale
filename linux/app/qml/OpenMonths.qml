import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Card {
    id: root
    property int count: 3
    readonly property var rows: (months.data ?? []).filter(month => month.open.length || month.clients.length)

    title: "Not billed yet"
    spacing: 2
    actions: AppButton {
        text: root.count > 3 ? "Show less" : "Earlier months"
        quiet: true
        implicitHeight: 24
        onClicked: root.count = root.count > 3 ? 3 : 12
    }

    Query {
        id: months
        live: false
        path: Billing.monthsPath(root.count)
    }

    Repeater {
        model: Rows {
            keys: ["month"]
            items: root.rows
        }
        T.AbstractButton {
            id: row
            required property var modelData
            readonly property string name: Qt.formatDate(Format.parse(modelData.from), modelData.from.slice(0, 4) === Session.today.slice(0, 4) ? "MMMM" : "MMMM yyyy")
            readonly property string clients: modelData.clients.join(", ")
            readonly property string amounts: modelData.open.map(open => Format.money(open.amount, open.currency)).join(", ")
            Layout.fillWidth: true
            Layout.leftMargin: -8
            Layout.rightMargin: -8
            implicitHeight: 34
            leftPadding: 8
            rightPadding: 8
            focusPolicy: Qt.TabFocus
            Accessible.name: ["Billing of " + name, clients, amounts].filter(text => text).join(", ")
            onClicked: Session.billingRequested(modelData.from)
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
                Label {
                    text: row.name
                }
                Label {
                    Layout.fillWidth: true
                    text: row.clients
                    color: Theme.muted
                }
                Label {
                    text: row.amounts
                    color: Theme.soft
                }
            }
        }
    }
    Label {
        visible: months.ready && root.rows.length === 0
        Layout.fillWidth: true
        text: "The last " + root.count + " months are billed"
        color: Theme.muted
    }
}
