import QtQuick

Segmented {
    implicitHeight: 28
    options: [
        {
            label: "Categories",
            value: "category"
        },
        {
            label: "Clients",
            value: "client"
        }
    ]
    value: Settings.byClient ? "client" : "category"
    onPicked: value => Settings.byClient = value === "client"
}
