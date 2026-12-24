import QtQuick

AppButton {
    id: root
    readonly property var late: (invoices.data ?? []).filter(sum => sum.overdueCount > 0)
    readonly property bool isLate: late.length > 0
    text: Format.plural(late.reduce((sum, late) => sum + late.overdueCount, 0), "invoice", "invoices") + " overdue  ·  " + late.map(late => Format.money(late.overdue, late.currency)).join(", ")
    glyph: "briefcase"
    hint: "Opens Billing"
    variant: "quiet"
    onClicked: Session.show("billing")

    Query {
        id: invoices
        live: false
        path: Billing.summaryPath()
    }
}
