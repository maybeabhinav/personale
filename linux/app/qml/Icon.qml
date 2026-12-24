import QtQuick

Image {
    required property string name
    property color color: Theme.muted
    property int size: Theme.icon
    width: size
    height: size
    sourceSize: Qt.size(Math.ceil(size * Screen.devicePixelRatio), Math.ceil(size * Screen.devicePixelRatio))
    source: name ? "image://icon/" + name + "/" + String(color).slice(-6) : ""
}
