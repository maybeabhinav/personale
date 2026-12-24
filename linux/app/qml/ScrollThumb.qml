import QtQuick
import QtQuick.Templates as T

T.ScrollBar {
    id: bar
    implicitWidth: Theme.snug
    padding: 2
    minimumSize: 0.08
    visible: size < 1
    contentItem: Rectangle {
        implicitWidth: Theme.tight
        radius: Theme.tight / 2
        color: bar.pressed ? Theme.text : bar.hovered ? Theme.muted : Theme.strongBorder
    }
}
