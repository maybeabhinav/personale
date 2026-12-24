import QtQuick
import QtQuick.Templates as T

T.ScrollBar {
    id: bar
    /** Wider than it looks, so the pointer finds it. */
    implicitWidth: Theme.gap
    padding: 2
    leftPadding: orientation === Qt.Vertical ? 6 : 2
    bottomPadding: orientation === Qt.Horizontal ? 6 : 2
    minimumSize: 0.08
    visible: size < 1
    contentItem: Rectangle {
        implicitWidth: Theme.tight
        radius: Theme.tight / 2
        color: bar.pressed ? Theme.text : bar.hovered ? Theme.muted : Theme.strongBorder
    }
}
