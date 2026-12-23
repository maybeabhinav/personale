import QtQuick

Item {
    id: root
    property var blocks: []
    property string selected
    property bool isToday: false
    signal picked(var block)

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
        model: root.spans
        Rectangle {
            id: span
            required property var modelData
            readonly property bool isSelected: root.selected === modelData.block.startTime
            x: root.at(modelData.start)
            width: Math.max(3, root.at(modelData.end) - x - 1)
            height: 36
            radius: 3
            color: Theme.category(modelData.block.name)
            opacity: root.selected && !isSelected ? 0.35 : hover.hovered ? 1 : 0.88
            border.width: isSelected ? 2 : 0
            border.color: Theme.text
            Accessible.role: Accessible.Button
            Accessible.name: modelData.block.name + ", " + modelData.block.startTime + " to " + modelData.block.endTime
            Accessible.onPressAction: root.picked(modelData.block)
            HoverHandler {
                id: hover
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                onTapped: root.picked(span.modelData.block)
            }
            Hint {
                visible: hover.hovered
                delay: 100
                text: span.modelData.block.startTime + " – " + span.modelData.block.endTime + "   " + span.modelData.block.name + "   " + Format.duration(span.modelData.block.durationSeconds)
            }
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
