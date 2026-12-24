import QtQuick
import QtQuick.Templates as T

Item {
    id: root
    /** Each has { from, to, startTime, endTime, durationSeconds, owner, name, color }, in the order of time. */
    property var blocks: []
    /** Moments without a length. */
    property var points: []
    property var marked: []
    /** One chosen range has the outline, and the other marked ranges only keep their color. */
    property bool isChosen: false
    property int barHeight: 44
    /** The color of a marked range. */
    property var tintOf: () => Theme.strongBorder
    property bool isToday: false
    property int current: 0
    signal picked(string time)
    /** A stretch with more owners than its width can show. It is never one thing to edit. */
    signal opened(real from, real to)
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
        }, spanOf(block.from, block.to)))
    /** In pixels: a narrower visit cannot show its color, and the mark of a mixed stretch has this width. */
    readonly property int thinnest: 2
    readonly property int markWidth: 6
    readonly property real pixel: (glide.running ? wantedHours : hours) / Math.max(1, width)
    readonly property var pieces: cut(spans, mixedStretches(spans, pixel), pixel)
    readonly property real now: isToday ? offset(Qt.formatTime(Session.clock, "HH:mm")) : 0
    readonly property var pointHours: points.map(point => hourOf(point.from))
    readonly property real first: Math.floor(Math.min(...(spans.length + points.length ? [...spans.slice(0, 1).map(span => span.start), ...pointHours] : [offset("09:00")]), isToday ? now : 24))
    readonly property real last: Math.min(24, Math.max(first + 8, Math.ceil(Math.max(now, ...spans.map(span => span.end), ...pointHours))))
    readonly property bool isZoomed: shownHours > 0 && shownHours < last - first
    readonly property real hours: isZoomed ? shownHours : last - first
    readonly property real from: isZoomed ? within(origin) : first
    readonly property real to: from + hours
    readonly property real step: [1 / 12, 1 / 4, 1 / 2, 1, 2, 4].find(step => (isZoomed || step >= 1) && step / hours * width >= 56) ?? 4
    readonly property int tabStop: {
        const at = Math.min(current, pieces.length - 1)
        return at >= 0 && isInView(pieces[at]) ? at : pieces.findIndex(isInView)
    }

    implicitHeight: barHeight + Theme.loose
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
    /** The stretches around visits that are too narrow to show and have time of another owner beside them. */
    function mixedStretches(spans, pixel) {
        const found = []
        const least = thinnest * pixel
        const isThin = span => span.end - span.start < least
        spans.forEach((span, at) => {
            if (!isThin(span))
                return
            const [middle, half] = [(span.start + span.end) / 2, markWidth * pixel / 2]
            let [start, end] = [middle - half, middle + half]
            const [before, after] = [spans[at - 1], spans[at + 1]]
            if (before && before.end > start && start - before.start < least)
                start = Math.min(start, before.start)
            if (after && after.start < end && after.end - end < least)
                end = Math.max(end, after.end)
            const last = found[found.length - 1]
            if (last && start - last.end < least)
                last.end = Math.max(last.end, end)
            else
                found.push({
                    start: start,
                    end: end
                })
        })
        return found.map(stretch => Object.assign({
                parts: spans.filter(span => span.end > stretch.start && span.start < stretch.end)
            }, stretch)).filter(stretch => stretch.parts.some(part => part.block.owner !== stretch.parts[0].block.owner))
    }

    /** What is drawn: the blocks without their mixed stretches, and one mark for each of these. */
    function cut(spans, stretches, pixel) {
        const pieces = stretches.map(stretch => ({
                    start: stretch.start,
                    end: stretch.end,
                    isMixed: true,
                    summary: mixedText(stretch)
                }))
        for (const span of spans) {
            let start = span.start
            const add = end => {
                if (end - start > pixel / 10)
                    pieces.push({
                        start: start,
                        end: end,
                        block: span.block
                    })
            }
            for (const stretch of stretches)
                if (stretch.end > start && stretch.start < span.end) {
                    add(stretch.start)
                    start = stretch.end
                }
            if (start === span.start || start < span.end)
                add(Math.max(span.end, start === span.start ? start + pixel : 0))
        }
        return pieces.sort((a, b) => a.start - b.start)
    }

    function mixedText(stretch) {
        const sums = {}
        for (const part of stretch.parts) {
            const share = (Math.min(part.end, stretch.end) - Math.max(part.start, stretch.start)) / Math.max(1 / 3600, part.end - part.start)
            sums[part.block.name] = (sums[part.block.name] ?? 0) + part.block.durationSeconds * share
        }
        return [timeAt(stretch.start) + " – " + timeAt(stretch.end) + "   Mixed", ...Object.entries(sums).sort((a, b) => b[1] - a[1]).map(([name, seconds]) => name + "  " + Format.duration(seconds)), "Click to see its parts"].join("\n")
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
    /** Makes room for the parts of a stretch. */
    function zoomTo(from, to) {
        const wanted = Math.max(1, Math.min((to - from) * 4, hours / 2))
        glideTo(wanted, Math.max(first, Math.min(last - wanted, (from + to - wanted) / 2)))
    }
    function zoomAt(x, factor) {
        const [hour, wanted] = [hourAt(x), Math.max(1, hours / factor)]
        glide.stop()
        shownHours = wanted < last - first ? wanted : 0
        origin = within(hour - x / width * hours)
    }
    /** Zooms around the focused block, the selected row, the pointer or the middle. */
    function zoomStep(factor) {
        const focused = pieces.find((span, index) => (bars.itemAt(index) as T.AbstractButton)?.visualFocus)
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
            duration: Theme.motion
            easing.type: Theme.easing
        }
        NumberAnimation {
            target: root
            property: "origin"
            to: root.wantedOrigin
            duration: Theme.motion
            easing.type: Theme.easing
        }
        onFinished: if (!root.isZoomed)
            root.shownHours = 0
    }

    /** A range over a mixed stretch would give visits that nobody can see. */
    function choose(from, to) {
        if (pieces.some(piece => piece.isMixed && piece.end > from && piece.start < to))
            opened(from, to)
        else
            dragged(from, to)
    }

    function move(step) {
        const next = Math.max(0, Math.min(pieces.length - 1, current + step))
        reveal(pieces[next])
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
            Line {
                height: root.barHeight
                visible: parent.x > 0 && parent.x < root.width
            }
            Label {
                x: Math.max(-parent.x, Math.min(root.width - parent.x - width, -width / 2))
                y: root.barHeight + Theme.snug
                text: root.timeAt(parent.hour)
                color: Theme.muted
                font.pixelSize: Theme.small
            }
        }
    }
    Repeater {
        id: bars
        model: Rows {
            keys: ["start"]
            items: root.pieces
        }
        T.AbstractButton {
            id: span
            required property var modelData
            required property int index
            readonly property var block: modelData.block ?? {}
            readonly property bool isMixed: !!modelData.isMixed
            readonly property var away: block.away
            readonly property var excluded: block.excluded
            readonly property string summary: isMixed ? modelData.summary : away ? "Away " + block.startTime + " – " + block.endTime + "  ·  Click to say what you did" : excluded ? Entries.excludedText(excluded) : block.startTime + " – " + block.endTime + "   " + block.name + "   " + Format.duration(block.durationSeconds)
            x: Math.min(root.width - root.thinnest, root.edge(modelData.start))
            width: Math.max(root.thinnest, root.edge(modelData.end) - x - (modelData.end - modelData.start > 4 * root.pixel ? 1 : 0))
            visible: root.isInView(modelData)
            height: root.barHeight
            readonly property color tint: isPlain ? block.color ?? Theme.clear : Theme.clear
            readonly property color ink: isPlain ? Theme.inkOn(tint) : Theme.muted
            focusPolicy: activeFocus || index === root.tabStop ? Qt.TabFocus : Qt.NoFocus
            readonly property bool isDimmed: root.marked.length > 0
            readonly property bool isPlain: !excluded && !away && !isMixed
            Accessible.name: summary
            onClicked: isMixed ? root.opened(modelData.start, modelData.end) : away ? Session.breakRequested(away) : root.picked(root.clock(Math.max(modelData.start, Math.min(modelData.end - 1 / 3600, visualFocus ? modelData.end - 1 / 60 : root.hourAt(x + pressX)))))
            onDoubleClicked: root.reset()
            Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Left || event.key === Qt.Key_Right
            Keys.onLeftPressed: root.move(-1)
            Keys.onRightPressed: root.move(1)
            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
            background: Rectangle {
                radius: Math.min(Theme.innerRadius, width / 2)
                color: span.isPlain ? Theme.card : span.hovered ? Theme.secondary : Theme.raised
                border.width: span.away ? Theme.line : 0
                border.color: Theme.strongBorder
                Rectangle {
                    visible: span.isPlain
                    anchors.fill: parent
                    anchors.margins: parent.border.width
                    radius: parent.radius
                    color: span.hovered ? Qt.tint(span.tint, Theme.fade(span.ink, 0.12)) : span.tint
                    opacity: span.isDimmed ? 0.5 : 1
                }
                Repeater {
                    model: span.isMixed ? 4 : 0
                    Rectangle {
                        required property int index
                        y: Math.round((index + 0.5) * parent.height / 4 - height / 2)
                        width: parent.width
                        height: Theme.ring
                        color: Theme.muted
                        opacity: span.isDimmed ? 0.5 : 1
                    }
                }
                Rectangle {
                    visible: !!span.excluded
                    y: Math.round(parent.height / 2) - 1
                    width: parent.width
                    height: Theme.ring
                    color: Theme.strongBorder
                }
                Loader {
                    active: span.width >= 44 && !span.excluded && !span.isMixed && !span.isDimmed
                    x: 8
                    width: parent.width - 14
                    anchors.verticalCenter: parent.verticalCenter
                    sourceComponent: Column {
                        visible: nameLabel.implicitWidth <= width
                        spacing: 0
                        Label {
                            id: nameLabel
                            width: parent.width
                            text: span.block.name
                            color: span.ink
                            font.pixelSize: Theme.small
                            font.weight: Theme.strong
                        }
                        Label {
                            visible: root.barHeight >= 52
                            width: parent.width
                            text: Format.duration(span.block.durationSeconds)
                            color: span.ink
                            font.pixelSize: Theme.small
                        }
                    }
                }
                Outline {
                    visible: span.visualFocus
                }
            }
            Hint {
                visible: span.hovered || span.visualFocus
                delay: Theme.markHintDelay
                text: span.summary
            }
        }
    }
    Repeater {
        model: root.points
        T.AbstractButton {
            id: point
            required property var modelData
            readonly property real hour: root.hourOf(modelData.from)
            visible: hour >= root.from && hour <= root.to
            x: root.edge(hour) - width / 2
            width: Theme.smallHeight
            height: root.barHeight
            focusPolicy: Qt.NoFocus
            Accessible.name: tip.text
            onClicked: root.picked(root.clock(hour))
            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
            Rectangle {
                anchors.centerIn: parent
                width: Theme.dot
                height: Theme.dot
                radius: Theme.dot / 2
                color: point.hovered ? Theme.text : Theme.muted
                border.color: Theme.raised
            }
            Hint {
                id: tip
                visible: point.hovered
                delay: Theme.markHintDelay
                text: Format.timeOf(point.modelData.from) + "   " + Session.nameOf(point.modelData) + "\nOne action, time not measured"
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
            readonly property real room: root.edge(span.end) - x
            width: Math.max(root.thinnest, room)
            height: root.barHeight
            radius: Math.min(Theme.innerRadius, width / 2)
            color: room < (root.isChosen ? root.thinnest : 7) ? Theme.text : modelData.away || modelData.excluded ? Theme.clear : root.tintOf(modelData)
            Outline {
                visible: !root.isChosen
            }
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
        radius: Math.min(Theme.innerRadius, width / 2)
        color: width < 7 ? Theme.text : Theme.clear
        Outline {}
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
                root.choose(Math.min(from, to), Math.max(from, to))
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
        radius: Theme.innerRadius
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
        x: root.at(root.now) - Theme.line
        y: -Theme.tight
        width: Theme.ring + 2 * Theme.line
        height: root.barHeight + 2 * Theme.tight
        color: Theme.accent
        border.color: Theme.card
    }
    ScrollThumb {
        orientation: Qt.Horizontal
        y: root.barHeight
        width: parent.width
        height: Theme.snug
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
            width: Theme.line
            height: root.barHeight
            color: Theme.fade(Theme.text, 0.6)
        }
        Rectangle {
            x: Math.max(-parent.x, Math.min(root.width - parent.x - width, -width / 2))
            y: root.barHeight + Theme.tight
            width: time.width + 2 * Theme.tight
            height: Theme.icon + Theme.tight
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

    /** Seen on a block of any color, because a line of the card is on each side of it. */
    component Outline: Rectangle {
        anchors.fill: parent
        radius: parent.radius
        color: Theme.clear
        border.width: Theme.ring + 2 * Theme.line
        border.color: Theme.card
        Rectangle {
            anchors.fill: parent
            anchors.margins: Theme.line
            radius: Math.max(0, parent.radius - Theme.line)
            color: Theme.clear
            border.width: Theme.ring
            border.color: Theme.text
        }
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
