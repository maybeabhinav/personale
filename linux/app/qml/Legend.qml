import QtQuick
import QtQuick.Layouts

/** Up to 4 names wrap. More are one line that begins with the unassigned time. What does not fit is a number, and its hint names all. */
Item {
    id: root
    property var entries: []
    readonly property bool wraps: entries.length <= 4
    readonly property var ordered: wraps ? entries : [...entries.filter(entry => entry.owner === ""), ...entries.filter(entry => entry.owner !== "")]
    readonly property int shown: {
        if (wraps)
            return items.count
        for (let at = 0; at < items.count; ++at) {
            const item = items.itemAt(at)
            if (!item || item.x + item.width > width - (at < items.count - 1 ? 40 : 0))
                return at
        }
        return items.count
    }
    visible: entries.length > 0
    Layout.fillWidth: true
    implicitHeight: flow.implicitHeight
    clip: !wraps
    Flow {
        id: flow
        width: root.wraps ? root.width : 9999
        spacing: root.wraps ? Theme.gap : Theme.pad
        Repeater {
            id: items
            model: root.ordered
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
