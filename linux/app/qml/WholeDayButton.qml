import QtQuick

/** From the active hours to the whole day, and back from the whole day or from a zoom. */
AppButton {
    required property Timeline view
    property bool isTight: false
    keys: isTight ? "" : "W"
    hint: isTight ? "Show " + (view.isFitted ? "all 24 hours" : "the hours with time") : ""
    hintKeys: isTight ? "W" : ""
    text: view.isFitted ? "Whole day" : isTight ? "Active" : "Active hours"
    variant: "quiet"
    compact: true
    onClicked: view.toggleWhole()
}
