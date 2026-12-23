import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Card {
    id: root
    property bool showsAll: false
    readonly property var all: query.data ?? []
    readonly property real open: all.filter(invoice => !invoice.canceled && !invoice.paidOn).reduce((sum, invoice) => sum + invoice.net + invoice.tax, 0)

    visible: all.length > 0
    title: "Invoices"
    hint: open ? Format.money(open) + " open" : "All paid"
    spacing: 2
    actions: AppButton {
        visible: root.all.length > 6
        text: root.showsAll ? "Show less" : "Show all"
        quiet: true
        implicitHeight: 24
        onClicked: root.showsAll = !root.showsAll
    }

    function stateOf(invoice) {
        return invoice.canceled ? "Canceled" : invoice.paidOn ? "Paid" : invoice.dueOn < Session.today ? "Overdue" : "Due " + Format.shortDate(invoice.dueOn)
    }

    function choose(invoice) {
        const options = [
            {
                label: "Save the PDF again",
                glyph: "briefcase",
                value: () => Session.printInvoice(invoice)
            }
        ]
        if (!invoice.canceled)
            options.push({
                label: invoice.paidOn ? "Mark as not paid" : "Mark as paid",
                glyph: "circle-check",
                value: () => Session.changeInvoice(invoice, invoice.paidOn ? null : Session.today, false)
            })
        options.push({
            label: invoice.canceled ? "Use this invoice again" : "Cancel this invoice and reopen its hours",
            glyph: "x",
            value: () => Session.changeInvoice(invoice, null, !invoice.canceled)
        })
        Session.choiceRequested("Invoice " + invoice.number + ", " + invoice.client, options)
    }

    Query {
        id: query
        live: false
        path: "/api/invoices"
    }
    Repeater {
        model: root.showsAll ? root.all : root.all.slice(0, 6)
        T.AbstractButton {
            id: row
            required property var modelData
            readonly property string status: root.stateOf(modelData)
            Layout.fillWidth: true
            implicitHeight: 46
            leftPadding: 8
            rightPadding: 8
            focusPolicy: Qt.TabFocus
            Accessible.name: "Invoice " + modelData.number + ", " + modelData.client + ", " + status
            onClicked: root.choose(modelData)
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
                        text: Format.money(row.modelData.net + row.modelData.tax)
                        color: Theme.soft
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
