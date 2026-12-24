import QtQuick
import QtQuick.Layouts

/** What went wrong and what to do. It is red and has the sign, so it does not depend on the color. */
RowLayout {
    property alias text: words.text
    property alias size: words.font.pixelSize
    visible: text !== ""
    Layout.fillWidth: true
    spacing: Theme.snug
    Icon {
        Layout.alignment: Qt.AlignTop
        name: "triangle-alert"
        color: Theme.destructive
    }
    Label {
        id: words
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        color: Theme.destructive
    }
}
