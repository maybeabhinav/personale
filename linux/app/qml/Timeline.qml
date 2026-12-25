import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Item {
    id: root
    /** One row with a name and a sum for each lane, or all lanes in one strip without names. */
    property bool isLanes: false
    /** Each has { name, color, seconds, blocks }. A block has { from, to, startTime, endTime, durationSeconds, owner, name, color }, in the order of time. */
    property var lanes: []
    /** The row of an entry, or -1 for all rows. */
    property var laneOf: () => 0
    /** Moments without a length. */
    property var points: []
    property var marked: []
    readonly property var untouched: [].concat(...lanes.map((lane, at) => [].concat(...lane.blocks.map(block => (block.untouched ?? []).map(part => Object.assign({
                    lane: at
                }, spanOf(part.from, part.to)))))))
    /** One range has the outline: the chosen one, or the longest of the marked ones. The others keep their color and have a line at their lower edge. */
    property bool isChosen: false
    property int barHeight: 44
    /** More rows than this height scroll below the axis. */
    property real mostHeight: Infinity
    /** The color of a marked range. */
    property var tintOf: () => Theme.strongBorder
    property bool isToday: false
    property int current: 0
    signal picked(string instant)
    /** A stretch with more visits than its width can show. It is never one thing to edit. */
    signal opened(real from, real to)
    signal lanePicked(var lane)
    /** The first name of the row whose work a list shows. */
    property var pickedLane
    /** Who has time on this day, for the line below a strip. Each has { name, color, seconds }. */
    property var owners: []
    property bool draggable: false
    signal dragged(real from, real to)

    /** The hours on screen after a zoom. 0 is the whole day. */
    property real shownHours: 0
    property real origin: 0
    property real chosenStart: -1
    property real chosenEnd: -1
    property int chosenLane: -1
    /** All hours of the day, or only those with time. */
    property bool isWhole: false
    readonly property bool isFitted: !isWhole && !isZoomed
    /** The day of the blocks and their places in it, in one step. An hour is the time since the start of the day, so the hour that comes twice in autumn has two places. */
    readonly property var day: {
        const first = lanes.find(lane => lane.blocks.length > 0)?.blocks[0]
        const date = first ? Session.dayOf(first.from) : Session.date
        const begin = Session.startOf(date).getTime()
        const hourOf = instant => (Date.parse(instant) - begin) / 3600000
        return {
            begin: begin,
            hours: Math.round(hourOf(Session.startOf(Format.addDays(date, 1)).toISOString())),
            spans: !isPlaced ? [] : lanes.map(lane => lane.blocks.map(block => ({
                            block: block,
                            start: hourOf(block.from),
                            end: hourOf(block.to)
                        })))
        }
    }
    readonly property real dayBegin: day.begin
    readonly property real dayHours: day.hours
    readonly property var spans: day.spans
    readonly property int nameWidth: isLanes ? Theme.sized(148) : 0
    readonly property int plotLeft: isLanes ? nameWidth + Theme.gap : 0
    readonly property real plotWidth: Math.max(1, width - plotLeft - (isLanes ? Theme.figureWidth + Theme.snug : 0))
    readonly property int laneHeight: isLanes ? Theme.smallHeight : barHeight
    readonly property int pitch: laneHeight + (isLanes ? Theme.tight : 0)
    readonly property int barsHeight: pitch * Math.max(1, lanes.length) - (pitch - laneHeight)
    readonly property int barsTop: isLanes ? Theme.loose : 0
    /** In pixels: several narrower visits in a row are one mark. */
    readonly property int thinnest: 2
    readonly property real pixel: (glide.running ? wantedHours : hours) / plotWidth
    /** The first layout goes through several widths. The blocks are made once, for the last one, and still in the first frame. */
    property bool isPlaced: false
    Connections {
        target: root.Window.window
        enabled: !root.isPlaced
        function onAfterAnimating() {
            root.isPlaced = true
        }
    }
    readonly property var pieces: [].concat(...spans.map((spans, lane) => piecesOf(spans, lane))).sort((a, b) => a.start - b.start || a.lane - b.lane)
    readonly property real now: isToday ? Math.floor((Session.clock.getTime() - Session.startOf(Session.today).getTime()) / 60000) / 60 : 0
    readonly property var pointHours: points.map(point => hourOf(point.from))
    readonly property var active: {
        const all = [].concat(...spans)
        const starts = [...all.map(span => span.start), ...pointHours]
        const ends = [...all.map(span => span.end), ...pointHours]
        return fitted(starts.length ? Math.min(...starts) : isToday ? now : (33 - Settings.dayStartHour) % 24, Math.max(...ends), now)
    }
    /** The hours with time. Now belongs to them until an hour after the last entry. */
    function fitted(first, last, now) {
        const start = Math.floor(4 * first) / 4
        return {
            start: Math.max(0, Math.min(dayHours - 1, start)),
            end: Math.min(dayHours, Math.max(start + 1, now - last > 1 ? last + 0.5 : Math.ceil(2 * Math.max(now, last)) / 2))
        }
    }
    readonly property real first: isWhole ? 0 : active.start
    readonly property real last: isWhole ? dayHours : active.end
    readonly property bool isZoomed: shownHours > 0 && shownHours < last - first
    readonly property real hours: isZoomed ? shownHours : last - first
    readonly property real from: isZoomed ? within(origin) : first
    readonly property real to: from + hours
    readonly property real step: [1 / 12, 1 / 4, 1 / 2, 1, 2, 4].find(step => step / hours * plotWidth >= Theme.sized(56)) ?? 4
    readonly property var ticks: {
        if (!isPlaced)
            return []
        const first = Math.ceil(from / step - 0.001)
        return Array.from({
            length: Math.floor(to / step + 0.001) - first + 1
        }, (_, at) => (first + at) * step)
    }
    readonly property var markedSpans: marked.map(item => Object.assign({
            lane: laneOf(item)
        }, spanOf(item.from, item.to)))
    readonly property var outlined: isChosen ? {
        start: chosenStart,
        end: chosenEnd,
        lane: chosenLane
    } : markedSpans.reduce((longest, span) => longest && longest.end - longest.start >= span.end - span.start ? longest : span, null)
    readonly property int tabStop: {
        const at = Math.min(current, pieces.length - 1)
        return at >= 0 && isInView(pieces[at]) ? at : pieces.findIndex(isInView)
    }

    implicitHeight: Theme.loose + Math.min(mostHeight, barsHeight) + (legend.visible ? legend.height + Theme.snug : 0)
    onChosenStartChanged: Qt.callLater(showChosen)

    function hourOf(instant) {
        return (Date.parse(instant) - dayBegin) / 3600000
    }
    function instantOf(hour) {
        return new Date(dayBegin + Math.round(hour * 3600) * 1000)
    }
    function spanOf(from, to) {
        return {
            start: hourOf(from),
            end: hourOf(to)
        }
    }
    /** Several visits in a row that are too narrow to show. One alone or a wider block keeps its place and its color. */
    function crowdedRuns(spans) {
        const least = thinnest * pixel
        const runs = []
        let run = []
        for (const span of spans) {
            if (span.end - span.start >= least) {
                run = []
                continue
            }
            if (run.length && span.start - run[run.length - 1].end < least)
                run.push(span)
            else
                run = [span]
            if (run.length === 2)
                runs.push(run)
        }
        return runs
    }

    /** What is drawn in a lane: one mark for each crowded run, and the other blocks. */
    function piecesOf(spans, lane) {
        const runs = crowdedRuns(spans)
        const crowded = new Set([].concat(...runs))
        return [...runs.map(run => {
                const isMixed = run.some(span => span.block.owner !== run[0].block.owner)
                return {
                    start: run[0].start,
                    end: run[run.length - 1].end,
                    lane: lane,
                    isCrowded: true,
                    isMixed: isMixed,
                    color: isMixed ? Theme.muted : run[0].block.color ?? Theme.muted,
                    summary: crowdedText(run, isMixed)
                }
            }), ...spans.filter(span => !crowded.has(span)).map(span => ({
                        start: span.start,
                        end: Math.max(span.end, span.start + pixel),
                        lane: lane,
                        block: span.block
                    }))]
    }

    function crowdedText(run, isMixed) {
        const sums = {}
        for (const {
            block
        } of run)
            sums[block.name] = (sums[block.name] ?? 0) + block.durationSeconds
        return [timeAt(run[0].start) + " – " + timeAt(run[run.length - 1].end) + "   " + (isMixed ? "Mixed, " : "") + Format.plural(run.length, "visit", "visits"), ...Object.entries(sums).sort((a, b) => b[1] - a[1]).map(([name, seconds]) => name + "  " + Format.duration(seconds)), "Click to see its parts"].join("\n")
    }

    function at(hour) {
        return plotLeft + (hour - from) / hours * plotWidth
    }
    function lengthOf(from, to) {
        return Format.duration(Math.round((to - from) * 60) * 60)
    }
    function edge(hour) {
        return Math.max(plotLeft, Math.min(plotLeft + plotWidth, at(hour)))
    }
    function isInView(span) {
        return span.end > from && span.start < to
    }
    function shareAt(x) {
        return Math.max(0, Math.min(plotWidth, x - plotLeft)) / plotWidth
    }
    function hourAt(x) {
        return from + shareAt(x) * hours
    }
    function snapped(x) {
        const parts = isZoomed ? 60 : 12
        return Math.round(hourAt(x) * parts) / parts
    }
    function timeAt(hour) {
        return Format.timeOf(instantOf(hour))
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
    function showLane(lane) {
        if (lane >= 0)
            bars.contentY = Math.max(0, Math.min(bars.contentHeight - bars.height, Math.max(lane * pitch + laneHeight - bars.height, Math.min(lane * pitch, bars.contentY))))
    }
    function showChosen() {
        if (chosenStart < 0)
            return
        reveal({
            start: chosenStart,
            end: chosenEnd
        })
        showLane(chosenLane)
    }
    function clear() {
        glide.stop()
        shownHours = 0
        isWhole = false
    }
    /** From a zoom or the whole day back to the active hours, and from there to the whole day. */
    function toggleWhole() {
        if (isZoomed || glide.running)
            glideTo(last - first, first)
        else
            isWhole = !isWhole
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
        origin = within(hour - shareAt(x) * hours)
    }
    /** The hour itself if something is there, or else the closest one with something. */
    function nearestTime(hour) {
        const distance = piece => Math.max(piece.start - hour, hour - piece.end, 0)
        const near = [...pieces].sort((a, b) => distance(a) - distance(b))[0]
        return near ? Math.max(near.start, Math.min(near.end, hour)) : hour
    }
    /** Zooms around the focused block, the selected row, the pointer or the middle. */
    function zoomStep(factor) {
        if (factor < 1 && isFitted) {
            isWhole = true
            return
        }
        const focused = pieces.find((span, index) => (blocks.itemAt(index) as T.AbstractButton)?.visualFocus)
        const span = focused ?? (chosenStart >= 0 ? {
                start: chosenStart,
                end: chosenEnd
            } : null)
        if (span)
            zoom(factor, (span.start + span.end) / 2, 0.5)
        else {
            const x = pointer.hovered ? pointer.point.position.x : plotLeft + plotWidth / 2
            zoom(factor, pointer.hovered ? hourAt(x) : nearestTime(hourAt(x)), shareAt(x))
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
        showLane(pieces[next].lane)
        blocks.itemAt(next).forceActiveFocus(Qt.TabFocusReason)
        current = next
    }

    Repeater {
        model: root.ticks.length
        Label {
            required property int index
            visible: !laterNow.visible || x + width < laterNow.x
            x: Math.max(root.plotLeft, Math.min(root.plotLeft + root.plotWidth - width, root.at(root.ticks[index] ?? 0) - width / 2))
            y: root.isLanes ? 0 : root.barHeight + Theme.snug
            text: root.timeAt(root.ticks[index] ?? 0)
            color: Theme.muted
            font.pixelSize: Theme.small
        }
    }
    Row {
        id: laterNow
        visible: root.isFitted && root.now > root.last
        x: root.plotLeft + root.plotWidth - width
        y: root.isLanes ? 0 : root.barHeight + Theme.snug
        Label {
            text: "now " + root.timeAt(root.now)
            color: Theme.accent
            font.pixelSize: Theme.small
        }
        Icon {
            anchors.verticalCenter: parent.verticalCenter
            name: "chevron-right"
            size: Theme.smallIcon
            color: Theme.accent
        }
    }
    Label {
        visible: root.isLanes
        x: root.width - width
        text: "Day total"
        color: Theme.muted
        font.pixelSize: Theme.small
    }
    Flickable {
        id: bars
        y: root.barsTop
        width: root.width + Theme.gap
        height: Math.min(root.mostHeight, root.barsHeight)
        contentHeight: root.barsHeight
        interactive: false
        clip: contentHeight > height
        T.ScrollBar.vertical: ScrollThumb {}
        onContentHeightChanged: contentY = Math.max(0, Math.min(contentHeight - height, contentY))

        Repeater {
            id: names
            model: root.isLanes ? root.lanes.length : 1
            Item {
                id: lane
                required property int index
                readonly property var entry: root.isLanes ? root.lanes[index] ?? null : null
                y: index * root.pitch
                width: root.width
                height: root.laneHeight
                T.AbstractButton {
                    id: name
                    visible: root.isLanes
                    x: -Theme.snug
                    width: root.nameWidth + Theme.snug
                    height: parent.height
                    checked: lane.entry?.names[0] === root.pickedLane && root.pickedLane !== undefined
                    leftPadding: Theme.snug
                    rightPadding: Theme.tight
                    focusPolicy: activeFocus || lane.index === 0 ? Qt.TabFocus : Qt.NoFocus
                    Accessible.name: lane.entry ? lane.entry.name + (lane.entry.seconds ? ", " + Format.duration(lane.entry.seconds) : "") : ""
                    function move(step) {
                        const next = Math.max(0, Math.min(root.lanes.length - 1, lane.index + step))
                        root.showLane(next)
                        names.itemAt(next).button.forceActiveFocus(Qt.TabFocusReason)
                    }
                    Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Up || event.key === Qt.Key_Down
                    Keys.onUpPressed: move(-1)
                    Keys.onDownPressed: move(1)
                    onClicked: root.lanePicked(lane.entry)
                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                    }
                    background: RowFill {
                        control: name
                    }
                    contentItem: RowLayout {
                        spacing: Theme.snug
                        Swatch {
                            hollow: !lane.entry?.color
                            tint: lane.entry?.color ?? Theme.strongBorder
                            isSplit: !!lane.entry?.isSplit
                        }
                        Label {
                            id: nameLabel
                            Layout.fillWidth: true
                            text: lane.entry?.name ?? ""
                        }
                    }
                    Hint {
                        visible: (name.hovered || name.visualFocus) && text !== ""
                        text: [nameLabel.truncated ? lane.entry.name : "", lane.entry?.hint ?? ""].filter(part => part).join("\n")
                    }
                }
                readonly property alias button: name
                Rectangle {
                    x: root.plotLeft
                    width: root.plotWidth
                    height: parent.height
                    visible: !root.isLanes || lane.entry?.names.length > 0
                    radius: Theme.innerRadius
                    color: Theme.raised
                }
                Label {
                    visible: root.isLanes && lane.entry?.names.length > 0
                    width: root.width
                    height: parent.height
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    text: lane.entry?.seconds ? Format.duration(lane.entry.seconds) : "–"
                    color: Theme.soft
                }
            }
        }
        Repeater {
            model: root.ticks.length
            Line {
                required property int index
                x: root.at(root.ticks[index] ?? 0)
                visible: x > root.plotLeft && x < root.plotLeft + root.plotWidth
                height: root.barsHeight
            }
        }
        Repeater {
            id: blocks
            model: Rows {
                keys: ["lane", "start"]
                items: root.pieces
            }
            T.AbstractButton {
                id: span
                required property var modelData
                required property int index
                readonly property var block: modelData.block ?? {}
                readonly property bool isCrowded: !!modelData.isCrowded
                readonly property var away: block.away
                readonly property var excluded: block.excluded
                readonly property bool isPlain: !excluded && !away && !isCrowded
                readonly property bool isDimmed: root.marked.length > 0
                readonly property string summary: isCrowded ? modelData.summary : away ? "Away " + block.startTime + " – " + block.endTime + "  ·  Click to say what you did" : excluded ? Entries.excludedText(excluded) : block.startTime + " – " + block.endTime + "   " + block.name + "   " + Format.duration(block.durationSeconds) + (block.untouched?.length ? "\nNo input " + Entries.partsText(block.untouched) : "")
                readonly property color tint: isPlain ? block.color ?? Theme.clear : Theme.clear
                readonly property color ink: isPlain ? Theme.inkOn(tint) : Theme.muted
                x: Math.min(root.plotLeft + root.plotWidth - root.thinnest, root.edge(modelData.start))
                y: modelData.lane * root.pitch
                width: Math.max(root.thinnest, root.edge(modelData.end) - x - (modelData.end - modelData.start > 4 * root.pixel ? 1 : 0))
                height: root.laneHeight
                visible: root.isInView(modelData)
                focusPolicy: activeFocus || index === root.tabStop ? Qt.TabFocus : Qt.NoFocus
                Accessible.name: summary
                onClicked: isCrowded ? root.opened(modelData.start, modelData.end) : away ? Session.breakRequested(away) : root.picked(root.instantOf(Math.max(modelData.start, Math.min(modelData.end - 1 / 3600, visualFocus ? modelData.end - 1 / 60 : root.hourAt(x + pressX)))).toISOString())
                onDoubleClicked: root.toggleWhole()
                Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Left || event.key === Qt.Key_Right
                Keys.onLeftPressed: root.move(-1)
                Keys.onRightPressed: root.move(1)
                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                }
                background: Rectangle {
                    radius: Math.min(Theme.innerRadius, width / 2)
                    color: !span.isPlain ? (span.hovered ? Theme.secondary : Theme.raised) : span.hovered ? Qt.tint(span.tint, Theme.fade(span.ink, 0.12)) : span.isDimmed ? Theme.dimmed(span.tint) : span.tint
                    border.width: span.away ? Theme.line : 0
                    border.color: Theme.strongBorder
                    Loader {
                        anchors.fill: parent
                        active: !span.isPlain && !span.away || span.visualFocus || !!span.block.isSplit || !root.isLanes && span.width >= 44
                        sourceComponent: Item {
                            Pattern {
                                anchors.topMargin: Math.round(parent.height / 4)
                                anchors.bottomMargin: anchors.topMargin
                                name: span.isCrowded ? "visits" : ""
                                size: 4
                                color: span.isDimmed ? Theme.dimmed(span.modelData.color ?? Theme.muted) : span.modelData.color ?? Theme.muted
                            }
                            Split {
                                visible: !!span.excluded || span.isPlain && !!span.block.isSplit
                                color: span.excluded ? Theme.strongBorder : Theme.card
                            }
                            Label {
                                visible: !root.isLanes && span.width >= 44 && span.isPlain && !span.isDimmed && !span.block.untouched?.length && implicitWidth <= width
                                x: Theme.snug
                                width: parent.width - 2 * Theme.snug
                                anchors.verticalCenter: parent.verticalCenter
                                text: span.block.name ?? ""
                                color: span.ink
                                font.pixelSize: Theme.small
                                font.weight: Theme.strong
                            }
                            Outline {
                                visible: span.visualFocus
                                radius: Math.min(Theme.innerRadius, width / 2)
                            }
                        }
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
                y: Math.max(0, root.laneOf(modelData)) * root.pitch
                width: Theme.smallHeight
                height: root.laneHeight
                focusPolicy: Qt.NoFocus
                Accessible.name: tip.text
                onClicked: root.picked(modelData.from)
                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                }
                Rectangle {
                    x: (parent.width - width) / 2
                    y: root.isLanes ? (parent.height - height) / 2 : parent.height - height - Theme.ring
                    width: Theme.dot + 2 * Theme.line
                    height: width
                    radius: width / 2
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
            Mark {
                required property var modelData
                required property int index
                span: root.markedSpans[index]
                color: modelData.away || modelData.excluded || modelData.untouched ? Theme.clear : root.tintOf(modelData)
                Rectangle {
                    visible: parent.color.a > 0
                    y: parent.height - height
                    width: parent.width
                    height: Theme.ring
                    color: Theme.inkOn(parent.color)
                }
            }
        }
        Repeater {
            model: root.untouched
            Mark {
                required property var modelData
                span: modelData
                isShown: room >= Theme.tight
                Pattern {
                    name: "hatch"
                    opacity: 0.6
                    size: Theme.dot
                    color: Theme.raised
                }
            }
        }
        Mark {
            span: root.outlined
            isShown: !!span && span.start >= 0
            Outline {}
        }
        Rectangle {
            visible: root.isToday && root.now >= root.from && root.now <= root.to
            x: root.at(root.now) - Theme.line
            width: Theme.ring + 2 * Theme.line
            height: root.barsHeight
            color: Theme.accent
            border.color: Theme.card
        }
        Rectangle {
            visible: drag.active
            x: root.edge(Math.min(drag.from, drag.to))
            width: root.edge(Math.max(drag.from, drag.to)) - x
            height: root.barsHeight
            radius: Theme.innerRadius
            color: Theme.fade(Theme.text, 0.25)
            border.color: Theme.text
            Hint {
                visible: drag.active
                delay: 0
                text: root.timeAt(Math.min(drag.from, drag.to)) + " – " + root.timeAt(Math.max(drag.from, drag.to)) + "   " + root.lengthOf(Math.min(drag.from, drag.to), Math.max(drag.from, drag.to))
            }
        }
        Line {
            visible: readout.visible
            x: readout.x
            height: root.barsHeight
            color: Theme.fade(Theme.text, 0.6)
        }
        HoverHandler {
            id: pointer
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
        TapHandler {
            enabled: root.draggable
            onDoubleTapped: root.toggleWhole()
        }
    }
    ScrollThumb {
        orientation: Qt.Horizontal
        x: root.plotLeft
        y: root.isLanes ? root.height : root.barHeight
        width: root.plotWidth
        height: Theme.gap
        size: root.hours / (root.last - root.first)
        position: (root.from - root.first) / (root.last - root.first)
        onPositionChanged: if (pressed)
            root.origin = root.first + position * (root.last - root.first)
    }
    Item {
        id: readout
        readonly property real hour: drag.active ? drag.to : root.hourAt(pointer.point.position.x)
        visible: root.draggable && (pointer.hovered && pointer.point.position.x >= root.plotLeft && pointer.point.position.x <= root.plotLeft + root.plotWidth || drag.active)
        x: root.edge(hour)
        Rectangle {
            x: Math.max(root.plotLeft - parent.x, Math.min(root.plotLeft + root.plotWidth - parent.x - width, -width / 2))
            y: root.isLanes ? -Theme.tight : root.barHeight + Theme.tight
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
    Legend {
        id: legend
        visible: !root.isLanes && entries.length > 0
        y: root.barHeight + Theme.loose + Theme.snug
        width: root.width
        entries: root.owners.filter(owner => owner.seconds > 0)
    }

    component Mark: Rectangle {
        id: mark
        property var span
        readonly property int lane: span?.lane ?? -1
        property bool isShown: true
        readonly property real room: root.edge(span?.end ?? 0) - x
        visible: isShown && !!span && root.isInView(span)
        x: Math.min(root.plotLeft + root.plotWidth - root.thinnest, root.edge(span?.start ?? 0))
        y: Math.max(0, lane) * root.pitch
        width: Math.max(root.thinnest, room)
        height: lane < 0 ? root.barsHeight : root.laneHeight
        radius: Math.min(Theme.innerRadius, width / 2)
        color: Theme.clear
    }
    component Pattern: Icon {
        anchors.fill: parent
        fillMode: Image.Tile
        horizontalAlignment: Image.AlignLeft
        verticalAlignment: Image.AlignTop
    }
    /** Around a block and never on it, with a line of the card on each side. */
    component Outline: Rectangle {
        anchors.fill: parent
        anchors.margins: -border.width
        radius: parent.radius + border.width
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
            else if (root.isZoomed)
                root.pan(-distance / 120 * root.hours * 0.15)
            else if (orientation === Qt.Vertical)
                bars.contentY = Math.max(0, Math.min(bars.contentHeight - bars.height, bars.contentY - distance / 120 * 2 * root.pitch))
        }
    }
    Wheel {}
    Wheel {
        orientation: Qt.Horizontal
    }
}
