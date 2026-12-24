import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Item {
    id: root
    property string pane: "log"
    property string selected
    readonly property bool wide: width > 900
    readonly property bool isTight: width <= 620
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
    readonly property var log: {
        if (!searchable && !session && !onlyOpen)
            return grouped(entries).reverse()
        const words = filter.text.trim().toLowerCase().split(/\s+/)
        const start = session ? Date.parse(session.startedAt) : -Infinity
        const end = session ? Date.parse(session.endedAt) : Infinity
        const named = searchable ? searchable.filter(row => words.every(word => row.text.includes(word))).map(row => row.entry) : entries
        const found = named.filter(entry => !(onlyOpen && (entry.away || entry.excluded || entry.point || entry.client)) && (!session || Date.parse(entry.to) > start && Date.parse(entry.from) < end))
        const shown = session ? found.map(entry => Given.part(entry, start, end)) : found
        return shown.reverse()
    }
    property bool onlyOpen: false
    readonly property var list: logCard.visible ? logList : null
    readonly property var row: list?.currentItem?.modelData ?? null
    readonly property bool isBlank: !logQuery.ready
    readonly property string problem: logQuery.error || sessionsQuery.error || reviewsQuery.error

    onVisibleChanged: logList.marks.clear()

    function step(direction) {
        Session.stepDate(direction, 1)
    }
    function back() {
        if (filter.text)
            filter.text = ""
        else if (onlyOpen)
            onlyOpen = false
        else if (selected)
            selected = ""
        else
            logList.leave()
    }
    function zoom(factor) {
        if (factor)
            timeline.zoomStep(factor)
        else
            timeline.reset()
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
                    seconds: last.seconds + entry.seconds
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
        onlyOpen = false
        filter.text = ""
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

    readonly property int margin: width < 560 ? 16 : Theme.margin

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
                glyph: "plus"
                text: "Add time"
                hint: "Time that no device recorded  N"
                enabled: Api.online
                onClicked: Session.timeRequested()
            }
        }

        Card {
            Layout.fillWidth: true
            opacity: root.isBlank ? 0 : 1
            enabled: !root.isBlank
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Legend {
                    visible: !root.isTight
                    entries: timeline.legend
                }
                Item {
                    visible: root.isTight
                    Layout.fillWidth: true
                }
                Label {
                    visible: timeline.isZoomed && !root.isTight
                    text: timeline.timeAt(timeline.from) + " – " + timeline.timeAt(timeline.to)
                    color: Theme.soft
                }
                AppButton {
                    visible: timeline.isZoomed
                    text: "Whole day"
                    keys: "W"
                    compact: true
                    onClicked: timeline.reset()
                }
                AppButton {
                    glyph: "minus"
                    hint: "Show more of the day  –"
                    quiet: true
                    compact: true
                    enabled: timeline.isZoomed
                    onClicked: root.zoom(0.5)
                }
                AppButton {
                    glyph: "plus"
                    hint: "Zoom in  +"
                    quiet: true
                    compact: true
                    enabled: timeline.hours > 1
                    onClicked: root.zoom(2)
                }
                ByClientSwitch {
                    visible: !root.isTight || !timeline.isZoomed
                }
            }
            DayTimeline {
                id: timeline
                Layout.fillWidth: true
                barHeight: root.height > 560 ? 60 : 44
                log: root.recorded
                marked: logList.marks.items.length ? logList.marks.items : root.occurrencesOf(root.row)
                readonly property var chosen: root.row ? spanOf(root.row.from, root.row.to) : root.session ? spanOf(root.session.startedAt, root.session.endedAt) : null
                chosenStart: chosen?.start ?? -1
                chosenEnd: chosen?.end ?? -1
                isChosen: logList.marks.items.length === 0
                draggable: true
                onDragged: (from, to) => root.assignRange(from, to)
                onPicked: time => root.goTo(time)
                onOpened: (from, to) => hours > 1 ? zoomTo(from, to) : root.showParts(from, to)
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
                        text: "No client"
                        hint: "Show only time with no client"
                        compact: true
                        quiet: !root.onlyOpen
                        checkable: true
                        checked: root.onlyOpen
                        onClicked: root.onlyOpen = !root.onlyOpen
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
                    readonly property var currentBreak: currentItem?.isAway ? currentItem.modelData : null
                    readonly property var currentPoint: currentItem?.isPoint ? currentItem.modelData : null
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
                    Layout.leftMargin: -8
                    Layout.rightMargin: -8
                    Layout.fillHeight: true
                    Layout.minimumHeight: 120
                    clip: true
                    reuseItems: true
                    boundsBehavior: Flickable.StopAtBounds
                    highlightMoveDuration: 0
                    T.ScrollBar.vertical: ScrollThumb {}
                    delegate: Rectangle {
                        id: entry
                        required property var modelData
                        required property int index
                        readonly property bool isAway: modelData.away
                        readonly property bool isExcluded: !!modelData.excluded
                        readonly property bool isPoint: !!modelData.point
                        readonly property bool isGroup: !!modelData.group
                        readonly property bool isQuiet: isAway || isExcluded
                        readonly property string kind: isAway ? "Away" : isExcluded ? "Excluded" : isGroup ? modelData.count + " short visits" : Session.appName(modelData)
                        readonly property string suggestion: isQuiet || isGroup || modelData.client ? "" : Rules.suggested(modelData)
                        readonly property string conflict: isQuiet || isGroup ? "" : Rules.conflictText(modelData)
                        readonly property string owner: suggestion ? suggestion + "?" : conflict || Session.fullName(modelData.client, modelData.project)
                        readonly property var item: isQuiet || isGroup || isPoint ? null : modelData
                        readonly property string why: isQuiet || isGroup ? "" : Rules.evidence(modelData) || [Session.fullName(modelData.client, modelData.project), Rules.reasonText(modelData.reason)].filter(part => part).join(", ")
                        readonly property string note: isPoint ? "activity, time not measured" : ""
                        width: ListView.view.width
                        height: root.width > 480 || isQuiet ? Theme.rowHeight : Theme.tallRowHeight
                        radius: Theme.controlRadius
                        color: logList.marks.has(modelData) ? Theme.fade(Theme.primary, ListView.isCurrentItem ? 0.42 : 0.28) : ListView.isCurrentItem ? Theme.secondary : hover.hovered ? Theme.fade(Theme.raised, 0.6) : "transparent"
                        Accessible.role: Accessible.ListItem
                        Accessible.name: [modelData.time.slice(0, 5), kind, modelData.detail, (modelData.clients ?? [modelData.client]).map(client => Session.label(client) || (isGroup ? "no client" : "")).filter(name => name).join(" and "), isPoint ? note : Format.duration(modelData.seconds)].filter(text => text).join(", ")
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
                            }
                            onDoubleTapped: entry.isExcluded ? Entries.restoreTime(entry.modelData) : entry.isGroup ? root.openGroup(entry.modelData.group) : entry.isAway ? Session.breakRequested(entry.modelData) : entry.isPoint ? Session.pointRequested(entry.modelData) : Rules.settle(entry.item)
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 14
                            spacing: 12
                            Label {
                                text: entry.modelData.time.slice(0, 5)
                                color: Theme.muted
                            }
                            Swatch {
                                color: entry.isQuiet || entry.isGroup ? "transparent" : Theme.category(entry.modelData.category)
                                border.width: entry.isQuiet || entry.isGroup ? 1 : 0
                                border.color: Theme.strongBorder
                            }
                            Label {
                                id: appLabel
                                visible: root.width > 480 || entry.isAway
                                Layout.preferredWidth: Math.max(100, Math.min(230, logList.width * 0.26))
                                text: entry.kind
                                color: entry.isQuiet ? Theme.muted : Theme.text
                                Hint {
                                    visible: hover.hovered && appLabel.truncated
                                    delay: 600
                                    text: appLabel.text
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Label {
                                    id: titleLabel
                                    Layout.fillWidth: true
                                    text: entry.modelData.away ? "" : entry.isExcluded ? [(root.width > 480 ? "" : "Excluded ") + Entries.timesOf(entry.modelData), entry.modelData.detail].filter(part => part).join("  ·  ") : entry.modelData.group ? (root.width > 480 ? entry.modelData.names : entry.modelData.count + " short visits") : Session.titled(entry.modelData)
                                    color: entry.isExcluded ? Theme.muted : Theme.soft
                                    Hint {
                                        visible: hover.hovered && titleLabel.truncated
                                        delay: 600
                                        text: [titleLabel.text, entry.why].filter(part => part).join("\n")
                                    }
                                }
                                Label {
                                    Layout.fillWidth: true
                                    visible: root.width <= 480 && !entry.isQuiet
                                    text: entry.isQuiet ? "" : entry.modelData.group ? entry.modelData.names : [entry.note || Session.appName(entry.modelData), entry.owner].filter(part => part).join("  ·  ")
                                    color: Theme.muted
                                    font.pixelSize: Theme.small
                                }
                            }
                            AppButton {
                                visible: entry.isAway && (hover.hovered || entry.ListView.isCurrentItem)
                                text: "Add work"
                                hint: "Say what you did, for example a call"
                                compact: true
                                onClicked: Session.breakRequested(entry.modelData)
                            }
                            AppButton {
                                visible: entry.isPoint && root.width > 480 && (hover.hovered || entry.ListView.isCurrentItem)
                                text: "Add time"
                                hint: "Say how long it took"
                                compact: true
                                enabled: Api.online
                                onClicked: Session.pointRequested(entry.modelData)
                            }
                            AppButton {
                                visible: entry.isExcluded && (hover.hovered || entry.ListView.isCurrentItem)
                                text: "Restore"
                                hint: "This time counts again"
                                compact: true
                                enabled: Api.online
                                onClicked: Entries.restoreTime(entry.modelData)
                            }
                            Row {
                                visible: entry.isGroup
                                Layout.preferredWidth: root.width > 640 ? 118 : root.width > 480 ? 88 : -1
                                spacing: 4
                                Repeater {
                                    model: entry.modelData.clients ?? []
                                    Swatch {
                                        required property string modelData
                                        color: modelData ? Session.clientColor(modelData) : Theme.strongBorder
                                    }
                                }
                            }
                            Swatch {
                                visible: root.width > 480 && entry.owner !== "" && entry.conflict === ""
                                readonly property color tint: Session.clientColor(entry.modelData.client ?? Rules.offerOf(entry.modelData)?.client)
                                color: entry.suggestion ? "transparent" : tint
                                border.width: entry.suggestion ? 1 : 0
                                border.color: tint
                            }
                            Label {
                                id: ownerLabel
                                visible: root.width > 480 && entry.owner !== ""
                                Layout.preferredWidth: (root.width > 640 ? 100 : 70) + (entry.conflict ? 20 : 0)
                                text: entry.owner
                                color: Theme.muted
                                Hint {
                                    visible: hover.hovered && !titleLabel.truncated && entry.why !== ""
                                    delay: 600
                                    text: entry.why
                                }
                            }
                            Label {
                                Layout.preferredWidth: entry.isPoint && root.width > 480 ? -1 : 56
                                horizontalAlignment: Text.AlignRight
                                text: entry.isPoint ? (root.width > 480 ? entry.note : "–") : Format.duration(entry.modelData.seconds)
                                color: Theme.muted
                            }
                        }
                    }
                    EmptyState {
                        anchors.centerIn: parent
                        visible: logQuery.ready && logList.count === 0
                        glyph: root.onlyOpen ? "circle-check" : filter.text ? "search" : "calendar"
                        title: root.onlyOpen ? "All time has a client" : filter.text ? "No match" : "Nothing recorded"
                    }
                }
                MarkBar {
                    marks: logList.marks
                    onHeightChanged: if (visible)
                        Qt.callLater(root.showRow)
                }
                GiveBar {
                    item: logList.current ?? null
                    visible: logList.marks.items.length === 0 && !!root.row
                    isNarrow: root.isTight
                    onHeightChanged: if (visible)
                        Qt.callLater(root.showRow)
                    isOpen: !!item && !Session.isBilled(item)
                    text: item ? (Session.isBilled(item) ? Session.billedText : [Rules.conflictText(item), "Give " + Format.duration(item.seconds) + " to"].filter(part => part).join(". ")) : root.row?.away ? "Enter: say what you did in this time" : root.row?.point ? "Enter: say how long it took" : root.row?.excluded ? "Enter: this time counts again" : "Enter: show these visits"
                    except: item?.client ?? ""
                    onGiven: client => Rules.assignClient(item, client)
                    onChosen: Session.clientRequested(item)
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
                    Layout.leftMargin: -8
                    Layout.rightMargin: -8
                    Layout.fillHeight: true
                    clip: true
                    spacing: 2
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
                        rightPadding: 14
                        session: modelData
                        heading: Session.headingOf(modelData, root.reviews)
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
                        title: "No sessions"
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
                        onVisibleChanged: if (visible)
                            appear.restart()
                        NumberAnimation on opacity {
                            id: appear
                            from: 0
                            to: 1
                            duration: Theme.calm
                            easing.type: Theme.easing
                        }
                        review: root.review
                        onClosed: root.selected = ""
                    }
                }
            }
        }
    }
}
