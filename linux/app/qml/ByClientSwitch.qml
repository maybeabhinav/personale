import QtQuick

Segmented {
    compact: true
    options: [["client", "Clients"], ["category", "Categories"]]
    value: Settings.byClient ? "client" : "category"
    onPicked: value => Settings.byClient = value === "client"
}
