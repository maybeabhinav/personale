import QtQuick

Image {
    required property string name
    property color color: Theme.muted
    property int size: 16
    width: size
    height: size
    sourceSize: Qt.size(size, size)
    source: name ? "image://icon/" + name + "/" + String(color).slice(-6) : ""
}
