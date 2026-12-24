import QtQuick
import QtQuick.Templates as T

Item {
    id: root
    property var blocks: []
    property string selected
    property var marked: []
    property bool isToday: false
    property int current: 0
    signal picked(var block)
    property bool draggable: false
    signal dragged(real from, real to)

    function hourAt(x) {
        return Math.round((first + Math.max(0, Math.min(width, x)) / width * (last - first)) * 12) / 12
    }
    function timeAt(hour) {
        const minutes = Math.round((hour + dayStart) * 60)
        return String(Math.floor(minutes / 60) % 24).padStart(2, "0") + ":" + String(minutes % 60).padStart(2, "0")
    }

    function move(step) {
        const next = Math.max(0, Math.min(spans.length - 1, current + step))
        bars.itemAt(next).forceActiveFocus(Qt.TabFocusReason)
        current = next
    }

    readonly property int dayStart: Settings.dayStartHour
    readonly property var spans: blocks.map(block => {
        const start = offset(block.startTime)
        let end = offset(block.endTime)
        if (end < start)
            end += 24
        return {
            block: block,
            start: start,
            end: end
        }
    })
    readonly property real now: isToday ? offset(Qt.formatTime(Session.clock, "HH:mm")) : 0
    readonly property real first: Math.floor(Math.min(spans.length ? spans[0].start : offset("09:00"), isToday ? now : 24))
    readonly property real last: Math.min(24, Math.max(first + 8, Math.ceil(Math.max(now, ...spans.map(span => span.end)))))
    readonly property int step: (last - first) * 56 > width ? ((last - first) * 28 > width ? 4 : 2) : 1

    implicitHeight: 60

    function offset(time) {
        return (Format.hours(time) - dayStart + 24) % 24
    }
    function hourOf(instant) {
        const time = new Date(instant)
        return (time.getHours() + time.getMinutes() / 60 + time.getSeconds() / 3600 - dayStart + 24) % 24
    }
    function at(hour) {
        return (hour - first) / (last - first) * width
    }

    Rectangle {
        width: parent.width
        height: 36
        radius: 4
        color: Theme.raised
    }
    Repeater {
        model: Math.floor((root.last - root.first) / root.step) + 1
        Item {
            required property int index
            readonly property real hour: root.first + index * root.step
            x: root.at(hour)
            Rectangle {
                width: 1
                height: 36
                color: Theme.border
                visible: parent.x > 0 && parent.x < root.width
            }
            Label {
                readonly property bool isLast: parent.x > root.width - 30
                x: parent.index === 0 ? 0 : isLast ? -width : -width / 2
                y: 42
                text: String((parent.hour + root.dayStart) % 24).padStart(2, "0") + ":00"
                color: Theme.muted
                font.pixelSize: Theme.small
            }
        }
    }
    Repeater {
        id: bars
        model: Rows {
            keys: ["start"]
            items: root.spans
        }
        T.AbstractButton {
            id: span
            required property var modelData
            required property int index
            readonly property bool isSelected: root.selected === modelData.block.startTime
            readonly property var away: modelData.block.away
            readonly property string name: modelData.block.color || away ? "" : Session.headingOf(modelData.block, [])
            readonly property string summary: away ? "Away " + modelData.block.startTime + " – " + modelData.block.endTime + "  ·  Click to say what you did" : modelData.block.startTime + " – " + modelData.block.endTime + "   " + modelData.block.name + "   " + Format.duration(modelData.block.durationSeconds)
            x: root.at(modelData.start)
            width: Math.max(3, root.at(modelData.end) - x - 1)
            height: 36
            focusPolicy: index === Math.min(root.current, root.spans.length - 1) ? Qt.TabFocus : Qt.NoFocus
            opacity: root.marked.length || root.selected && !isSelected ? 0.35 : hovered || visualFocus ? 1 : 0.88
            Accessible.name: summary
            onClicked: away ? Session.breakRequested(away) : root.picked(modelData.block)
            Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Left || event.key === Qt.Key_Right
            Keys.onLeftPressed: root.move(-1)
            Keys.onRightPressed: root.move(1)
            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
            background: Rectangle {
                radius: 3
                color: span.away ? (span.hovered ? Theme.secondary : Theme.card) : span.modelData.block.color ?? Theme.category(span.modelData.block.name)
                border.width: span.isSelected ? 2 : span.away ? 1 : 0
                border.color: span.away ? Theme.strongBorder : Theme.text
                FocusRing {
                    control: span
                }
            }
            Hint {
                visible: span.hovered || span.visualFocus
                delay: 100
                text: span.summary + (span.name ? "\n" + span.name : "")
            }
        }
    }
    Repeater {
        model: root.marked
        Rectangle {
            required property var modelData
            x: root.at(root.hourOf(modelData.from))
            width: Math.max(3, root.at(root.hourOf(modelData.to)) - x)
            height: 36
            radius: Math.min(3, width / 2)
            color: Theme.fade(Theme.text, 0.9)
        }
    }
    DragHandler {
        id: drag
        property real from
        property real to
        enabled: root.draggable
        target: null
        yAxis.enabled: false
        onActiveChanged: {
            if (active)
                from = to = root.hourAt(centroid.pressPosition.x)
            else if (from !== to)
                root.dragged(Math.min(from, to), Math.max(from, to))
        }
        onCentroidChanged: if (active)
            to = root.hourAt(centroid.position.x)
    }
    Rectangle {
        id: range
        visible: drag.active
        x: root.at(Math.min(drag.from, drag.to))
        width: root.at(Math.max(drag.from, drag.to)) - x
        height: 36
        radius: 3
        color: Theme.fade(Theme.text, 0.25)
        border.color: Theme.text
        Hint {
            visible: drag.active
            delay: 0
            text: root.timeAt(Math.min(drag.from, drag.to)) + " – " + root.timeAt(Math.max(drag.from, drag.to))
        }
    }
    Rectangle {
        visible: root.isToday
        x: root.at(root.now)
        y: -3
        width: 2
        height: 42
        radius: 1
        color: Theme.accent
    }
}
