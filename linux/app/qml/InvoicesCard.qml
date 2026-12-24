import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Card {
    id: root
    required property var invoices
    property bool showsAll: false
    readonly property int open: invoices.filter(invoice => !invoice.canceled && !invoice.paidOn).length

    visible: invoices.length > 0
    title: "All invoices"
    hint: open ? open + " not paid" : ""
    spacing: 2
    actions: AppButton {
        visible: root.invoices.length > 6
        text: root.showsAll ? "Show less" : "Show all"
        quiet: true
        implicitHeight: 24
        onClicked: root.showsAll = !root.showsAll
    }

    Repeater {
        model: root.showsAll ? root.invoices : root.invoices.slice(0, 6)
        T.AbstractButton {
            id: row
            required property var modelData
            readonly property string status: Session.invoiceState(modelData)
            Layout.fillWidth: true
            Layout.leftMargin: -8
            Layout.rightMargin: -8
            implicitHeight: 46
            leftPadding: 8
            rightPadding: 8
            focusPolicy: Qt.TabFocus
            Accessible.name: "Invoice " + modelData.number + ", " + modelData.client + ", " + status
            onClicked: Session.chooseForInvoice(modelData)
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
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Label {
                        Layout.fillWidth: true
                        text: row.modelData.number + "  ·  " + row.modelData.client + (row.modelData.project ? " · " + row.modelData.project : "")
                    }
                    Label {
                        Layout.fillWidth: true
                        text: Format.shortDate(row.modelData.fromDate) + " – " + Format.shortDate(row.modelData.toDate)
                        color: Theme.muted
                        font.pixelSize: Theme.small
                    }
                }
                ColumnLayout {
                    spacing: 1
                    Label {
                        Layout.alignment: Qt.AlignRight
                        text: Format.money(row.modelData.net, row.modelData.currency) + (row.modelData.tax ? "  +  " + Format.money(row.modelData.tax, row.modelData.currency) + " tax" : "")
                        color: row.modelData.canceled ? Theme.muted : Theme.soft
                    }
                    Label {
                        Layout.alignment: Qt.AlignRight
                        text: row.status
                        color: row.status === "Overdue" ? Theme.destructive : row.status === "Paid" ? Theme.success : Theme.muted
                        font.pixelSize: Theme.small
                    }
                }
            }
        }
    }
}
