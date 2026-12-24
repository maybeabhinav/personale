import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

/** A row of a list that opens something. */
T.AbstractButton {
    id: row
    property bool current: false
    Layout.fillWidth: true
    Layout.leftMargin: -8
    Layout.rightMargin: -8
    implicitHeight: Theme.rowHeight
    leftPadding: 8
    rightPadding: 8
    focusPolicy: Qt.TabFocus
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }
    background: Rectangle {
        radius: Theme.controlRadius
        color: row.current || row.checked ? Theme.secondary : row.hovered ? Theme.raised : "transparent"
        FocusRing {
            control: row
        }
    }
}
