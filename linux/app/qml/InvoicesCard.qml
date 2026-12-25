import QtQuick
import QtQuick.Layouts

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
    spacing: 0
    actions: [
        Label {
            visible: root.amounts("overdue") !== ""
            text: root.amounts("overdue") + " overdue"
            color: Theme.destructive
            font.pixelSize: Theme.small
        },
        QuietButton {
            visible: root.invoices.length > 6
            text: root.showsAll ? "Show less" : "Show all"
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
        RowButton {
            id: row
            required property var modelData
            readonly property string status: Billing.invoiceState(modelData)
            implicitHeight: Theme.tallRowHeight
            Accessible.name: "Invoice " + modelData.number + ", " + modelData.client + ", " + status
            onClicked: Billing.chooseForInvoice(modelData)
            contentItem: RowLayout {
                spacing: Theme.gap
                Swatch {
                    tint: Session.clientColor(row.modelData.client)
                }
                TwoLines {
                    title: row.modelData.number + "  ·  " + row.modelData.client + (row.modelData.project ? " · " + row.modelData.project : "")
                    detail: Format.shortDate(row.modelData.fromDate) + " – " + Format.shortDate(row.modelData.toDate) + (row.modelData.tax ? "  ·  " + Format.money(row.modelData.net, row.modelData.currency) + "  +  " + Format.money(row.modelData.tax, row.modelData.currency) + " tax" : "")
                }
                ColumnLayout {
                    spacing: 0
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
