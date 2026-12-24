import QtQuick

Segmented {
    compact: true
    options: [
        {
            label: "Clients",
            value: "client"
        },
        {
            label: "Categories",
            value: "category"
        }
    ]
    value: Settings.byClient ? "client" : "category"
    onPicked: value => Settings.byClient = value === "client"
}
