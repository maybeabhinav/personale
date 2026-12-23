import QtQuick
import QtQuick.Templates as T

T.AbstractButton {
    id: row
    property string glyph
    property color swatch: "transparent"
    width: parent?.width ?? 0
    height: visible ? 32 : 0
    focusPolicy: Qt.TabFocus
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }
    background: Rectangle {
        radius: 5
        color: row.hovered || row.visualFocus ? Theme.hover : "transparent"
    }
    contentItem: Item {
        Icon {
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            visible: row.glyph !== ""
            name: row.glyph
            size: 15
        }
        Rectangle {
            x: 13
            width: 8
            height: 8
            radius: 4
            anchors.verticalCenter: parent.verticalCenter
            visible: row.glyph === ""
            color: row.swatch
        }
        Label {
            x: 36
            width: parent.width - x - 8
            anchors.verticalCenter: parent.verticalCenter
            text: row.text
        }
    }
}
