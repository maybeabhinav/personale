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
    readonly property real clientSeconds: billable.reduce((sum, entry) => sum + entry.seconds, 0)
    readonly property alias list: work
    readonly property alias bar: assignBar
    dock: AssignBar {
        id: assignBar
        entry: work.selected
        marks: work.marks
    }
    isBlank: !reportQuery.ready
    readonly property string problem: reportQuery.error
    readonly property var groups: {
        const words = filter.text.trim().toLowerCase()
        const map = {}
        for (const client of new Set([...Session.clients, ...billable.map(entry => entry.client)]))
            if (client.toLowerCase().includes(words))
                map[client] = []
        for (const rule of Session.clientRules)
            if ([Session.label(rule.client), rule.keyword, rule.label, rule.project, rule.app].join(" ").toLowerCase().includes(words))
                map[rule.client] = [...(map[rule.client] ?? []), rule]
        return Object.entries(map).map(([client, rules]) => ({
                    client,
                    rules
                })).sort((a, b) => (a.client === Session.internalClient) - (b.client === Session.internalClient) || a.client.localeCompare(b.client))
    }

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

    function setRange(from, to) {
        const [first, last] = [Format.readDate(from.trim()), Format.readDate(to.trim())]
        const isValid = first && last && first <= last && last <= Session.today && Format.parse(last) - Format.parse(first) < 366 * 86400000
        rangeProblem.visible = !isValid
        if (isValid) {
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
        if (filter.text)
            filter.text = ""
        else
            work.back()
    }
    function focusFilter() {
        filter.forceActiveFocus()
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

    RowLayout {
        visible: root.span === "custom"
        Layout.fillWidth: true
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
            onEditingFinished: root.setRange(text, lastDay.text)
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
            onEditingFinished: root.setRange(firstDay.text, text)
        }
        Problem {
            id: rangeProblem
            visible: false
            text: "Enter two dates, at most one year apart"
        }
        Item {
            Layout.fillWidth: true
        }
    }

    Card {
        visible: root.isEmpty
        Layout.fillWidth: true
        EmptyState {
            minimumHeight: 240
            glyph: "briefcase"
            readonly property bool hasNoClients: Session.clientsReady && Session.clients.length === 0
            title: hasNoClients ? "No clients yet" : "Nothing recorded in this period"
            detail: !hasNoClients ? "" : "Add a client. Time with its name in a title or address can then count for it."
            action: hasNoClients ? "Add client" : ""
            onTriggered: Session.profileRequested("")
        }
    }

    Card {
        visible: !root.isEmpty
        Layout.fillWidth: true
        GridLayout {
            Layout.fillWidth: true
            columns: root.wide ? 2 : 1
            columnSpacing: Theme.wide
            rowSpacing: Theme.gap
            ColumnLayout {
                Layout.alignment: Qt.AlignTop
                Layout.fillWidth: !root.wide
                Layout.preferredWidth: root.wide ? 210 : -1
                Layout.maximumWidth: root.wide ? 210 : Infinity
                spacing: 0
                Label {
                    text: Format.duration(work.client ? work.total : root.clientSeconds)
                    font.pixelSize: Theme.display
                    font.weight: Theme.strong
                }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: (work.client ? Session.fullName(work.client, work.project) : "client time") + ", of " + Format.duration(root.report?.totalSeconds ?? 0) + " recorded"
                    color: Theme.muted
                }
            }
            DayChart {
                Layout.fillWidth: true
                Layout.preferredHeight: 150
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
    }

    GridLayout {
        id: area
        readonly property real space: Math.min(root.width - 2 * root.margin, root.maximumWidth)
        readonly property bool isSplit: root.wide && !root.isEmpty
        readonly property real side: isSplit ? Math.round((space - Theme.gap) * 0.46) : space
        Layout.fillWidth: true
        columns: isSplit ? 2 : 1
        columnSpacing: Theme.gap
        rowSpacing: Theme.gap
        ColumnLayout {
            visible: !root.isEmpty
            Layout.preferredWidth: area.side
            Layout.maximumWidth: area.side
            Layout.alignment: Qt.AlignTop
            spacing: Theme.gap
            ClientBars {
                visible: !root.isEmpty
                Layout.fillWidth: true
                actions: AppButton {
                    text: "Add client"
                    glyph: "plus"
                    variant: "quiet"
                    compact: true
                    onClicked: Session.profileRequested("")
                }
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
            Layout.preferredWidth: root.wide ? area.space - area.side - Theme.gap : area.space
            Layout.alignment: Qt.AlignTop
            Layout.rowSpan: root.wide ? 3 : 1
            report: root.report
            page: root
            from: root.from
            to: root.to
            period: root.period
            limit: 8
            onClicked: assignBar.hold()
        }
        Card {
            visible: Session.clients.length > 0 || Session.clientRules.length > 0
            Layout.preferredWidth: area.side
            Layout.maximumWidth: area.side
            Layout.alignment: Qt.AlignTop
            title: "Rules"
            hint: Session.clientRules.length || ""
            spacing: Theme.snug
            actions: [
                Field {
                    id: filter
                    glyph: "search"
                    placeholderText: "Filter"
                    implicitWidth: 130
                    compact: true
                    Accessible.name: "Filter rules"
                },
                AppButton {
                    text: "Add rule"
                    glyph: "plus"
                    variant: "quiet"
                    compact: true
                    onClicked: Session.assignRequested({
                        app: "",
                        detail: ""
                    })
                }
            ]
            Repeater {
                model: root.groups
                RowLayout {
                    id: group
                    required property var modelData
                    readonly property bool isClient: modelData.client !== Session.internalClient
                    Layout.fillWidth: true
                    spacing: Theme.gap
                    Swatch {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: (Theme.smallHeight - height) / 2
                        tint: Session.clientColor(group.modelData.client)
                    }
                    AppButton {
                        id: name
                        Layout.alignment: Qt.AlignTop
                        Layout.preferredWidth: 116
                        text: Session.label(group.modelData.client)
                        leftPadding: 0
                        compact: true
                        variant: "quiet"
                        enabled: group.isClient
                        opacity: 1
                        hint: "Edit " + group.modelData.client
                        contentItem: Label {
                            text: name.text
                            color: name.hovered ? Theme.text : Theme.soft
                            verticalAlignment: Text.AlignVCenter
                        }
                        onClicked: Session.profileRequested(group.modelData.client)
                    }
                    Label {
                        visible: group.modelData.rules.length === 0
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: Theme.tight
                        Layout.fillWidth: true
                        text: Session.hasRulesAnswer ? "Only time set by hand" : "–"
                        color: Theme.muted
                    }
                    Flow {
                        visible: group.modelData.rules.length > 0
                        Layout.fillWidth: true
                        spacing: Theme.snug
                        Repeater {
                            model: group.modelData.rules
                            AppButton {
                                required property var modelData
                                compact: true
                                hint: "Edit this rule"
                                width: Math.min(implicitWidth, parent.width)
                                text: (modelData.scope ? Format.sentence(Rules.textOf(modelData)) : modelData.keyword) + (modelData.project ? " → " + modelData.project : "") + (modelData.app ? " in " + Session.appName({
                                        app: modelData.app,
                                        bundleId: modelData.app
                                    }) : "")
                                onClicked: Session.ruleOpened(modelData)
                            }
                        }
                    }
                }
            }
            Places {
                visible: !filter.text && names.length > 0
                Layout.fillWidth: true
                Layout.topMargin: Theme.gap
            }
            EmptyState {
                visible: Session.hasNoRules || (filter.text && root.groups.length === 0)
                minimumHeight: 90
                title: filter.text ? "No match" : "No rules yet"
                detail: filter.text ? "" : "A rule says: when a title or address contains these words, the time belongs to this client."
            }
        }
        Item {
            visible: root.wide
            Layout.fillHeight: true
        }
    }
}
