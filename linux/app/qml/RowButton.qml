import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

/** A row of a list. Its content starts at the edge of the card, and its background goes beyond it. */
T.AbstractButton {
    id: row
    property bool current: false
    property bool marked: false
    Layout.fillWidth: true
    Layout.leftMargin: -Theme.snug
    Layout.rightMargin: -Theme.snug
    implicitHeight: Theme.rowHeight
    leftPadding: Theme.snug
    rightPadding: Theme.snug
    focusPolicy: Qt.TabFocus
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }
    background: RowFill {
        control: row
        current: row.current || row.checked
        marked: row.marked
    }
}
