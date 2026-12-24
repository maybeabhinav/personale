import QtQuick

Segmented {
    options: [
        {
            label: "Time",
            value: "clients"
        },
        {
            label: "Billing",
            value: "billing"
        }
    ]
    value: Session.page === "billing" ? "billing" : "clients"
    onPicked: value => Session.show(value)
}
