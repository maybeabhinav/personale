import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Card {
    id: root
    property int count: 3
    property var open: ({})
    readonly property bool isLoaded: Object.keys(open).length >= count
    readonly property bool isEmpty: isLoaded && !Object.values(open).some(isOpen => isOpen)

    title: "Not billed yet"
    spacing: 2
    actions: AppButton {
        text: root.count > 3 ? "Show less" : "Earlier months"
        quiet: true
        implicitHeight: 24
        onClicked: {
            root.open = {}
            root.count = root.count > 3 ? 3 : 12
        }
    }

    Repeater {
        model: root.count
        T.AbstractButton {
            id: row
            required property int index
            readonly property string month: Format.month(Session.today, -1 - index)
            readonly property string name: Qt.formatDate(Format.parse(month), month.slice(0, 4) === Session.today.slice(0, 4) ? "MMMM" : "MMMM yyyy")
            readonly property var clients: [...new Set((billing.data?.rows ?? []).filter(line => !line.billed && line.seconds >= 60).map(line => line.client))]
            readonly property string amounts: (billing.data?.totals ?? []).filter(total => total.openAmount > 0).map(total => Format.money(total.openAmount, total.currency)).join(", ")
            readonly property bool isOpen: amounts !== "" || clients.length > 0
            function report() {
                if (billing.ready)
                    root.open = Object.assign({}, root.open, {
                        [index]: isOpen
                    })
            }
            onIsOpenChanged: report()
            visible: isOpen
            Layout.fillWidth: true
            Layout.leftMargin: -8
            Layout.rightMargin: -8
            implicitHeight: 34
            leftPadding: 8
            rightPadding: 8
            focusPolicy: Qt.TabFocus
            Accessible.name: ["Billing of " + name, clients.join(", "), amounts].filter(text => text).join(", ")
            onClicked: Session.billingRequested(month)
            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
            Query {
                id: billing
                live: false
                path: Session.billingPath(row.month, Session.monthSpan(row.month).to)
                onDataChanged: row.report()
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
                    text: row.clients.join(", ")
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
        visible: root.isEmpty
        Layout.fillWidth: true
        text: "The last " + root.count + " months are billed"
        color: Theme.muted
    }
}
