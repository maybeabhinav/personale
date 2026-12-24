import QtQuick
import QtQuick.Layouts

/** One card of settings. Its rows are made when they are first shown. */
Card {
    id: section
    property string filter
    property string current
    default property Component rows
    readonly property bool isFound: (loader.item as SettingRows)?.isFound ?? false
    readonly property bool isWanted: filter !== "" || title === current
    visible: filter ? isFound : title === current
    Layout.fillWidth: true
    onIsWantedChanged: if (isWanted)
        loader.active = true
    content: Loader {
        id: loader
        active: false
        Layout.fillWidth: true
        sourceComponent: section.rows
    }
    Component.onCompleted: loader.active = isWanted
}
