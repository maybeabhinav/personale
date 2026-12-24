import QtQuick
import QtQuick.Layouts

/** One line. What does not fit is a number, and its hint names all. */
Item {
    id: root
    property var entries: []
    readonly property int shown: {
        for (let at = 0; at < items.count; ++at) {
            const item = items.itemAt(at)
            if (!item || item.x + item.width > width - (at < items.count - 1 ? 40 : 0))
                return at
        }
        return items.count
    }
    visible: entries.length > 0
    Layout.fillWidth: true
    implicitHeight: row.implicitHeight
    clip: true
    Row {
        id: row
        spacing: Theme.pad
        Repeater {
            id: items
            model: root.entries
            Row {
                id: entry
                required property var modelData
                required property int index
                opacity: index < root.shown ? 1 : 0
                spacing: Theme.snug
                Swatch {
                    tint: entry.modelData.color
                    isSplit: !!entry.modelData.isSplit
                    anchors.verticalCenter: parent.verticalCenter
                }
                Label {
                    text: entry.modelData.name
                    width: Math.min(Math.ceil(implicitWidth), Theme.sized(150))
                    color: Theme.soft
                }
                Label {
                    text: Format.duration(entry.modelData.seconds)
                    color: Theme.muted
                }
            }
        }
    }
    Label {
        x: items.itemAt(root.shown)?.x ?? 0
        visible: root.shown < items.count
        text: "+" + (items.count - root.shown)
        color: Theme.muted
    }
    HoverHandler {
        id: hover
    }
    Hint {
        visible: hover.hovered && root.shown < items.count
        text: root.entries.map(entry => entry.name + "  " + Format.duration(entry.seconds)).join("\n")
    }
}
