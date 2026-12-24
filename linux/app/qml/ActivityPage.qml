import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Item {
    id: root
    property string pane: "log"
    property string selected
    readonly property bool wide: width > 900
    readonly property bool isTight: width <= 620
    /** The log comes first in a low window. */
    readonly property bool isLow: height < 440
    readonly property bool hasZoomButtons: width >= Theme.sized(400)
    readonly property var sessions: sessionsQuery.data ?? []
    readonly property var session: sessions.find(session => session.startTime === selected)
    readonly property var reviews: reviewsQuery.data ?? []
    readonly property var review: session ? reviewOf(session) : undefined
    readonly property bool filtering: filter.text !== ""
    readonly property var recorded: Given.onLog(logQuery.data ?? [], logQuery.revision)
    readonly property var entries: joined(recorded)
    readonly property var searchable: filtering ? entries.map(entry => ({
                entry: entry,
                text: [entry.away ? "Away" : entry.excluded ? "Excluded" : Session.appName(entry), entry.app, entry.detail, entry.folder, Session.label(entry.client)].join(" ").toLowerCase()
            })) : null
    /** The entries between two moments, cut at both. */
    function entriesIn(session, entries) {
        const [start, end] = [Date.parse(session.startedAt), Date.parse(session.endedAt)]
        return entries.filter(entry => Date.parse(entry.to) > start && Date.parse(entry.from) < end).map(entry => Given.part(entry, start, end))
    }
    /** With clients on the page a color is a client, also for a session. */
    function sharesOf(session) {
        return timeline.byClient && session ? timeline.ownersOf(entriesIn(session, recorded)) : null
    }
    readonly property var log: {
        if (!searchable && !session && !onlyOpen && !lane)
            return grouped(entries).reverse()
        const words = filter.text.trim().toLowerCase().split(/\s+/)
        const named = searchable ? searchable.filter(row => words.every(word => row.text.includes(word))).map(row => row.entry) : entries
        const found = named.filter(entry => !(onlyOpen && (entry.away || entry.excluded || entry.point || entry.client)) && !(lane && !lane.names.includes(timeline.keyOf(entry))))
        return (session ? entriesIn(session, found) : found).reverse()
    }
    property bool onlyOpen: false
    /** The row of the timeline whose time the log shows. */
    property var lane: null
    readonly property var list: logCard.visible ? logList : null
    readonly property var row: list?.currentItem?.modelData ?? null
    readonly property bool isBlank: !logQuery.ready
    readonly property string problem: logQuery.error || sessionsQuery.error || reviewsQuery.error

    readonly property alias bar: assignBar
    readonly property real dockHeight: assignBar.isShown ? assignBar.height + Theme.pad + margin : 0
    readonly property real openSeconds: recorded.filter(entry => !entry.away && !entry.excluded && !entry.point && !entry.client).reduce((sum, entry) => sum + entry.seconds, 0)

    onVisibleChanged: logList.marks.clear()

    function step(direction) {
        Session.stepDate(direction, 1)
    }
    function back() {
        if (filter.text)
            filter.text = ""
        else if (onlyOpen || lane)
            showLane(null)
        else if (selected)
            selected = ""
        else
            logList.leave()
    }
    function zoom(factor) {
        timeline.zoomStep(factor)
    }
    function toggleWhole() {
        timeline.toggleWhole()
    }

    function occurrencesOf(row) {
        if (!row || row.away || row.excluded || row.point || row.group)
            return row?.entries ?? (row ? [row] : [])
        const title = Session.title(row)
        return recorded.filter(entry => !entry.away && !entry.excluded && !entry.point && entry.app === row.app && entry.domain === row.domain && entry.folder === row.folder && Session.title(entry) === title)
    }

    function joined(entries) {
        const rows = []
        for (const entry of entries) {
            const last = rows[rows.length - 1]
            const isSame = last && !last.away && !entry.away && !last.point && !entry.point && !last.excluded && !entry.excluded && last.client === entry.client && last.project === entry.project && last.app === entry.app && last.breakId === entry.breakId && last.bundleId === entry.bundleId && last.domain === entry.domain && last.assigned === entry.assigned && Session.isBilled(last) === Session.isBilled(entry) && last.folder === entry.folder && last.threadId === entry.threadId && Session.title(last) === Session.title(entry) && Date.parse(entry.from) - Date.parse(last.to) < 60000
            if (isSame)
                rows[rows.length - 1] = Object.assign({}, last, {
                    to: entry.to,
                    seconds: last.seconds + entry.seconds,
                    noInput: [...(last.noInput ?? []), ...(entry.noInput ?? [])]
                })
            else
                rows.push(entry)
        }
        return rows
    }

    property var opened: ({})

    function grouped(entries) {
        const rows = []
        let run = []
        const flush = () => {
            const key = run[0]?.from
            if (run.length < 4 || opened[key])
                rows.push(...run)
            else
                rows.push({
                    group: key,
                    count: run.length,
                    entries: run,
                    noInput: [].concat(...run.map(entry => entry.noInput ?? [])),
                    away: false,
                    time: run[0].time,
                    from: key,
                    to: run[run.length - 1].to,
                    seconds: run.reduce((sum, entry) => sum + entry.seconds, 0),
                    app: "",
                    detail: "",
                    clients: [...new Set(run.map(entry => entry.client ?? ""))].sort().reverse(),
                    names: [...new Set(run.map(entry => Session.appName(entry)))].join(", ")
                })
            run = []
        }
        for (const entry of entries) {
            if (!entry.away && !entry.excluded && !entry.point && !entry.breakId && entry.seconds < 60)
                run.push(entry)
            else {
                flush()
                rows.push(entry)
            }
        }
        flush()
        return rows
    }

    function assignRange(from, to) {
        const day = Format.parse(Session.date)
        const moment = hour => new Date(day.getFullYear(), day.getMonth(), day.getDate(), Settings.dayStartHour, Math.round(hour * 60)).toISOString()
        const [start, end] = [moment(from), moment(to)]
        const inside = recorded.filter(entry => !entry.away && !entry.excluded && !entry.point && Date.parse(entry.to) > Date.parse(start) && Date.parse(entry.from) < Date.parse(end))
        if (inside.length === 0)
            Session.rangeAdded(start, end)
        else
            Session.assignRequested({
                heading: Format.timeOf(start) + " – " + Format.timeOf(end),
                app: "",
                detail: "",
                from: start,
                to: end,
                once: true
            })
    }

    function openGroup(key) {
        logList.chosen = logList.keyOf(log.find(entry => entry.group === key)?.entries.slice(-1)[0])
        opened = Object.assign({}, opened, {
            [key]: true
        })
    }

    function clientsOf(entryId) {
        return [...new Set(recorded.filter(entry => entry.entryId === entryId).map(entry => entry.client ?? ""))]
    }

    function reviewOf(session) {
        return reviews.find(review => review.startTime === session.startTime && review.endTime === session.endTime)
    }
    function select(start) {
        selected = selected === start ? "" : start
    }
    function editTitle() {
        detail.editTitle()
    }
    function holds(item) {
        for (let at = item; at; at = at.parent)
            if (at === panel)
                return true
        return false
    }

    function shows(row) {
        const top = row.mapToItem(logList, 0, 0).y
        return top > -1 && top + row.height < logList.height + 1
    }

    function showRow() {
        logList.positionViewAtIndex(logList.currentIndex, ListView.Contain)
    }

    function reveal(item) {
        if (!holds(item)) {
            showRow()
            return
        }
        const top = item.mapToItem(panel, 0, 0).y
        side.contentY = Math.max(0, Math.min(side.contentHeight - side.height, Math.max(top + item.height + 12 - side.height, Math.min(top - 12, side.contentY))))
    }

    function scroll(pages) {
        logList.contentY += pages * logList.height * 0.8
        logList.returnToBounds()
    }

    property string wantedTime

    function showAll() {
        pane = "log"
        selected = ""
        showLane(null)
        filter.text = ""
    }
    function showLane(wanted) {
        onlyOpen = wanted?.names[0] === "" && !onlyOpen
        lane = onlyOpen || !wanted || wanted.name === lane?.name || wanted.names[0] === "" ? null : wanted
    }

    function openSession(start) {
        showAll()
        selected = start
    }

    function goTo(time) {
        wantedTime = time
        if (logQuery.ready)
            selectWanted()
    }

    function selectWanted() {
        const offset = time => (Format.hours(time) - Settings.dayStartHour + 24) % 24
        const at = log.findIndex(entry => offset(entry.time) <= offset(wantedTime))
        wantedTime = ""
        logList.select(at < 0 ? log.length - 1 : at)
        logList.positionViewAtIndex(logList.currentIndex, ListView.Center)
    }

    onLogChanged: {
        if (wantedTime && log.length)
            Qt.callLater(selectWanted)
        if (wantedStretch && log.length)
            Qt.callLater(showWantedStretch)
    }

    property var wantedStretch: null

    function goToStretch(from, to) {
        logList.leave()
        wantedStretch = [from, to]
        if (logQuery.ready)
            showWantedStretch()
    }

    function showWantedStretch() {
        if (!wantedStretch)
            return
        const [from, to] = wantedStretch
        wantedStretch = null
        timeline.zoomTo(from, to)
        showParts(from, to)
    }

    /** Shows the visits of a stretch in the log and selects none of them. */
    function showParts(from, to) {
        showAll()
        logList.leave()
        const isInside = entry => {
            const span = timeline.spanOf(entry.from, entry.to)
            return span.end > from && span.start < to
        }
        const shown = Object.assign({}, opened)
        for (const entry of log)
            if (entry.group && isInside(entry))
                shown[entry.group] = true
        opened = shown
        logList.positionViewAtIndex(log.findIndex(isInside), ListView.Beginning)
    }

    function enterList() {
        root.forceActiveFocus()
        logList.select(0)
    }
    function search(text) {
        showAll()
        filter.text = text
    }
    function focusFilter() {
        filter.forceActiveFocus()
    }

    Query {
        id: sessionsQuery
        live: Session.date === Session.today
        path: Session.day("/api/stats/sessions")
    }
    Query {
        id: reviewsQuery
        live: Session.date === Session.today
        path: Session.day("/api/reviews")
    }
    Query {
        id: logQuery
        live: Session.date === Session.today
        path: Session.day("/api/clients/log")
    }
    Connections {
        target: Session
        function onDateChanged() {
            root.selected = ""
            logList.leave()
            logList.marks.clear()
            timeline.clear()
        }
    }

    readonly property int margin: width < 560 ? Theme.pad : Theme.loose

    ColumnLayout {
        x: Math.round((root.width - width) / 2)
        y: root.margin
        width: Math.min(root.width - 2 * root.margin, 1560)
        height: root.height - 2 * root.margin
        spacing: Theme.gap

        PageHeader {
            title: "Activity"
            detail: Format.longDate(Session.date)
            shortDetail: Qt.formatDate(Format.parse(Session.date), "ddd, d MMM")
            isTimed: true
            isNow: Session.date === Session.today
            onStepped: direction => root.step(direction)
            Segmented {
                visible: !root.wide && !root.session
                options: [
                    {
                        label: "Log",
                        value: "log"
                    },
                    {
                        label: "Sessions",
                        value: "sessions"
                    }
                ]
                value: root.pane
                onPicked: value => root.pane = value
            }
            AppButton {
                visible: root.openSeconds > 0 && !Session.hasNoRules
                keys: "R"
                text: "Review"
                hint: Format.duration(root.openSeconds) + " unassigned"
                onClicked: Session.show("review")
            }
            AppButton {
                glyph: "plus"
                text: "Add time"
                hint: "Time that no device recorded"
                hintKeys: "N"
                enabled: Api.online
                onClicked: Session.timeRequested()
            }
        }

        Card {
            visible: !root.isLow && !(root.isTight && assignBar.always)
            Layout.fillWidth: true
            opacity: root.isBlank ? 0 : 1
            enabled: !root.isBlank
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.snug
                Label {
                    Layout.fillWidth: true
                    text: Format.duration(root.recorded.filter(entry => !entry.away && !entry.excluded && !entry.point).reduce((sum, entry) => sum + entry.seconds, 0)) + (root.isTight ? "" : " recorded") + (timeline.isZoomed && !root.isTight ? "  ·  " + timeline.timeAt(timeline.from) + " – " + timeline.timeAt(timeline.to) : "")
                    font.weight: Theme.strong
                }
                WholeDayButton {
                    view: timeline
                    isTight: root.isTight
                }
                AppButton {
                    visible: root.hasZoomButtons
                    glyph: "minus"
                    hint: "Show more of the day"
                    hintKeys: "–"
                    variant: "quiet"
                    compact: true
                    enabled: !timeline.isWhole || timeline.isZoomed
                    onClicked: root.zoom(0.5)
                }
                AppButton {
                    visible: root.hasZoomButtons
                    glyph: "plus"
                    hint: "Zoom in"
                    hintKeys: "+"
                    variant: "quiet"
                    compact: true
                    enabled: timeline.hours > 1
                    onClicked: root.zoom(2)
                }
                ByClientSwitch {
                    visible: !Session.hasNoRules
                }
            }
            DayTimeline {
                id: timeline
                Layout.fillWidth: true
                mostHeight: Math.max(5 * pitch, root.height * 0.3)
                log: root.recorded
                marked: logList.marks.items.length ? logList.marks.items : root.occurrencesOf(root.row)
                readonly property var chosen: root.row ? spanOf(root.row.from, root.row.to) : root.session ? spanOf(root.session.startedAt, root.session.endedAt) : null
                chosenStart: chosen?.start ?? -1
                chosenEnd: chosen?.end ?? -1
                chosenLane: root.row ? laneOf(root.row) : -1
                isChosen: logList.marks.items.length === 0
                draggable: true
                pickedLane: root.onlyOpen ? "" : root.lane?.names[0]
                onDragged: (from, to) => root.assignRange(from, to)
                onPicked: time => root.goTo(time)
                onOpened: (from, to) => hours > 1 ? zoomTo(from, to) : root.showParts(from, to)
                onLanePicked: lane => {
                    if (!lane.isMore)
                        root.showLane(lane)
                }
                onByClientChanged: root.showLane(null)
            }
        }

        RowLayout {
            opacity: root.isBlank ? 0 : 1
            enabled: !root.isBlank
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.gap

            Card {
                id: logCard
                visible: root.wide || !root.session && root.pane === "log"
                Layout.fillWidth: true
                Layout.fillHeight: true
                title: root.session ? root.session.startTime + " – " + root.session.endTime : "Log"
                hint: root.entries.length > 0 && root.width > 480 ? Format.plural(root.log.filter(entry => !entry.excluded).length, "entry", "entries") : ""
                actions: [
                    AppButton {
                        visible: !root.session
                        text: root.lane?.name ?? "Unassigned"
                        hint: root.lane ? "Show all time" : "Show only unassigned time"
                        compact: true
                        checkable: true
                        checked: root.onlyOpen || !!root.lane
                        onClicked: root.lane ? root.showLane(null) : root.onlyOpen = !root.onlyOpen
                    },
                    Field {
                        id: filter
                        glyph: "search"
                        placeholderText: "Filter"
                        implicitWidth: Math.min(200, root.width * 0.3)
                        compact: true
                        Accessible.name: "Filter"
                        Keys.onDownPressed: root.enterList()
                        onAccepted: root.enterList()
                    }
                ]

                ListView {
                    id: logList
                    property string chosen
                    readonly property Marks marks: Marks {
                        rows: root.log
                        keyOf: logList.keyOf
                    }
                    readonly property var current: currentItem?.item
                    readonly property var markable: currentItem?.isAway || currentItem?.isExcluded || currentItem?.isPoint ? null : currentItem?.modelData ?? null
                    readonly property Item currentRow: currentItem
                    readonly property string currentGroup: currentItem?.isGroup ? currentItem.modelData.group : ""
                    readonly property var currentExcluded: currentItem?.isExcluded ? currentItem.modelData : null
                    property string place
                    function keyOf(entry) {
                        return entry ? [entry.from, entry.app, entry.entryId ?? entry.detail].join("\n") : ""
                    }
                    function select(at) {
                        currentIndex = Math.max(0, Math.min(count - 1, at))
                        chosen = keyOf(root.log[currentIndex])
                        place = root.log[currentIndex]?.from ?? ""
                    }
                    /** After an edit that removed the row, the first step goes to the row at its time. */
                    function step(count) {
                        const near = currentIndex < 0 && place ? root.log.findIndex(entry => Date.parse(entry.from) <= Date.parse(place)) : -1
                        select(near < 0 ? currentIndex + count : near)
                    }
                    function leave() {
                        chosen = ""
                        place = ""
                        currentIndex = -1
                    }
                    function reload() {
                        const isAtTop = atYBeginning
                        rows.items = root.log
                        currentIndex = chosen ? root.log.findIndex(entry => keyOf(entry) === chosen) : -1
                        if (isAtTop)
                            positionViewAtBeginning()
                    }
                    model: Rows {
                        id: rows
                        keys: ["from", "app", "detail", "group"]
                    }
                    Component.onCompleted: reload()
                    Connections {
                        target: root
                        function onLogChanged() {
                            logList.reload()
                        }
                    }
                    Layout.fillWidth: true
                    Layout.leftMargin: -Theme.snug
                    Layout.rightMargin: -Theme.snug
                    Layout.fillHeight: true
                    Layout.minimumHeight: 120
                    clip: true
                    reuseItems: true
                    activeFocusOnTab: true
                    boundsBehavior: Flickable.StopAtBounds
                    highlightMoveDuration: 0
                    T.ScrollBar.vertical: ScrollThumb {}
                    delegate: RowFill {
                        id: entry
                        required property var modelData
                        required property int index
                        readonly property bool isAway: modelData.away
                        readonly property bool isExcluded: !!modelData.excluded
                        readonly property bool isPoint: !!modelData.point
                        readonly property bool isGroup: !!modelData.group
                        readonly property bool isQuiet: isAway || isExcluded
                        readonly property string kind: isAway ? "Away" : isExcluded ? ["Excluded", modelData.detail].filter(part => part).join("  ·  ") : isGroup ? modelData.count + " short visits" : Session.nameOf(modelData)
                        readonly property string suggestion: isQuiet || isGroup || modelData.client ? "" : Rules.suggested(modelData)
                        readonly property string conflict: isQuiet || isGroup ? "" : Rules.conflictText(modelData)
                        readonly property string owner: suggestion ? suggestion + "?" : conflict || Session.fullName(modelData.client, modelData.project) || "Unassigned"
                        readonly property var item: isQuiet || isGroup || isPoint ? null : modelData
                        readonly property string why: isQuiet || isGroup ? "" : Rules.evidence(modelData) || [Session.fullName(modelData.client, modelData.project), Rules.reasonText(modelData.reason)].filter(part => part).join(", ")
                        readonly property string untouched: isQuiet ? "" : Entries.partsText(Entries.untouchedIn(modelData))
                        readonly property string place: isPoint ? "activity, time not measured" : isQuiet ? "" : isGroup ? modelData.names : [Session.appName(modelData), timeline.byClient ? "" : modelData.category || "Other", owner, root.width > 640 ? Rules.reasonText(modelData.reason) : ""].filter(part => part).join("  ·  ")
                        width: ListView.view.width
                        height: Theme.tallRowHeight
                        marked: logList.marks.has(modelData)
                        current: ListView.isCurrentItem
                        hovered: hover.hovered
                        Accessible.role: Accessible.ListItem
                        Accessible.name: [kind, times.text, isGroup ? modelData.clients.map(client => Session.label(client) || "Unassigned").join(" and ") : "", isPoint ? "" : Format.duration(modelData.seconds)].filter(text => text).join(", ")
                        HoverHandler {
                            id: hover
                        }
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            enabled: !!entry.item || entry.isExcluded
                            onTapped: {
                                logList.select(entry.index)
                                Session.menuRequested(entry.modelData)
                            }
                        }
                        TapHandler {
                            acceptedModifiers: Qt.ControlModifier
                            onTapped: {
                                logList.select(entry.index)
                                logList.marks.toggle(entry.modelData)
                            }
                        }
                        TapHandler {
                            acceptedModifiers: Qt.NoModifier
                            onTapped: {
                                logList.select(entry.index)
                                logList.forceActiveFocus()
                                assignBar.hold()
                            }
                            onDoubleTapped: assignBar.accept()
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.snug
                            anchors.rightMargin: Theme.gap
                            spacing: Theme.gap
                            Swatch {
                                hollow: entry.isQuiet || entry.isGroup || timeline.byClient && !entry.modelData.client
                                tint: hollow ? Theme.strongBorder : timeline.colorOf(timeline.ownerOf(entry.modelData))
                                isSplit: !hollow && timeline.isSplit(timeline.ownerOf(entry.modelData))
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Label {
                                    id: titleLabel
                                    Layout.fillWidth: true
                                    text: entry.kind
                                    color: entry.isQuiet ? Theme.muted : Theme.text
                                    Hint {
                                        visible: hover.hovered && (titleLabel.truncated || times.truncated || entry.why !== "")
                                        delay: Theme.hintDelay
                                        text: [titleLabel.truncated ? titleLabel.text : "", times.truncated ? times.text : "", entry.why].filter(part => part).join("\n")
                                    }
                                }
                                Label {
                                    id: times
                                    Layout.fillWidth: true
                                    text: [entry.isPoint ? Format.timeOf(entry.modelData.from) : Entries.timesOf(entry.modelData), entry.untouched ? "no input " + entry.untouched : "", entry.place].filter(part => part).join("  ·  ")
                                    color: Theme.muted
                                    font.pixelSize: Theme.small
                                }
                            }
                            AppButton {
                                visible: entry.isAway && hover.hovered && !entry.ListView.isCurrentItem
                                text: "Add work"
                                hint: "Say what you did, for example a call"
                                compact: true
                                onClicked: Session.breakRequested(entry.modelData)
                            }
                            AppButton {
                                visible: entry.isPoint && hover.hovered && !entry.ListView.isCurrentItem
                                text: "Add time"
                                hint: "Say how long it took"
                                compact: true
                                enabled: Api.online
                                onClicked: Session.pointRequested(entry.modelData)
                            }
                            AppButton {
                                visible: entry.isExcluded && hover.hovered && !entry.ListView.isCurrentItem
                                text: "Restore"
                                hint: "This time counts again"
                                compact: true
                                enabled: Api.online
                                onClicked: Entries.restoreTime(entry.modelData)
                            }
                            Row {
                                visible: entry.isGroup
                                spacing: Theme.tight
                                Repeater {
                                    model: entry.modelData.clients ?? []
                                    Swatch {
                                        required property string modelData
                                        tint: modelData ? Session.clientColor(modelData) : Theme.strongBorder
                                        isSplit: Session.sharesColor(modelData)
                                    }
                                }
                            }
                            Label {
                                Layout.preferredWidth: Theme.sized(56)
                                horizontalAlignment: Text.AlignRight
                                text: entry.isPoint ? "–" : Format.duration(entry.modelData.seconds)
                                color: Theme.soft
                            }
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        visible: logList.activeFocus && logList.count > 0 && logList.currentIndex < 0
                        radius: Theme.controlRadius
                        color: Theme.clear
                        border.width: Theme.ring
                        border.color: Theme.primaryText
                    }
                    EmptyState {
                        anchors.centerIn: parent
                        visible: logQuery.ready && logList.count === 0
                        glyph: root.onlyOpen ? "circle-check" : filter.text ? "search" : "calendar"
                        width: parent.width
                        readonly property bool isPast: Session.date !== Session.today
                        title: root.onlyOpen ? "All time is assigned" : filter.text ? "No match" : "Nothing recorded"
                        detail: filter.text || root.onlyOpen || isPast ? "" : "Your time appears here within a minute."
                        action: filter.text ? "Clear filter" : root.onlyOpen ? "Show all time" : isPast ? "Go to today" : ""
                        onTriggered: filter.text || root.onlyOpen ? root.showAll() : root.step(0)
                    }
                }
                Line {
                    visible: assignBar.isShown
                    Layout.fillWidth: true
                }
                AssignBar {
                    id: assignBar
                    entry: root.row
                    marks: logList.marks
                    nearby: Entries.nearTo(item, root.recorded)
                    onHeightChanged: Qt.callLater(root.showRow)
                    onOpened: root.openGroup(root.row.group)
                }
            }

            Card {
                visible: root.session === undefined && (root.wide ? root.sessions.length > 0 : root.pane === "sessions")
                Layout.fillHeight: true
                Layout.fillWidth: !root.wide
                Layout.preferredWidth: root.width > 1090 ? 380 : 330
                title: "Sessions"
                hint: root.sessions.length || ""
                ListView {
                    id: sessionList
                    Layout.fillWidth: true
                    Layout.leftMargin: -Theme.snug
                    Layout.rightMargin: -Theme.snug
                    Layout.fillHeight: true
                    clip: true
                    spacing: 0
                    boundsBehavior: Flickable.StopAtBounds
                    T.ScrollBar.vertical: ScrollThumb {}
                    model: Rows {
                        keys: ["startTime"]
                        items: [...root.sessions].reverse()
                    }
                    delegate: SessionRow {
                        required property var modelData
                        required property int index
                        width: ListView.view.width
                        rightPadding: Theme.pad
                        session: modelData
                        heading: Session.headingOf(modelData, root.reviews)
                        shares: root.sharesOf(modelData)
                        onVisualFocusChanged: if (visualFocus)
                            sessionList.positionViewAtIndex(index, ListView.Contain)
                        onActivated: {
                            const byKey = visualFocus
                            root.select(modelData.startTime)
                            if (byKey)
                                Qt.callLater(root.editTitle)
                        }
                    }
                    EmptyState {
                        anchors.centerIn: parent
                        visible: sessionsQuery.ready && root.sessions.length === 0
                        width: parent.width
                        title: "No sessions"
                        detail: "Longer stretches of one category appear here."
                    }
                }
            }

            Flickable {
                id: side
                visible: root.session !== undefined
                Layout.fillHeight: true
                Layout.fillWidth: !root.wide
                Layout.preferredWidth: root.width > 1090 ? 380 : 330
                contentHeight: panel.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                T.ScrollBar.vertical: ScrollThumb {}

                ColumnLayout {
                    id: panel
                    width: parent.width
                    SessionDetail {
                        id: detail
                        visible: root.session !== undefined
                        Layout.fillWidth: true
                        session: root.session
                        review: root.review
                        shares: root.sharesOf(root.session)
                        onClosed: root.selected = ""
                    }
                }
            }
        }
    }
}
