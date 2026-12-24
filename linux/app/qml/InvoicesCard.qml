import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Card {
    id: root
    required property var invoices
    property bool showsAll: false
    readonly property var sums: summary.data ?? []

    function amounts(key) {
        return sums.filter(sum => sum[key] > 0).map(sum => Format.money(sum[key], sum.currency)).join(", ")
    }

    visible: invoices.length > 0
    title: "All invoices"
    hint: amounts("open") ? amounts("open") + " not paid" : ""
    spacing: 2
    actions: [
        Label {
            visible: root.amounts("overdue") !== ""
            text: root.amounts("overdue") + " overdue"
            color: Theme.destructive
            font.pixelSize: Theme.small
        },
        AppButton {
            visible: root.invoices.length > 6
            text: root.showsAll ? "Show less" : "Show all"
            quiet: true
            implicitHeight: 24
            onClicked: root.showsAll = !root.showsAll
        }
    ]

    Query {
        id: summary
        live: false
        path: Billing.summaryPath()
    }

    Repeater {
        model: root.showsAll ? root.invoices : root.invoices.slice(0, 6)
        T.AbstractButton {
            id: row
            required property var modelData
            readonly property string status: Billing.invoiceState(modelData)
            Layout.fillWidth: true
            Layout.leftMargin: -8
            Layout.rightMargin: -8
            implicitHeight: 46
            leftPadding: 8
            rightPadding: 8
            focusPolicy: Qt.TabFocus
            Accessible.name: "Invoice " + modelData.number + ", " + modelData.client + ", " + status
            onClicked: Billing.chooseForInvoice(modelData)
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
                        text: Format.shortDate(row.modelData.fromDate) + " – " + Format.shortDate(row.modelData.toDate) + (row.modelData.tax ? "  ·  " + Format.money(row.modelData.net, row.modelData.currency) + "  +  " + Format.money(row.modelData.tax, row.modelData.currency) + " tax" : "")
                        color: Theme.muted
                        font.pixelSize: Theme.small
                    }
                }
                ColumnLayout {
                    spacing: 1
                    Label {
                        Layout.alignment: Qt.AlignRight
                        text: Format.money(row.modelData.gross, row.modelData.currency)
                        font.features: Theme.figures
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
