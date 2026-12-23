import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Item {
    id: root
    property string mode: "day"
    property string pane: "log"
    property string selected
    readonly property bool wide: width > 900
    readonly property var sessions: sessionsQuery.data ?? []
    readonly property var session: sessions.find(session => session.startTime === selected)
    readonly property var reviews: reviewsQuery.data ?? []
    readonly property var review: session ? reviewOf(session) : undefined
    readonly property var log: {
        const words = filter.text.trim().toLowerCase().split(/\s+/)
        const start = session ? Date.parse(session.startedAt) : -Infinity
        const end = session ? Date.parse(session.endedAt) : Infinity
        const found = grouped(joined(logQuery.data ?? [])).filter(entry => {
            if (onlyOpen && (entry.away || entry.client || entry.group))
                return false
            const text = [entry.away ? "Away" : Session.appName(entry), entry.app, entry.detail, Session.label(entry.client)].join(" ").toLowerCase()
            return Date.parse(entry.to) > start && Date.parse(entry.from) < end && words.every(word => text.includes(word))
        })
        const shown = session ? found.map(entry => clamped(entry, start, end)) : found
        return shown.reverse()
    }
    property bool onlyOpen: false
    readonly property var clientBlocks: {
        const blocks = []
        for (const entry of logQuery.data ?? []) {
            const last = blocks[blocks.length - 1]
            const isNear = last && Date.parse(entry.from) - Date.parse(last.to) < 300000
            if (entry.away)
                continue
            if (isNear && (last.client === entry.client || entry.seconds < 120)) {
                last.to = entry.to
                last.durationSeconds += entry.seconds
            } else
                blocks.push({
                    client: entry.client,
                    from: entry.from,
                    to: entry.to,
                    durationSeconds: entry.seconds
                })
        }
        return blocks.map(block => ({
                    startTime: Format.timeOf(block.from),
                    endTime: Format.timeOf(block.to),
                    durationSeconds: block.durationSeconds,
                    name: Session.label(block.client) || "No client",
                    color: block.client ? Session.clientColor(block.client) : Theme.strongBorder
                }))
    }
    readonly property var list: logCard.visible && mode === "day" ? logList : null
    readonly property bool isBlank: mode === "week" ? !week.ready : !logQuery.ready
    readonly property string problem: mode === "week" ? week.error : logQuery.error || sessionsQuery.error || reviewsQuery.error

    function step(direction) {
        Session.stepDate(direction, mode === "day" ? 1 : 7)
    }
    function back() {
        if (filter.text)
            filter.text = ""
        else if (onlyOpen)
            onlyOpen = false
        else
            selected = ""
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
            const isSame = last && !last.away && !entry.away && last.client === entry.client && last.app === entry.app && last.breakId === entry.breakId && last.bundleId === entry.bundleId && last.domain === entry.domain && last.assigned === entry.assigned && Session.title(last) === Session.title(entry) && Date.parse(entry.from) - Date.parse(last.to) < 60000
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
        if (!Settings.groupShort || filter.text || session || onlyOpen)
            return entries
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
                    away: false,
                    time: run[0].time,
                    from: key,
                    to: run[run.length - 1].to,
                    seconds: run.reduce((sum, entry) => sum + entry.seconds, 0),
                    app: "",
                    detail: "",
                    names: [...new Set(run.map(entry => Session.appName(entry)))].join(", ")
                })
            run = []
        }
        for (const entry of entries) {
            if (!entry.away && !entry.breakId && entry.seconds < 60)
                run.push(entry)
            else {
                flush()
                rows.push(entry)
            }
        }
        flush()
        return rows
    }

    function openGroup(key) {
        opened = Object.assign({}, opened, {
            [key]: true
        })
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

    function reveal(item) {
        const top = item.mapToItem(panel, 0, 0).y
        side.contentY = Math.max(0, Math.min(side.contentHeight - side.height, Math.max(top + item.height + 12 - side.height, Math.min(top - 12, side.contentY))))
    }

    function scroll(pages) {
        logList.contentY = Math.max(0, Math.min(logList.contentHeight - logList.height, logList.contentY + pages * logList.height * 0.8))
    }

    property string wantedTime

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
            logList.chosen = ""
            logList.marks.clear()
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
            detail: root.mode === "day" ? Format.longDate(Session.date) : Format.shortDate(Format.addDays(Session.date, -6)) + " – " + Format.shortDate(Session.date)
            Segmented {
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
                visible: !root.wide && root.mode === "day" && !root.session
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
            actions: Segmented {
                implicitHeight: 28
                options: [
                    {
                        label: "Categories",
                        value: "category"
                    },
                    {
                        label: "Clients",
                        value: "client"
                    }
                ]
                value: Settings.byClient ? "client" : "category"
                onPicked: value => Settings.byClient = value === "client"
            }
            Timeline {
                Layout.fillWidth: true
                Layout.topMargin: 4
                blocks: Settings.byClient ? root.clientBlocks : root.sessions
                selected: root.selected
                isToday: Session.date === Session.today
                onPicked: block => block.color ? root.goTo(block.endTime) : root.select(block.startTime)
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
                title: root.session ? root.session.startTime + " – " + root.session.endTime : "Everything recorded"
                hint: logQuery.ready && root.width > 480 ? Format.plural(root.log.length, "entry", "entries") : ""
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
                    readonly property Item currentRow: currentItem
                    readonly property string currentGroup: currentItem?.isGroup ? currentItem.modelData.group : ""
                    readonly property var currentBreak: currentItem?.isAway ? currentItem.modelData : null
                    function keyOf(entry) {
                        return entry ? [entry.time, entry.app, entry.detail].join("\n") : ""
                    }
                    function select(at) {
                        currentIndex = Math.max(0, Math.min(count - 1, at))
                        chosen = keyOf(root.log[currentIndex])
                    }
                    function step(count) {
                        select(currentIndex + count)
                    }
                    function reload() {
                        const top = contentY
                        model = root.log
                        currentIndex = chosen ? root.log.findIndex(entry => keyOf(entry) === chosen) : -1
                        contentY = Math.max(0, Math.min(top, contentHeight - height))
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
                        readonly property bool isGroup: !!modelData.group
                        readonly property var item: isAway || isGroup ? null : modelData
                        width: ListView.view.width
                        height: root.width > 480 || isAway ? 34 : 46
                        radius: Theme.controlRadius
                        color: logList.marks.has(modelData) ? Theme.fade(Theme.primary, ListView.isCurrentItem ? 0.42 : 0.28) : ListView.isCurrentItem ? Theme.raised : hover.hovered ? Theme.fade(Theme.raised, 0.6) : "transparent"
                        Accessible.role: Accessible.ListItem
                        Accessible.name: [modelData.time.slice(0, 5), isAway ? "Away" : isGroup ? modelData.count + " short visits" : Session.appName(modelData), modelData.detail, modelData.client, Format.duration(modelData.seconds)].filter(text => text).join(", ")
                        HoverHandler {
                            id: hover
                        }
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            enabled: !!entry.item
                            onTapped: {
                                logList.select(entry.index)
                                Session.menuRequested(entry.item)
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
                            onDoubleTapped: entry.isGroup ? root.openGroup(entry.modelData.group) : entry.isAway ? Session.breakRequested(entry.modelData) : Session.assignRequested(entry.item)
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
                                color: entry.isAway || entry.isGroup ? "transparent" : Theme.category(entry.modelData.category)
                                border.width: entry.isAway || entry.isGroup ? 1 : 0
                                border.color: Theme.strongBorder
                            }
                            Label {
                                id: appLabel
                                visible: root.width > 480 || entry.isAway
                                Layout.preferredWidth: Math.max(100, Math.min(230, logList.width * 0.26))
                                text: entry.isAway ? "Away" : entry.isGroup ? entry.modelData.count + " short visits" : Session.appName(entry.item)
                                color: entry.isAway ? Theme.muted : Theme.text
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
                                    text: entry.isAway ? "" : entry.isGroup ? entry.modelData.names : Session.title(entry.item)
                                    color: Theme.soft
                                    Hint {
                                        visible: hover.hovered && titleLabel.truncated
                                        delay: 600
                                        text: titleLabel.text
                                    }
                                }
                                Label {
                                    Layout.fillWidth: true
                                    visible: root.width <= 480 && !entry.isAway
                                    text: entry.isAway || entry.isGroup ? "" : [Session.appName(entry.item), Session.label(entry.modelData.client)].filter(part => part).join("  ·  ")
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
                            Rectangle {
                                visible: root.width > 480 && !!entry.modelData.client
                                implicitWidth: 6
                                implicitHeight: 6
                                radius: 3
                                color: Session.clientColor(entry.modelData.client)
                            }
                            Label {
                                visible: root.width > 480 && !!entry.modelData.client
                                Layout.maximumWidth: root.width > 640 ? 100 : 70
                                text: Session.label(entry.modelData.client)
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
