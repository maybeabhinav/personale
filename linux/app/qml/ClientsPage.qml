import QtQuick
import QtQuick.Layouts

Page {
    id: root
    property string span: "month"
    property string anchor
    property string customFrom: Format.addDays(Session.today, -13)
    property string customTo: Session.today
    readonly property bool wide: width > 860
    readonly property bool isTight: Settings.billing && width < 480
    readonly property string from: span === "custom" ? customFrom : start(anchor || Session.today)
    readonly property string to: {
        if (span === "custom")
            return customTo
        const last = Format.addDays(shift(from, 1), -1)
        return last > Session.today ? Session.today : last
    }
    readonly property bool isNow: span === "custom" ? to === Session.today : from === start(Session.today)
    readonly property string period: span === "custom" ? Format.shortDate(from) + " – " + Format.shortDate(to) : span === "week" ? Format.shortDate(from) + " – " + Format.shortDate(Format.addDays(from, 6)) : Qt.formatDate(Format.parse(from), span === "month" ? "MMMM yyyy" : "yyyy")
    readonly property var report: reportQuery.data
    readonly property var billable: (report?.clients ?? []).filter(entry => entry.client !== Session.internalClient)
    readonly property alias list: work
    readonly property alias bar: assignBar
    dock: AssignBar {
        id: assignBar
        entry: work.selected
        marks: work.marks
    }
    isBlank: !reportQuery.ready
    readonly property string problem: reportQuery.error
    readonly property bool isEmpty: report !== undefined && !report.totalSeconds

    function start(date) {
        if (span === "month")
            return date.slice(0, 8) + "01"
        if (span === "year")
            return date.slice(0, 5) + "01-01"
        return Format.week(date)
    }

    function shift(date, count) {
        const day = Format.parse(date)
        if (span === "month")
            day.setMonth(day.getMonth() + count)
        else if (span === "year")
            day.setFullYear(day.getFullYear() + count)
        else
            day.setDate(day.getDate() + count * 7)
        return Format.iso(day)
    }

    function setRange() {
        const [first, last] = [firstDay, lastDay].map(field => Format.readDate(field.text.trim()))
        firstDay.isWrong = !first || first > Session.today
        lastDay.isWrong = !last || last > Session.today || last < first
        const isLong = !firstDay.isWrong && !lastDay.isWrong && Format.parse(last) - Format.parse(first) >= 366 * 86400000
        rangeProblem.text = firstDay.isWrong || lastDay.isWrong ? "Use dates like " + Session.today + ", the earlier one first." : isLong ? "Choose at most one year." : ""
        if (!rangeProblem.text) {
            customFrom = first
            customTo = last
        }
    }

    function step(direction) {
        if (span === "custom") {
            const days = Math.round((Format.parse(customTo) - Format.parse(customFrom)) / 86400000) + 1
            const wanted = direction === 0 ? Session.today : Format.addDays(customTo, direction * days)
            const last = wanted > Session.today ? Session.today : wanted
            customFrom = Format.addDays(last, 1 - days)
            customTo = last
            return
        }
        const next = direction === 0 ? Session.today : shift(from, direction)
        anchor = next > Session.today || start(next) === start(Session.today) ? "" : next
    }

    function showWork() {
        if (!wide)
            Qt.callLater(() => contentY = Math.max(0, Math.min(contentHeight - height, work.mapToItem(contentItem, 0, 0).y - 20)))
    }

    function openClient(client) {
        work.project = undefined
        work.client = client
        showWork()
    }
    function openMonth(month) {
        span = "month"
        anchor = month === start(Session.today) ? "" : month
        work.project = undefined
        work.client = ""
        landing.start()
        showWork()
    }
    function back() {
        work.back()
    }

    onContentHeightChanged: if (landing.running)
        showWork()
    Timer {
        id: landing
        interval: 800
    }
    Connections {
        target: Session
        function onClientRenamed(from, to) {
            if (work.client === from)
                work.client = to
        }
    }
    Query {
        id: reportQuery
        live: root.isNow
        path: Session.range("/api/clients/report", root.from, root.to, {
            unmatchedLimit: 200
        })
    }

    header: PageHeader {
        title: "Clients"
        detail: root.period
        isTimed: true
        isNow: root.isNow
        nowLabel: "Now"
        onStepped: direction => root.step(direction)
        ViewSwitch {
            visible: Settings.billing
            compact: root.isTight
        }
        Segmented {
            compact: root.isTight
            options: [
                {
                    label: "Week",
                    value: "week"
                },
                {
                    label: "Month",
                    value: "month"
                },
                {
                    label: "Year",
                    value: "year"
                },
                {
                    label: "Range",
                    value: "custom"
                }
            ]
            value: root.span
            onPicked: value => root.span = value
        }
        ExportButton {
            compact: root.isTight
            enabled: root.billable.length > 0 && work.client !== Session.internalClient
            from: root.from
            to: root.to
            period: root.period
            client: work.client
            project: work.project
            clients: root.billable.map(entry => entry.client)
        }
    }

    ColumnLayout {
        visible: root.span === "custom"
        Layout.fillWidth: true
        spacing: Theme.snug
        RowLayout {
            spacing: Theme.snug
            Label {
                text: "From"
                color: Theme.soft
            }
            Field {
                id: firstDay
                implicitWidth: 110
                text: root.customFrom
                Accessible.name: "First day"
                onEditingFinished: root.setRange()
            }
            Label {
                text: "to"
                color: Theme.soft
            }
            Field {
                id: lastDay
                implicitWidth: 110
                text: root.customTo
                Accessible.name: "Last day"
                onEditingFinished: root.setRange()
            }
        }
        Problem {
            id: rangeProblem
        }
    }

    GridLayout {
        id: area
        readonly property bool isSplit: root.wide && !root.isEmpty
        /** The chart is under the shorter column. */
        readonly property int chartColumn: isSplit && bars.rows.length > 9 ? 1 : 0
        readonly property real space: Math.min(root.width - 2 * root.margin, root.maximumWidth)
        readonly property real side: isSplit ? Math.round((space - Theme.gap) * 0.46) : space
        Layout.fillWidth: true
        columns: isSplit ? 2 : 1
        columnSpacing: Theme.gap
        rowSpacing: Theme.gap
        ColumnLayout {
            Layout.row: 0
            Layout.column: 0
            Layout.rowSpan: area.chartColumn ? 3 : 1
            Layout.preferredWidth: area.side
            Layout.maximumWidth: area.side
            Layout.alignment: Qt.AlignTop
            spacing: Theme.gap
            ClientBars {
                id: bars
                Layout.fillWidth: true
                report: root.report
                selected: work.client
                project: work.project
                monthly: root.span === "month"
                from: root.from
                to: root.to
                onPicked: (client, project) => {
                    work.show(client, project)
                    if (work.client)
                        root.showWork()
                }
            }
            Loader {
                active: Settings.billing && Session.clients.length > 0
                visible: active
                Layout.fillWidth: true
                sourceComponent: OpenMonths {}
            }
        }
        WorkList {
            id: work
            visible: !root.isEmpty
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            Layout.row: area.isSplit ? 0 : 1
            Layout.column: area.isSplit ? 1 : 0
            Layout.rowSpan: area.isSplit && area.chartColumn === 0 ? 3 : 1
            report: root.report
            page: root
            from: root.from
            to: root.to
            period: root.period
            limit: 8
            onClicked: assignBar.hold()
            summary: [
                RowLayout {
                    visible: monthly.wanted > 0
                    Layout.fillWidth: true
                    Label {
                        Layout.fillWidth: true
                        text: Format.duration(monthly.seconds) + " of " + monthly.wanted / 3600 + "h per month"
                        color: Theme.muted
                    }
                    Label {
                        text: bars.isThisMonth ? bars.pace(monthly.seconds, monthly.wanted) : Format.percent(monthly.seconds, monthly.wanted)
                        color: Theme.soft
                    }
                },
                Bar {
                    id: monthly
                    readonly property real wanted: bars.wantedOf(work.client)
                    readonly property real seconds: bars.clientSeconds(work.client)
                    visible: wanted > 0
                    Layout.fillWidth: true
                    value: seconds / Math.max(1, wanted)
                    fill: seconds > wanted ? Theme.destructive : Session.clientColor(work.client)
                    Rectangle {
                        visible: bars.isThisMonth
                        x: Math.round(parent.width * bars.expected) - 1
                        y: -Theme.tight
                        width: Theme.ring
                        height: parent.height + 2 * Theme.tight
                        radius: Theme.line
                        color: Theme.soft
                    }
                },
                RuleChips {
                    Layout.fillWidth: true
                    client: work.client
                    rules: Session.clientRules.filter(rule => rule.client === work.client && (work.project === undefined || (rule.project ?? "") === work.project))
                    canAdd: true
                }
            ]
        }
        Card {
            visible: !root.isEmpty
            Layout.row: area.isSplit ? 1 : 2
            Layout.column: area.chartColumn
            Layout.fillWidth: true
            Layout.maximumWidth: area.chartColumn ? Infinity : area.side
            Layout.alignment: Qt.AlignTop
            title: chart.byMonth ? "Recorded per month" : "Recorded per day"
            hint: work.client ? Session.fullName(work.client, work.project) : ""
            DayChart {
                id: chart
                Layout.fillWidth: true
                Layout.preferredHeight: 160
                from: root.from
                to: root.to
                live: root.isNow
                client: work.client
                project: work.project
                onPicked: date => {
                    Session.date = date
                    Session.show("today")
                }
            }
        }
        Item {
            visible: area.isSplit
            Layout.row: 2
            Layout.column: area.chartColumn
            Layout.fillHeight: true
        }
    }
}
