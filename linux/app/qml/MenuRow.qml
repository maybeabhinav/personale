import QtQuick
import QtQuick.Templates as T

T.AbstractButton {
    id: row
    property string glyph
    property color swatch: "transparent"
    width: parent?.width ?? 0
    height: visible ? Theme.rowHeight : 0
    focusPolicy: Qt.TabFocus
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }
    background: Rectangle {
        radius: Theme.innerRadius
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
        Swatch {
            x: 13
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
