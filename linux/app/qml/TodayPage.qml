import QtQuick
import QtQuick.Layouts

Page {
    id: root
    readonly property bool wide: width > 860
    maximumWidth: Theme.widestPage
    readonly property bool isRoomy: width > Theme.sized(760)
    readonly property bool isTight: width < Theme.sized(400)
    readonly property bool isToday: Session.date === Session.today
    readonly property bool byClient: Settings.byClient && !Session.hasNoRules
    readonly property var report: day.report
    readonly property var apps: appsQuery.data ?? []
    readonly property real total: day.totalSeconds
    readonly property bool isEmpty: report !== undefined && total === 0
    /** Before the first work of the day, the latest day with something to review. */
    readonly property var openDay: !isEmpty || !isToday || Session.hasNoRules ? null : Session.openDays(recentDays.data ?? [], untouchedDays.data ?? []).find(day => day.date < Session.today) ?? null
    readonly property alias list: work
    readonly property alias bar: assignBar
    dock: AssignBar {
        id: assignBar
        entry: work.selected
        marks: work.marks
        dayWork: day
        nearby: Entries.nearTo(work.current, day.log)
        onOpened: root.toggleParts()
    }
    readonly property bool hasParts: !!work.selected?.pauses
    function toggleParts() {
        Session.pausesRequested()
    }
    isBlank: !day.ready
    readonly property string problem: day.error || appsQuery.error

    function step(direction) {
        Session.stepDate(direction, 1)
    }
    function back() {
        work.back()
    }
    function toggleWhole() {
        timeline.toggleWhole()
    }
    /** Unassigned time shows its item, and other time its row in Activity. */
    function pick(instant) {
        const moment = Date.parse(instant)
        const item = day.known.find(item => item.times.some(range => Date.parse(range.from) <= moment && Date.parse(range.to) > moment))
        if (item)
            work.showItem(item)
        else
            Session.momentRequested(Session.date, instant)
    }
    function review() {
        if (openDay)
            Session.date = openDay.date
        Session.show("review")
    }
    function rangesOf(item) {
        return (item.times ?? (item.from ? [item] : [])).map(range => Object.assign({}, item, range))
    }
    readonly property string target: {
        const missing = Settings.targetHours * 3600 - total
        return !Settings.targetHours ? "" : missing > 0 ? ", " + Format.duration(missing) + " left of " + Settings.targetHours + "h" : ", target reached"
    }

    DayWork {
        id: day
    }
    Query {
        id: appsQuery
        live: root.isToday
        path: root.byClient ? "" : Session.range("/api/clients/apps", Session.date, Session.date)
    }

    Query {
        id: recentDays
        live: false
        waits: !Session.hasStarted
        path: root.isEmpty && root.isToday ? Session.recentPath("/api/clients/days") : ""
    }
    Query {
        id: untouchedDays
        live: false
        waits: !Session.hasStarted
        path: root.isEmpty && root.isToday ? Session.recentPath("/api/clients/no-input") : ""
    }

    /** Whether there was time before today, for the setup on a day without any. */
    Query {
        id: monthQuery
        live: false
        waits: !Session.hasStarted
        path: setup.isOpen && root.isEmpty ? Session.range("/api/clients/report", Session.lastMonth().from, Session.today, {
            unmatchedLimit: 0
        }) : ""
    }

    header: PageHeader {
        readonly property int back: Math.round((Format.parse(Session.today) - Format.parse(Session.date)) / 86400000)
        readonly property bool isNamed: back < 2
        title: back === 0 ? "Today" : back === 1 ? "Yesterday" : Qt.formatDate(Format.parse(Session.date), "dddd")
        detail: isNamed ? Format.longDate(Session.date) : Format.dayAndMonth(Session.date)
        shortDetail: Qt.formatDate(Format.parse(Session.date), isNamed ? "ddd, d MMM" : "d MMM")
        isTimed: true
        isNow: root.isToday
        onStepped: direction => root.step(direction)
        AppButton {
            keys: "N"
            text: "Add time"
            hint: "Time that no device recorded"
            enabled: Api.online
            onClicked: Session.timeRequested()
        }
    }

    Card {
        visible: !root.isEmpty
        spacing: Theme.pad
        GridLayout {
            Layout.fillWidth: true
            columns: root.isRoomy ? 3 : 2
            columnSpacing: Theme.gap
            rowSpacing: Theme.pad
            ColumnLayout {
                spacing: Theme.tight
                Label {
                    text: day.ready ? Format.duration(root.total) : "–"
                    font.pixelSize: Theme.display
                    font.weight: Theme.strong
                }
                Label {
                    Layout.fillWidth: true
                    text: (root.isToday ? "recorded so far" : "recorded") + (day.clientSeconds && timeline.isLanes && root.byClient ? ", " + Format.duration(day.clientSeconds) + " for clients" : "") + root.target
                    color: Theme.muted
                }
            }
            RowLayout {
                Layout.columnSpan: root.isTight ? 2 : 1
                Layout.alignment: Qt.AlignBottom | (root.isTight ? Qt.AlignLeft : Qt.AlignRight)
                spacing: Theme.snug
                WholeDayButton {
                    view: timeline
                    isTight: root.width < Theme.sized(480)
                }
                ByClientSwitch {
                    visible: !Session.hasNoRules
                }
            }
            AppButton {
                readonly property bool isOpen: day.open.length > 0
                visible: !Session.hasNoRules
                enabled: isOpen || day.isSettled
                Layout.fillWidth: !root.isRoomy
                Layout.columnSpan: root.isRoomy ? 1 : 2
                Layout.alignment: Qt.AlignBottom
                keys: isOpen ? "R" : ""
                text: !isOpen ? (day.isSettled ? "Nothing to review" : Api.writes ? "Saving…" : "Checking…") : "Review " + (day.openSeconds ? Format.duration(day.openSeconds) + "  ·  " + Format.plural(day.open.length, "item", "items") : day.openText)
                glyph: isOpen || !day.isSettled ? "" : "circle-check"
                variant: isOpen ? "primary" : "quiet"
                hint: isOpen ? day.openText : "See the day and write what you delivered"
                hintKeys: isOpen ? "" : "R"
                onClicked: root.review()
            }
        }
        DayTimeline {
            id: timeline
            Layout.fillWidth: true
            log: day.log
            pickedLane: work.client || undefined
            marked: [].concat(...(work.marks.items.length ? work.marks.items : [work.selected].filter(item => item)).map(root.rangesOf))
            onPicked: instant => root.pick(instant)
            onOpened: (from, to) => Session.stretchRequested(Session.date, from, to)
            onLanePicked: lane => {
                if (!byClient || lane.isMore)
                    return
                if (lane.names[0] && Session.isClient(lane.names[0]))
                    work.show(lane.names[0], undefined)
                else
                    work.client = ""
            }
        }
        Paragraph {
            visible: root.isToday && !!Work.running
            Layout.topMargin: -Theme.tight
            text: Work.running ? "Working for " + Work.name + " since " + Format.timeOf(Work.running.startedAt) + ": unassigned time goes to it when you stop" : ""
            color: Theme.muted
        }
    }

    Loader {
        active: Settings.billing && root.isToday
        visible: !!(item as OverdueLine)?.isLate
        sourceComponent: OverdueLine {}
    }

    Loader {
        id: setup
        readonly property bool isOpen: root.isToday && Session.clientsReady && !Settings.setupDone
        readonly property bool isNeeded: isOpen && (Session.hasNoRules || Settings.setupStarted || monthQuery.data?.totalSeconds === 0)
        property bool isUsed: false
        onIsNeededChanged: if (isNeeded)
            isUsed = true
        active: isUsed
        visible: isOpen && !!item
        Layout.fillWidth: true
        sourceComponent: SetupCard {
            hasTime: root.total > 0 || monthQuery.data?.totalSeconds > 0
            items: root.report?.unmatched ?? []
        }
    }

    GridLayout {
        id: area
        readonly property real space: Math.min(root.width - 2 * root.margin, root.maximumWidth)
        readonly property real side: root.wide ? Math.round((space - Theme.gap) * 0.38) : space
        visible: !(root.isEmpty && setup.visible && Session.hasNoRules)
        Layout.fillWidth: true
        columns: root.wide ? 2 : 1
        columnSpacing: Theme.gap
        rowSpacing: Theme.gap

        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: root.wide ? area.space - area.side - Theme.gap : area.space
            Layout.alignment: Qt.AlignTop
            Layout.fillHeight: root.isEmpty
            spacing: Theme.gap
            Card {
                visible: root.isEmpty
                Layout.fillHeight: true
                EmptyState {
                    minimumHeight: 240
                    glyph: root.isToday ? "timer" : "calendar"
                    title: root.isToday ? "No recorded time yet" : "Nothing recorded on " + Format.shortDate(Session.date)
                    detail: !root.isToday ? "" : Tracking.isRecording ? "Keep working. Your time appears here within a minute." : Tracking.kind === "away" ? "Recording starts with your first input." : ""
                    action: root.openDay ? "Review " + Session.nameOfDay(root.openDay.date) + "  ·  " + root.openDay.text : root.isToday ? "" : "Go to today"
                    keys: root.openDay ? "R" : ""
                    onTriggered: root.openDay ? root.review() : Session.date = Session.today
                }
            }
            WorkList {
                id: work
                visible: !root.isEmpty
                report: root.report
                items: day.known
                dayWork: day
                shortest: Format.shortestItem
                isSettled: day.isSettled
                limit: 8
                isOneDay: true
                page: root
                from: Session.date
                to: Session.date
                onClicked: assignBar.hold()
            }
            Loader {
                active: !root.byClient && !root.isEmpty
                visible: active
                Layout.fillWidth: true
                sourceComponent: AppList {
                    apps: root.apps
                    query: appsQuery
                }
            }
        }
        ColumnLayout {
            Layout.preferredWidth: area.side
            Layout.maximumWidth: area.side
            Layout.alignment: Qt.AlignTop
            spacing: Theme.gap
            Card {
                visible: !root.isEmpty && !Session.hasNoRules && (!timeline.isLanes || !root.byClient)
                title: "Recorded time"
                DaySums {
                    dayWork: day
                    canPick: true
                    selected: work.client
                    onPicked: client => work.show(client, undefined)
                }
            }
            WeekCard {
                isShown: Session.isDrawn && !root.isBlank && root.wide && !Session.hasNoRules
            }
        }
    }
}
