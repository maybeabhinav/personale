import QtQuick
import QtQuick.Layouts

Flow {
    id: root
    property var entries: []
    visible: entries.length > 0
    Layout.fillWidth: true
    spacing: 18
    Repeater {
        model: root.entries
        Row {
            id: entry
            required property var modelData
            spacing: 7
            Rectangle {
                width: 8
                height: 8
                radius: 4
                color: entry.modelData.color
                anchors.verticalCenter: parent.verticalCenter
            }
            Label {
                text: entry.modelData.name
                color: Theme.soft
            }
            Label {
                text: Format.duration(entry.modelData.seconds)
                color: Theme.muted
            }
        }
    }
}
