import QtQuick
import QtQuick.Layouts

/** A name, and below it what is known about it. */
ColumnLayout {
    property alias title: name.text
    property alias ink: name.color
    property alias detail: about.line
    readonly property bool isCut: name.truncated || about.isCut
    Layout.fillWidth: true
    spacing: 0
    Label {
        id: name
        Layout.fillWidth: true
    }
    Parts {
        id: about
        visible: line !== ""
        Layout.fillWidth: true
    }
}
