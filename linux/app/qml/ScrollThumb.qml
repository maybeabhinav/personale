import QtQuick
import QtQuick.Templates as T

T.ScrollBar {
    id: bar
    implicitWidth: 8
    padding: 2
    minimumSize: 0.08
    visible: size < 1
    contentItem: Rectangle {
        implicitWidth: 4
        radius: 2
        color: bar.pressed || bar.hovered ? Theme.muted : Theme.strongBorder
        opacity: bar.active || bar.hovered ? 1 : 0.5
    }
}
