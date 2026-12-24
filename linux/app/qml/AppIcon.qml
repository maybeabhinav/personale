import QtQuick

Item {
    id: root
    required property string icon
    required property string label
    property color tint: Theme.muted
    property int size: Theme.largeIcon
    implicitWidth: size
    implicitHeight: size
    Rectangle {
        anchors.fill: parent
        visible: root.icon === "" || image.status !== Image.Ready
        radius: Theme.innerRadius
        color: Theme.fade(root.tint, 0.22)
        Label {
            anchors.centerIn: parent
            text: root.label.charAt(0).toUpperCase()
            font.pixelSize: Math.round(root.size * 0.55)
            font.weight: Theme.strong
        }
    }
    Image {
        id: image
        anchors.fill: parent
        sourceSize: Qt.size(Math.ceil(root.size * Screen.devicePixelRatio), Math.ceil(root.size * Screen.devicePixelRatio))
        source: root.icon ? "image://icon/app/" + root.icon : ""
    }
}
