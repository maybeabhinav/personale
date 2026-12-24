import QtQuick
import QtQuick.Layouts

Page {
    id: root
    property string span: "month"
    property string anchor
    property string customFrom: Format.addDays(Session.today, -13)
    property string customTo: Session.today
    readonly property bool wide: width > 860
    readonly property bool roomy: width > 1400
    readonly property string from: span === "custom" ? customFrom : start(anchor || Session.today)
    readonly property string to: {
        if (span === "custom")
            return customTo
        const last = Format.addDays(shift(from, 1), -1)
        return last > Session.today ? Session.today : last
    }
    readonly property bool isNow: span === "custom" ? to === Session.today : from === start(Session.today)
    readonly property string period: span === "day" ? (isNow ? "Today" : Format.longDate(from)) : span === "custom" ? Format.shortDate(from) + " – " + Format.shortDate(to) : span === "week" ? Format.shortDate(from) + " – " + Format.shortDate(Format.addDays(from, 6)) : Qt.formatDate(Format.parse(from), span === "month" ? "MMMM yyyy" : "yyyy")
    readonly property var report: reportQuery.data
    readonly property var billable: (report?.clients ?? []).filter(entry => entry.client !== Session.internalClient)
    readonly property real clientSeconds: billable.reduce((sum, entry) => sum + entry.seconds, 0)
    readonly property alias list: work
    readonly property bool isBlank: !reportQuery.ready
    readonly property string problem: reportQuery.error
    readonly property var groups: {
        const words = filter.text.trim().toLowerCase()
        const map = {}
        for (const client of new Set([...Session.clients, ...billable.map(entry => entry.client)]))
            if (client.toLowerCase().includes(words))
                map[client] = []
        for (const rule of Session.clientRules)
            if ([Session.label(rule.client), rule.keyword, rule.project, rule.app].join(" ").toLowerCase().includes(words))
                map[rule.client] = [...(map[rule.client] ?? []), rule]
        return Object.entries(map).map(([client, rules]) => ({
                    client,
                    rules
                })).sort((a, b) => (a.client === Session.internalClient) - (b.client === Session.internalClient) || a.client.localeCompare(b.client))
    }

    function start(date) {
        if (span === "month")
            return date.slice(0, 8) + "01"
        if (span === "year")
            return date.slice(0, 5) + "01-01"
        return span === "week" ? Format.addDays(date, -((Format.parse(date).getDay() + 6) % 7)) : date
    }

    function shift(date, count) {
        const day = Format.parse(date)
        if (span === "month")
            day.setMonth(day.getMonth() + count)
        else if (span === "year")
            day.setFullYear(day.getFullYear() + count)
        else
            day.setDate(day.getDate() + count * (span === "week" ? 7 : 1))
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
            work.client = ""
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

    PageHeader {
        title: "Clients"
        detail: root.period
        ViewSwitch {}
        ExportButton {
            visible: root.billable.length > 0 && work.client !== Session.internalClient
            from: root.from
            to: root.to
            period: root.period
            client: work.client
            project: work.project
        }
        Segmented {
            options: [
                {
                    label: "Day",
                    value: "day"
                },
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
        DateNavigator {
            isNow: root.isNow
            nowLabel: "Now"
            onStepped: direction => root.step(direction)
        }
    }

    RowLayout {
        visible: root.span === "custom"
        Layout.fillWidth: true
        spacing: 8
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
        Label {
            id: rangeProblem
            Layout.fillWidth: true
            visible: false
            text: "Enter two dates, at most one year apart"
            color: Theme.destructive
        }
        Item {
            Layout.fillWidth: true
        }
    }

    GridLayout {
        Layout.fillWidth: true
        columns: root.roomy ? 3 : root.wide ? 2 : 1
        columnSpacing: Theme.gap
        rowSpacing: Theme.gap
        uniformCellWidths: true
        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            spacing: Theme.gap
            ClientBars {
                hint: root.report?.totalSeconds ? Format.duration(root.clientSeconds) + " of " + Format.duration(root.report.totalSeconds) : ""
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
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
            OpenMonths {
                visible: Session.clients.length > 0
                Layout.fillWidth: true
            }
        }
        WorkList {
            id: work
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            Layout.rowSpan: root.wide && !root.roomy ? 3 : 1
            report: root.report
            page: root
            from: root.from
            to: root.to
            period: root.period
            limit: Math.max(10, Math.floor((root.height - 230) / 48))
        }
        Card {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            title: "Rules"
            hint: Session.clientRules.length || ""
            spacing: 14
            actions: [
                Field {
                    id: filter
                    glyph: "search"
                    placeholderText: "Filter"
                    implicitWidth: Math.min(180, root.width * 0.3)
                    implicitHeight: 28
                    Accessible.name: "Filter rules"
                },
                AppButton {
                    text: "Add client"
                    quiet: true
                    visible: root.width > 640
                    implicitHeight: 28
                    onClicked: Session.profileRequested("")
                },
                AppButton {
                    text: "Add rule"
                    glyph: "plus"
                    implicitHeight: 28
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
                    Layout.fillWidth: true
                    spacing: 12
                    Rectangle {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 9
                        implicitWidth: 8
                        implicitHeight: 8
                        radius: 4
                        color: Session.clientColor(group.modelData.client)
                    }
                    Label {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 5
                        Layout.preferredWidth: Math.min(130, root.width * 0.2)
                        text: Session.label(group.modelData.client)
                        font.weight: Font.Medium
                        HoverHandler {
                            id: nameHover
                        }
                        Hint {
                            visible: nameHover.hovered && parent.truncated
                            text: group.modelData.client
                        }
                    }
                    AppButton {
                        Layout.alignment: Qt.AlignTop
                        opacity: enabled ? 1 : 0
                        enabled: group.modelData.client !== Session.internalClient
                        glyph: "pencil"
                        quiet: true
                        implicitHeight: 26
                        implicitWidth: 26
                        hint: "Name, rates, hours per month, archive"
                        onClicked: Session.profileRequested(group.modelData.client)
                    }
                    Label {
                        visible: group.modelData.rules.length === 0
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 5
                        Layout.fillWidth: true
                        text: "No rules, only time set by hand"
                        color: Theme.muted
                    }
                    Flow {
                        visible: group.modelData.rules.length > 0
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: group.modelData.rules
                            AppButton {
                                required property var modelData
                                implicitHeight: 26
                                font.pixelSize: Theme.small
                                glyph: "tag"
                                hint: "Edit this rule"
                                width: Math.min(implicitWidth, parent.width)
                                text: modelData.keyword + (modelData.project ? " → " + modelData.project : "") + (modelData.app ? " in " + Session.appName({
                                        app: modelData.app,
                                        bundleId: modelData.app
                                    }) : "")
                                onClicked: Session.ruleOpened(modelData)
                            }
                        }
                    }
                }
            }
            EmptyState {
                visible: Session.hasNoRules || (filter.text && root.groups.length === 0)
                title: filter.text ? "No match" : "No rules yet"
                detail: filter.text ? "" : "A rule says: when a title or address contains these words, the time belongs to this client."
            }
        }
        Item {
            visible: root.wide && !root.roomy
            Layout.fillHeight: true
        }
    }

    ClientDays {
        visible: root.span !== "day" && root.billable.length > 0
        Layout.fillWidth: true
        from: root.from
        to: root.to
        live: root.isNow
        client: work.client === Session.internalClient ? "" : work.client
    }
}
