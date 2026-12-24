import QtQuick
import QtQuick.Templates as T

Item {
    id: root
    property var blocks: []
    property string selected
    property var marked: []
    /** One chosen range has the outline, and the other marked ranges only keep their color. */
    property bool isChosen: false
    property int barHeight: 44
    /** The color of a marked range. */
    property var tintOf: () => Theme.strongBorder
    property bool isToday: false
    property int current: 0
    signal picked(var block, string time)
    property bool draggable: false
    signal dragged(real from, real to)

    /** The hours on screen after a zoom. 0 is the whole day. */
    property real shownHours: 0
    property real origin: 0
    property real chosenStart: -1
    property real chosenEnd: -1
    readonly property int dayStart: Settings.dayStartHour
    readonly property var spans: blocks.map(block => Object.assign({
            block: block
        }, spanOf(block.from ?? block.startedAt, block.to ?? block.endedAt)))
    readonly property real now: isToday ? offset(Qt.formatTime(Session.clock, "HH:mm")) : 0
    readonly property real first: Math.floor(Math.min(spans.length ? spans[0].start : offset("09:00"), isToday ? now : 24))
    readonly property real last: Math.min(24, Math.max(first + 8, Math.ceil(Math.max(now, ...spans.map(span => span.end)))))
    readonly property bool isZoomed: shownHours > 0 && shownHours < last - first
    readonly property real hours: isZoomed ? shownHours : last - first
    readonly property real from: isZoomed ? within(origin) : first
    readonly property real to: from + hours
    readonly property real step: [1 / 12, 1 / 4, 1 / 2, 1, 2, 4].find(step => (isZoomed || step >= 1) && step / hours * width >= 56) ?? 4
    readonly property int tabStop: {
        const at = Math.min(current, spans.length - 1)
        return at >= 0 && isInView(spans[at]) ? at : spans.findIndex(isInView)
    }

    implicitHeight: barHeight + 24
    onChosenStartChanged: Qt.callLater(showChosen)

    function offset(time) {
        return (Format.hours(time) - dayStart + 24) % 24
    }
    function hourOf(instant) {
        return offset(Qt.formatTime(new Date(instant), "HH:mm:ss"))
    }
    function spanOf(from, to) {
        const [start, end] = [hourOf(from), hourOf(to)]
        return {
            start: start,
            end: end < start ? end + 24 : end
        }
    }
    function at(hour) {
        return (hour - from) / hours * width
    }
    function lengthOf(from, to) {
        return Format.duration(Math.round((to - from) * 60) * 60)
    }
    function edge(hour) {
        return Math.max(0, Math.min(width, at(hour)))
    }
    function isInView(span) {
        return span.end > from && span.start < to
    }
    function hourAt(x) {
        return from + Math.max(0, Math.min(width, x)) / width * hours
    }
    function snapped(x) {
        const parts = isZoomed ? 60 : 12
        return Math.round(hourAt(x) * parts) / parts
    }
    function clock(hour) {
        const seconds = Math.round((hour + dayStart) * 3600)
        return [Math.floor(seconds / 3600) % 24, Math.floor(seconds / 60) % 60, seconds % 60].map(part => String(part).padStart(2, "0")).join(":")
    }
    function timeAt(hour) {
        return clock(hour).slice(0, 5)
    }

    function within(hour) {
        return Math.max(first, Math.min(last - hours, hour))
    }
    function pan(distance) {
        glide.stop()
        origin = within(from + distance)
    }
    function reveal(span) {
        if (isZoomed && (span.start < from || span.end > to))
            origin = within((span.start + span.end - hours) / 2)
    }
    function showChosen() {
        if (chosenStart >= 0)
            reveal({
                start: chosenStart,
                end: chosenEnd
            })
    }
    function clear() {
        glide.stop()
        shownHours = 0
    }
    function reset() {
        if (isZoomed || glide.running)
            glideTo(last - first, first)
    }

    function glideTo(hours, start) {
        glide.stop()
        if (!isZoomed) {
            shownHours = last - first
            origin = first
        }
        wantedHours = hours
        wantedOrigin = start
        glide.start()
    }

    /** Keeps the hour at its share of the width. The closest view is one hour. */
    function zoom(factor, hour, share) {
        const wanted = Math.max(1, Math.min(last - first, (glide.running ? wantedHours : hours) / factor))
        glideTo(wanted, Math.max(first, Math.min(last - wanted, hour - share * wanted)))
    }
    function zoomAt(x, factor) {
        const [hour, wanted] = [hourAt(x), Math.max(1, hours / factor)]
        glide.stop()
        shownHours = wanted < last - first ? wanted : 0
        origin = within(hour - x / width * hours)
    }
    /** Zooms around the focused block, the selected row, the pointer or the middle. */
    function zoomStep(factor) {
        const focused = spans.find((span, index) => (bars.itemAt(index) as T.AbstractButton)?.visualFocus)
        const span = focused ?? (chosenStart >= 0 ? {
                start: chosenStart,
                end: chosenEnd
            } : null)
        if (span)
            zoom(factor, (span.start + span.end) / 2, 0.5)
        else {
            const x = pointer.hovered ? pointer.point.position.x : width / 2
            zoom(factor, hourAt(x), x / width)
        }
    }

    property real wantedHours: 0
    property real wantedOrigin: 0
    ParallelAnimation {
        id: glide
        NumberAnimation {
            target: root
            property: "shownHours"
            to: root.wantedHours
            duration: Theme.calm
            easing.type: Theme.easing
        }
        NumberAnimation {
            target: root
            property: "origin"
            to: root.wantedOrigin
            duration: Theme.calm
            easing.type: Theme.easing
        }
        onFinished: if (!root.isZoomed)
            root.shownHours = 0
    }

    function move(step) {
        const next = Math.max(0, Math.min(spans.length - 1, current + step))
        reveal(spans[next])
        bars.itemAt(next).forceActiveFocus(Qt.TabFocusReason)
        current = next
    }

    Rectangle {
        width: parent.width
        height: root.barHeight
        radius: Theme.innerRadius
        color: Theme.raised
    }
    Repeater {
        model: Math.floor(root.to / root.step + 0.001) - Math.ceil(root.from / root.step - 0.001) + 1
        Item {
            required property int index
            readonly property real hour: (Math.ceil(root.from / root.step - 0.001) + index) * root.step
            x: root.at(hour)
            Rectangle {
                width: 1
                height: root.barHeight
                color: Theme.border
                visible: parent.x > 0 && parent.x < root.width
            }
            Label {
                x: Math.max(-parent.x, Math.min(root.width - parent.x - width, -width / 2))
                y: root.barHeight + 7
                text: root.timeAt(parent.hour)
                color: Theme.muted
                font.pixelSize: Theme.label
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
            readonly property var excluded: modelData.block.excluded
            readonly property string name: modelData.block.color || away || excluded ? "" : Session.headingOf(modelData.block, [])
            readonly property string summary: away ? "Away " + modelData.block.startTime + " – " + modelData.block.endTime + "  ·  Click to say what you did" : excluded ? Entries.excludedText(excluded) : modelData.block.startTime + " – " + modelData.block.endTime + "   " + modelData.block.name + "   " + Format.duration(modelData.block.durationSeconds)
            x: Math.min(root.width - 3, root.edge(modelData.start))
            width: Math.max(3, root.edge(modelData.end) - x - 1)
            visible: root.isInView(modelData)
            height: root.barHeight
            readonly property color tint: excluded || away ? "transparent" : modelData.block.color ?? Theme.category(modelData.block.name)
            readonly property color ink: excluded || away ? Theme.muted : Theme.inkOn(tint)
            focusPolicy: activeFocus || index === root.tabStop ? Qt.TabFocus : Qt.NoFocus
            readonly property bool isDimmed: root.marked.length > 0 || root.selected !== "" && !isSelected
            readonly property bool isPlain: !excluded && !away
            Accessible.name: summary
            onClicked: away ? Session.breakRequested(away) : root.picked(modelData.block, visualFocus && modelData.block.lastTime ? modelData.block.lastTime : root.clock(Math.max(modelData.start, Math.min(modelData.end - 1 / 3600, root.hourAt(x + pressX)))))
            onDoubleClicked: root.reset()
            Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Left || event.key === Qt.Key_Right
            Keys.onLeftPressed: root.move(-1)
            Keys.onRightPressed: root.move(1)
            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
            background: Rectangle {
                radius: Math.min(3, width / 2)
                color: span.isPlain ? Theme.card : span.hovered ? Theme.secondary : Theme.raised
                border.width: span.isSelected ? 2 : span.away ? 1 : 0
                border.color: span.isSelected ? Theme.text : Theme.border
                Rectangle {
                    visible: span.isPlain
                    anchors.fill: parent
                    anchors.margins: parent.border.width
                    radius: parent.radius
                    color: span.hovered ? Qt.tint(span.tint, Theme.fade(span.ink, 0.12)) : span.tint
                    opacity: span.isDimmed ? 0.5 : 1
                }
                Rectangle {
                    visible: !!span.excluded
                    y: Math.round(parent.height / 2) - 1
                    width: parent.width
                    height: 2
                    color: Theme.strongBorder
                }
                Loader {
                    active: span.width >= 44 && !span.excluded && !span.isDimmed
                    x: 8
                    width: parent.width - 14
                    anchors.verticalCenter: parent.verticalCenter
                    sourceComponent: Column {
                        visible: nameLabel.implicitWidth <= width
                        spacing: 1
                        Label {
                            id: nameLabel
                            width: parent.width
                            text: span.name || span.modelData.block.name
                            color: span.ink
                            font.pixelSize: Theme.small
                            font.weight: Font.Medium
                        }
                        Label {
                            visible: root.barHeight >= 52
                            width: parent.width
                            text: Format.duration(span.modelData.block.durationSeconds)
                            color: span.ink
                            font.pixelSize: Theme.label
                        }
                    }
                }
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
            readonly property var span: root.spanOf(modelData.from, modelData.to)
            visible: root.isInView(span)
            x: Math.min(root.width - 3, root.edge(span.start))
            width: Math.max(3, root.edge(span.end) - x)
            height: root.barHeight
            radius: Math.min(3, width / 2)
            color: width < 7 && !root.isChosen ? Theme.text : modelData.away || modelData.excluded ? "transparent" : root.tintOf(modelData)
            border.width: root.isChosen ? 0 : 2
            border.color: Theme.text
        }
    }
    Rectangle {
        readonly property bool isInView: root.isInView({
            start: root.chosenStart,
            end: root.chosenEnd
        })
        visible: root.isChosen && root.chosenStart >= 0 && isInView
        x: Math.min(root.width - 3, root.edge(root.chosenStart))
        width: Math.max(3, root.edge(root.chosenEnd) - x)
        height: root.barHeight
        radius: Math.min(3, width / 2)
        color: width < 7 ? Theme.text : "transparent"
        border.width: 2
        border.color: Theme.text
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
                from = to = root.snapped(centroid.pressPosition.x)
            else if (from !== to)
                root.dragged(Math.min(from, to), Math.max(from, to))
        }
        onCentroidChanged: if (active)
            to = root.snapped(centroid.position.x)
    }
    Rectangle {
        id: range
        visible: drag.active
        x: root.edge(Math.min(drag.from, drag.to))
        width: root.edge(Math.max(drag.from, drag.to)) - x
        height: root.barHeight
        radius: 3
        color: Theme.fade(Theme.text, 0.25)
        border.color: Theme.text
        Hint {
            visible: drag.active
            delay: 0
            text: root.timeAt(Math.min(drag.from, drag.to)) + " – " + root.timeAt(Math.max(drag.from, drag.to)) + "   " + root.lengthOf(Math.min(drag.from, drag.to), Math.max(drag.from, drag.to))
        }
    }
    Rectangle {
        visible: root.isToday && root.now >= root.from && root.now <= root.to
        x: root.at(root.now)
        y: -3
        width: 2
        height: root.barHeight + 6
        radius: 1
        color: Theme.accent
    }
    ScrollThumb {
        orientation: Qt.Horizontal
        y: root.barHeight
        width: parent.width
        height: 7
        size: root.hours / (root.last - root.first)
        position: (root.from - root.first) / (root.last - root.first)
        onPositionChanged: if (pressed)
            root.origin = root.first + position * (root.last - root.first)
    }
    Item {
        id: readout
        readonly property real hour: drag.active ? drag.to : root.hourAt(pointer.point.position.x)
        visible: root.draggable && (pointer.hovered || drag.active)
        x: root.edge(hour)
        Rectangle {
            width: 1
            height: root.barHeight
            color: Theme.fade(Theme.text, 0.6)
        }
        Rectangle {
            x: Math.max(-parent.x, Math.min(root.width - parent.x - width, -width / 2))
            y: root.barHeight + 5
            width: time.width + 12
            height: 18
            radius: Theme.innerRadius
            color: Theme.hover
            Label {
                id: time
                anchors.centerIn: parent
                text: root.timeAt(drag.active ? readout.hour : Math.floor(readout.hour * 60 + 0.01) / 60)
                font.pixelSize: Theme.small
            }
        }
    }
    HoverHandler {
        id: pointer
    }
    TapHandler {
        enabled: root.draggable
        onDoubleTapped: root.reset()
    }

    component Wheel: WheelHandler {
        enabled: root.draggable
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            const distance = orientation === Qt.Vertical ? event.angleDelta.y : event.angleDelta.x
            if (event.modifiers & Qt.ControlModifier)
                root.zoomAt(point.position.x, Math.pow(2, distance / 240))
            else
                root.pan(-distance / 120 * root.hours * 0.15)
        }
    }
    Wheel {}
    Wheel {
        orientation: Qt.Horizontal
    }
}
