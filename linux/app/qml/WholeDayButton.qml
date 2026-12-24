import QtQuick

/** From the active hours to the whole day, and back from the whole day or from a zoom. */
AppButton {
    required property Timeline view
    property bool isTight: false
    keys: isTight ? "" : "W"
    hint: isTight ? (view.isFitted ? "Whole day" : "Active hours") + "  W" : ""
    text: view.isFitted ? "Whole day" : isTight ? "Active" : "Active hours"
    variant: "quiet"
    compact: true
    onClicked: view.toggleWhole()
}
