import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

/** A row of a menu, of a picker and of the search. */
T.ItemDelegate {
    id: row
    property string glyph
    property var swatch
    property bool isSplit: false
    property bool isDanger: false
    property string detail
    property string keys
    property bool isChosen: false
    readonly property bool hasMark: glyph !== "" || swatch !== undefined
    width: parent?.width ?? 0
    height: visible ? Theme.rowHeight : 0
    leftPadding: Theme.snug
    rightPadding: Theme.snug
    focusPolicy: Qt.TabFocus
    Accessible.role: Accessible.MenuItem
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }
    background: Rectangle {
        radius: Theme.innerRadius
        color: row.down || row.highlighted || row.hovered || row.visualFocus ? Theme.hover : Theme.clear
        border.width: row.visualFocus ? Theme.ring : row.highlighted ? Theme.line : 0
        border.color: row.visualFocus ? Theme.primaryText : Theme.strongBorder
    }
    contentItem: RowLayout {
        spacing: Theme.snug
        Item {
            visible: row.hasMark
            implicitWidth: Theme.icon
            implicitHeight: Theme.icon
            Icon {
                visible: row.glyph !== ""
                name: row.glyph
                color: row.isDanger ? Theme.destructive : row.highlighted || row.hovered ? Theme.text : Theme.muted
            }
            Swatch {
                anchors.centerIn: parent
                visible: row.glyph === "" && row.swatch !== undefined
                tint: row.swatch ?? Theme.clear
                isSplit: row.isSplit
            }
        }
        Label {
            Layout.fillWidth: true
            text: row.text
            color: row.isDanger ? Theme.destructive : Theme.text
            font.weight: row.isChosen ? Theme.strong : Theme.regular
        }
        Label {
            visible: text !== ""
            text: row.detail
            color: Theme.soft
            font.pixelSize: Theme.small
        }
        KeyCap {
            text: row.keys
        }
    }
}
