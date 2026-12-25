import QtQuick

Segmented {
    options: [["clients", "Time"], ["billing", "Billing"]]
    value: Session.page === "billing" ? "billing" : "clients"
    onPicked: value => Session.show(value)
}
