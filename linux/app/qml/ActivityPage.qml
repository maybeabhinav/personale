import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Item {
    id: root
    property string mode: "day"
    property string pane: "log"
    property string selected
    readonly property bool wide: width > 900
    readonly property bool isCompact: width <= 480
    readonly property var sessions: sessionsQuery.data ?? []
    readonly property var session: sessions.find(session => session.startTime === selected)
    readonly property var reviews: reviewsQuery.data ?? []
    readonly property var review: session ? reviewOf(session) : undefined
    readonly property bool filtering: filter.text !== ""
    readonly property var entries: joined(logQuery.data ?? [])
    readonly property var searchable: filtering ? entries.map(entry => ({
                entry: entry,
                text: [entry.away ? "Away" : entry.excluded ? "Excluded" : Session.appName(entry), entry.app, entry.detail, Session.label(entry.client)].join(" ").toLowerCase()
            })) : null
    readonly property var log: {
        if (!searchable && !session && !onlyOpen)
            return grouped(entries).reverse()
        const words = filter.text.trim().toLowerCase().split(/\s+/)
        const start = session ? Date.parse(session.startedAt) : -Infinity
        const end = session ? Date.parse(session.endedAt) : Infinity
        const named = searchable ? searchable.filter(row => words.every(word => row.text.includes(word))).map(row => row.entry) : entries
        const found = named.filter(entry => !(onlyOpen && (entry.away || entry.excluded || entry.client)) && (!session || Date.parse(entry.to) > start && Date.parse(entry.from) < end))
        const shown = session ? found.map(entry => clamped(entry, start, end)) : found
        return shown.reverse()
    }
    property bool onlyOpen: false
    readonly property var list: logCard.visible && mode === "day" ? logList : null
    readonly property var row: list?.currentItem?.modelData ?? null
    readonly property bool isBlank: mode === "week" ? !week.ready : !logQuery.ready
    readonly property string problem: mode === "week" ? week.error : logQuery.error || sessionsQuery.error || reviewsQuery.error

    onVisibleChanged: logList.marks.clear()

    function step(direction) {
        Session.stepDate(direction, mode === "day" ? 1 : 7)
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
        if (mode !== "day")
            return
        if (factor)
            timeline.zoomStep(factor)
        else
            timeline.reset()
    }

    function occurrencesOf(row) {
        if (!row || row.away || row.excluded || row.group)
            return row?.entries ?? (row ? [row] : [])
        const title = Session.title(row)
        return (logQuery.data ?? []).filter(entry => !entry.away && !entry.excluded && entry.app === row.app && entry.domain === row.domain && Session.title(entry) === title)
    }

    function clamped(entry, start, end) {
        const from = Math.max(start, Date.parse(entry.from))
        const to = Math.min(end, Date.parse(entry.to))
        return Object.assign({}, entry, {
            from: new Date(from).toISOString(),
            to: new Date(to).toISOString(),
            seconds: Math.min(entry.seconds, (to - from) / 1000)
        })
    }

    function joined(entries) {
        const rows = []
        for (const entry of entries) {
            const last = rows[rows.length - 1]
            const isSame = last && !last.away && !entry.away && !last.excluded && !entry.excluded && last.client === entry.client && last.project === entry.project && last.app === entry.app && last.breakId === entry.breakId && last.bundleId === entry.bundleId && last.domain === entry.domain && last.assigned === entry.assigned && last.billed === entry.billed && Session.title(last) === Session.title(entry) && Date.parse(entry.from) - Date.parse(last.to) < 60000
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
            if (!entry.away && !entry.excluded && !entry.breakId && entry.seconds < 60)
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
        const inside = (logQuery.data ?? []).filter(entry => !entry.away && !entry.excluded && Date.parse(entry.to) > Date.parse(start) && Date.parse(entry.from) < Date.parse(end))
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
        return [...new Set((logQuery.data ?? []).filter(entry => entry.entryId === entryId).map(entry => entry.client ?? ""))]
    }

    function reviewOf(session) {
        return reviews.find(review => review.startTime === session.startTime && review.endTime === session.endTime)
    }
    function select(start) {
        mode = "day"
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
        mode = "day"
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

    onLogChanged: if (wantedTime && log.length)
        Qt.callLater(selectWanted)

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
            timeline.reset()
        }
    }

    ColumnLayout {
        x: Math.round((root.width - width) / 2)
        y: 20
        width: Math.min(root.width - 40, 1640)
        height: root.height - 40
        spacing: Theme.gap

        PageHeader {
            title: "Activity"
            detail: root.mode === "day" ? (root.isCompact ? Qt.formatDate(Format.parse(Session.date), "ddd, d MMM") : Format.longDate(Session.date)) : Format.shortDate(Format.addDays(Session.date, -6)) + " – " + Format.shortDate(Session.date)
            corner: DateNavigator {
                visible: root.isCompact
                isNow: Session.date === Session.today
                onStepped: direction => root.step(direction)
            }
            Segmented {
                visible: root.isCompact
                options: [["log", "Log"], ["sessions", "Sessions"], ["week", "7 days"]].map(([value, label]) => ({
                            value,
                            label
                        }))
                value: root.mode === "week" ? "week" : root.session ? "sessions" : root.pane
                onPicked: value => {
                    root.mode = value === "week" ? "week" : "day"
                    if (value === "week")
                        return
                    root.selected = ""
                    root.pane = value
                }
            }
            Segmented {
                visible: !root.isCompact
                options: [
                    {
                        label: "Day",
                        value: "day"
                    },
                    {
                        label: "7 days",
                        value: "week"
                    }
                ]
                value: root.mode
                onPicked: value => root.mode = value
            }
            Segmented {
                visible: !root.isCompact && !root.wide && root.mode === "day" && !root.session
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
                quiet: true
                hint: "Add time  N"
                enabled: Api.online
                onClicked: Session.timeRequested()
            }
            DateNavigator {
                visible: !root.isCompact
                isNow: Session.date === Session.today
                onStepped: direction => root.step(direction)
            }
        }

        WeekChart {
            id: week
            shown: root.mode === "week"
            visible: root.mode === "week"
            Layout.fillWidth: true
            Layout.fillHeight: true
            onPicked: date => {
                Session.date = date
                root.mode = "day"
            }
        }

        Card {
            visible: root.mode === "day"
            Layout.fillWidth: true
            title: "Timeline"
            hint: timeline.isZoomed && root.width > 480 ? timeline.timeAt(timeline.from) + " – " + timeline.timeAt(timeline.to) : ""
            actions: [
                AppButton {
                    glyph: "minus"
                    hint: "Show more of the day  –"
                    quiet: true
                    implicitHeight: 28
                    enabled: timeline.isZoomed
                    onClicked: root.zoom(0.5)
                },
                AppButton {
                    glyph: "plus"
                    hint: "Zoom in  +"
                    quiet: true
                    implicitHeight: 28
                    enabled: timeline.hours > 1
                    onClicked: root.zoom(2)
                },
                ByClientSwitch {}
            ]
            DayTimeline {
                id: timeline
                Layout.fillWidth: true
                Layout.topMargin: 4
                sessions: root.sessions
                log: logQuery.data ?? []
                selected: root.selected
                marked: logList.marks.items.length ? logList.marks.items : root.occurrencesOf(root.row)
                chosenStart: root.row ? hourOf(root.row.from) : -1
                chosenEnd: root.row ? spanOf(root.row.from, root.row.to).end : -1
                draggable: true
                onDragged: (from, to) => root.assignRange(from, to)
                onPicked: (block, time) => block.from ? root.goTo(time) : root.select(block.startTime)
            }
            Legend {
                entries: timeline.legend
            }
        }

        RowLayout {
            visible: root.mode === "day"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.gap

            Card {
                id: logCard
                visible: root.wide || !root.session && root.pane === "log"
                Layout.fillWidth: true
                Layout.fillHeight: true
                title: root.session ? root.session.startTime + " – " + root.session.endTime : root.width > 480 ? "Everything recorded" : "Log"
                hint: logQuery.ready && root.width > 480 ? Format.plural(root.log.filter(entry => !entry.excluded).length, "entry", "entries") : ""
                actions: [
                    AppButton {
                        visible: !root.session
                        text: "No client"
                        hint: "Show only time without a client"
                        implicitHeight: 28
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
                        implicitHeight: 28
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
                    readonly property var markable: currentItem?.isAway || currentItem?.isExcluded ? null : currentItem?.modelData ?? null
                    readonly property Item currentRow: currentItem
                    readonly property string currentGroup: currentItem?.isGroup ? currentItem.modelData.group : ""
                    readonly property var currentBreak: currentItem?.isAway ? currentItem.modelData : null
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
                        readonly property bool isGroup: !!modelData.group
                        readonly property bool isQuiet: isAway || isExcluded
                        readonly property string kind: isAway ? "Away" : isExcluded ? "Excluded" : isGroup ? modelData.count + " short visits" : Session.appName(modelData)
                        readonly property var item: isQuiet || isGroup ? null : modelData
                        width: ListView.view.width
                        height: root.width > 480 || isQuiet ? 34 : 46
                        radius: Theme.controlRadius
                        color: logList.marks.has(modelData) ? Theme.fade(Theme.primary, ListView.isCurrentItem ? 0.42 : 0.28) : ListView.isCurrentItem ? Theme.raised : hover.hovered ? Theme.fade(Theme.raised, 0.6) : "transparent"
                        Accessible.role: Accessible.ListItem
                        Accessible.name: [modelData.time.slice(0, 5), kind, modelData.detail, (modelData.clients ?? [modelData.client]).map(client => Session.label(client) || (isGroup ? "no client" : "")).filter(name => name).join(" and "), Format.duration(modelData.seconds)].filter(text => text).join(", ")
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
                            onDoubleTapped: entry.isExcluded ? Entries.restoreTime(entry.modelData) : entry.isGroup ? root.openGroup(entry.modelData.group) : entry.isAway ? Session.breakRequested(entry.modelData) : Session.assignRequested(entry.item)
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
                            Rectangle {
                                implicitWidth: 8
                                implicitHeight: 8
                                radius: 4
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
                                    text: entry.modelData.away ? "" : entry.isExcluded ? [(root.width > 480 ? "" : "Excluded ") + Entries.timesOf(entry.modelData), entry.modelData.detail].filter(part => part).join("  ·  ") : entry.modelData.group ? (root.width > 480 ? entry.modelData.names : entry.modelData.count + " short visits") : Session.title(entry.modelData)
                                    color: entry.isExcluded ? Theme.muted : Theme.soft
                                    Hint {
                                        visible: hover.hovered && titleLabel.truncated
                                        delay: 600
                                        text: titleLabel.text
                                    }
                                }
                                Label {
                                    Layout.fillWidth: true
                                    visible: root.width <= 480 && !entry.isQuiet
                                    text: entry.isQuiet ? "" : entry.modelData.group ? entry.modelData.names : [Session.appName(entry.modelData), Session.fullName(entry.modelData.client, entry.modelData.project)].filter(part => part).join("  ·  ")
                                    color: Theme.muted
                                    font.pixelSize: Theme.small
                                }
                            }
                            AppButton {
                                visible: entry.isAway && (hover.hovered || entry.ListView.isCurrentItem)
                                text: "Add work"
                                hint: "Say what you did, for example a call"
                                implicitHeight: 24
                                onClicked: Session.breakRequested(entry.modelData)
                            }
                            AppButton {
                                visible: entry.isExcluded && (hover.hovered || entry.ListView.isCurrentItem)
                                text: "Restore"
                                hint: "This time counts again"
                                implicitHeight: 24
                                enabled: Api.online
                                onClicked: Entries.restoreTime(entry.modelData)
                            }
                            Row {
                                visible: entry.isGroup
                                Layout.preferredWidth: root.width > 640 ? 118 : root.width > 480 ? 88 : -1
                                spacing: 4
                                Repeater {
                                    model: entry.modelData.clients ?? []
                                    Rectangle {
                                        required property string modelData
                                        width: 6
                                        height: 6
                                        radius: 3
                                        color: modelData ? Session.clientColor(modelData) : Theme.strongBorder
                                    }
                                }
                            }
                            Rectangle {
                                visible: root.width > 480 && !!entry.modelData.client
                                implicitWidth: 6
                                implicitHeight: 6
                                radius: 3
                                color: Session.clientColor(entry.modelData.client)
                            }
                            Label {
                                visible: root.width > 480 && !!entry.modelData.client
                                Layout.preferredWidth: root.width > 640 ? 100 : 70
                                text: Session.fullName(entry.modelData.client, entry.modelData.project)
                                color: Theme.muted
                            }
                            Label {
                                Layout.preferredWidth: 56
                                horizontalAlignment: Text.AlignRight
                                text: Format.duration(entry.modelData.seconds)
                                color: Theme.muted
                            }
                        }
                    }
                    EmptyState {
                        anchors.centerIn: parent
                        visible: logQuery.ready && logList.count === 0
                        title: root.onlyOpen ? "All time has a client" : filter.text ? "No match" : "Nothing recorded"
                    }
                }
                MarkBar {
                    marks: logList.marks
                    onHeightChanged: if (visible)
                        Qt.callLater(root.showRow)
                }
            }

            Card {
                visible: root.session === undefined && (root.wide || root.pane === "sessions")
                Layout.fillHeight: true
                Layout.fillWidth: !root.wide
                Layout.preferredWidth: root.width > 1090 ? 380 : 330
                title: "Sessions"
                hint: root.sessions.length || ""
                ListView {
                    id: sessionList
                    Layout.fillWidth: true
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
                        width: ListView.view.width - 8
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
                            duration: 140
                            easing.type: Easing.OutCubic
                        }
                        review: root.review
                        onClosed: root.selected = ""
                    }
                }
            }
        }
    }
}
