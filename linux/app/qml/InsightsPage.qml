import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Page {
    id: root
    property int days: 30
    readonly property var narrative: Session.summaries[from + to]
    readonly property bool writing: Session.summarizing !== ""
    readonly property bool wide: width > 860
    property string anchor
    readonly property string to: anchor || Session.today
    readonly property string from: Format.addDays(to, 1 - days)
    readonly property bool isNow: to === Session.today

    function step(direction) {
        const next = direction === 0 ? Session.today : Format.addDays(to, direction * days)
        anchor = next >= Session.today ? "" : next
    }
    readonly property var overview: query.data
    readonly property bool isBlank: !query.ready
    readonly property string problem: query.error
    readonly property var weekdays: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    readonly property var best: [...(overview?.dayOfWeek ?? [])].sort((a, b) => b.avgProductiveSeconds - a.avgProductiveSeconds)[0]
    readonly property bool isEmpty: overview !== undefined && overview.daysWithData === 0

    function openSlot(cell) {
        const days = [...(overview?.dailyTrend ?? [])].reverse()
        const last = days.find(day => day.totalSeconds > 0 && (Format.parse(day.date).getDay() + 6) % 7 === cell.weekday - 1)
        if (last)
            Session.momentRequested(last.date, String(cell.hour).padStart(2, "0") + ":00")
    }

    function perDay(value) {
        return overview?.daysWithData ? value / overview.daysWithData : 0
    }

    Query {
        id: query
        live: root.isNow
        path: Session.range("/api/insights/overview", root.from, root.to)
    }

    PageHeader {
        title: "Insights"
        detail: Format.shortDate(root.from) + " – " + Format.shortDate(root.to)
        Segmented {
            options: [7, 30, 90].map(days => ({
                        label: days + " days",
                        value: String(days)
                    }))
            value: String(root.days)
            onPicked: value => root.days = Number(value)
        }
        DateNavigator {
            isNow: root.isNow
            nowLabel: "Now"
            onStepped: direction => root.step(direction)
        }
    }

    Card {
        visible: root.isEmpty || !query.ready
        Layout.fillWidth: true
        EmptyState {
            minimumHeight: 240
            title: root.isEmpty ? "Nothing recorded in this period" : query.error || "Loading…"
            detail: root.isEmpty ? "Insights need at least one day of tracked time." : ""
        }
    }

    Card {
        visible: !root.isEmpty && query.ready
        Layout.fillWidth: true
        GridLayout {
            Layout.fillWidth: true
            columns: root.wide ? 4 : 2
            rowSpacing: 20
            uniformCellWidths: true
            Repeater {
                model: root.overview ? [
                    {
                        value: Format.duration(root.perDay(root.overview.totalProductiveSeconds)),
                        label: "in focus categories per day"
                    },
                    {
                        value: Format.duration(root.perDay(root.overview.totalTrackedSeconds)),
                        label: "tracked per day"
                    },
                    {
                        value: Math.round(root.perDay(root.overview.totalContextSwitches)),
                        label: "app switches per day"
                    },
                    {
                        value: root.best && root.best.avgProductiveSeconds ? root.weekdays[root.best.weekday - 1] : "–",
                        label: "best day for focus categories"
                    }
                ] : []
                ColumnLayout {
                    id: stat
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 2
                    Label {
                        Layout.fillWidth: true
                        text: stat.modelData.value
                        font.pixelSize: 24
                        font.weight: Font.DemiBold
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: stat.modelData.label
                        color: Theme.muted
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: (Session.focusCategories.length ? "Focus categories: " + Session.focusCategories.join(", ") : "No category counts as focus") + ". Averages use the " + Format.plural(root.overview?.daysWithData ?? 0, "day", "days") + " with recorded time" + (root.overview?.dailyTrend.some(day => day.date === Session.today && day.totalSeconds > 0) ? ", today included." : ".")
                color: Theme.muted
                font.pixelSize: Theme.small
            }
            AppButton {
                text: "Change"
                hint: "Choose the focus categories"
                quiet: true
                implicitHeight: 28
                onClicked: Session.show("categories")
            }
        }
    }

    Card {
        visible: !root.isEmpty && query.ready
        Layout.fillWidth: true
        title: "Per day"
        hint: "Purple is time in focus categories"
        Item {
            id: trend
            readonly property int gutter: 30
            property int current: points.length - 1
            readonly property var points: root.overview?.dailyTrend ?? []
            readonly property real most: Math.max(3600, ...points.map(point => point.totalSeconds)) / 3600
            readonly property int hourStep: most > 8 ? 4 : most > 4 ? 2 : 1
            readonly property real longest: Math.ceil(most / hourStep) * hourStep * 3600
            Layout.fillWidth: true
            Layout.preferredHeight: 150

            function move(step) {
                const next = Math.max(0, Math.min(points.length - 1, current + step))
                bars.itemAt(next).forceActiveFocus(Qt.TabFocusReason)
                current = next
            }

            Repeater {
                model: Math.floor(trend.longest / 3600 / trend.hourStep) + 1
                Item {
                    id: hourLine
                    required property int index
                    width: trend.width
                    y: trend.height * (1 - index * trend.hourStep * 3600 / trend.longest)
                    Rectangle {
                        x: trend.gutter
                        width: parent.width - x
                        height: 1
                        color: Theme.border
                    }
                    Label {
                        anchors.verticalCenter: parent.top
                        text: hourLine.index * trend.hourStep + "h"
                        color: Theme.muted
                        font.pixelSize: Theme.small
                    }
                }
            }
            Repeater {
                id: bars
                model: Rows {
                    keys: ["date"]
                    items: trend.points
                }
                T.AbstractButton {
                    id: point
                    required property var modelData
                    required property int index
                    x: trend.gutter + index * width
                    width: (trend.width - trend.gutter) / trend.points.length
                    height: trend.height
                    readonly property string summary: Qt.formatDate(Format.parse(modelData.date), "ddd d MMM") + "   " + Format.duration(modelData.productiveSeconds) + " in focus categories, " + Format.duration(modelData.totalSeconds) + " tracked"
                    focusPolicy: index === Math.min(trend.current, trend.points.length - 1) ? Qt.TabFocus : Qt.NoFocus
                    Accessible.name: summary
                    Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Left || event.key === Qt.Key_Right
                    Keys.onLeftPressed: trend.move(-1)
                    Keys.onRightPressed: trend.move(1)
                    onClicked: {
                        Session.date = modelData.date
                        Session.show("today")
                    }
                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                    }
                    FocusRing {
                        control: point
                        anchors.margins: 0
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.max(2, Math.min(28, parent.width - 3))
                        height: point.modelData.totalSeconds / trend.longest * parent.height
                        visible: height >= 1
                        radius: 2
                        color: point.hovered ? Theme.strongBorder : Theme.hover
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: point.modelData.productiveSeconds / trend.longest * trend.height
                            radius: 2
                            color: Theme.category("Code")
                        }
                    }
                    Hint {
                        visible: point.hovered || point.visualFocus
                        delay: 100
                        text: point.summary
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Label {
                Layout.leftMargin: trend.gutter
                Layout.fillWidth: true
                text: Format.shortDate(root.from)
                color: Theme.muted
                font.pixelSize: Theme.small
            }
            Label {
                text: root.isNow ? "Today" : Format.shortDate(root.to)
                color: Theme.muted
                font.pixelSize: Theme.small
            }
        }
    }

    ClientDays {
        visible: !root.isEmpty && query.ready && !Session.hasNoRules
        Layout.fillWidth: true
        from: root.from
        to: root.to
        live: root.isNow
        tracked: root.overview?.totalTrackedSeconds ?? 0
    }

    GridLayout {
        visible: !root.isEmpty && query.ready
        Layout.fillWidth: true
        columns: root.wide ? 2 : 1
        columnSpacing: Theme.gap
        rowSpacing: Theme.gap
        uniformCellWidths: true

        Card {
            id: heat
            readonly property var cells: root.overview?.heatmap ?? []
            property int current: 9
            property int wanted: -1
            function move(days, hours) {
                const next = current + days * 24 + hours
                if (next < 0 || next >= 168 || Math.floor(next / 24) !== Math.floor(current / 24) + days)
                    return
                current = next
                wanted = next
            }
            readonly property real strongest: Math.max(1, ...cells.map(cell => cell.productiveSeconds))
            Layout.fillWidth: true
            Layout.fillHeight: true
            title: "Focus categories by hour"
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Repeater {
                    model: 7
                    RowLayout {
                        id: line
                        required property int index
                        Layout.fillWidth: true
                        spacing: 3
                        Label {
                            Layout.preferredWidth: 32
                            text: root.weekdays[line.index]
                            color: Theme.muted
                            font.pixelSize: Theme.small
                        }
                        Repeater {
                            model: Rows {
                                keys: ["hour"]
                                items: heat.cells.filter(cell => cell.weekday === line.index + 1)
                            }
                            T.AbstractButton {
                                id: cell
                                required property var modelData
                                required property int index
                                readonly property bool isEmpty: modelData.totalSeconds === 0
                                readonly property string summary: root.weekdays[line.index] + " " + String(modelData.hour).padStart(2, "0") + ":00   " + Format.duration(modelData.productiveSeconds) + " in focus categories" + (isEmpty ? "" : "\nOpens the last " + root.weekdays[line.index])
                                readonly property bool isWanted: index >= 0 && line.index * 24 + index === heat.wanted
                                onIsWantedChanged: if (isWanted)
                                    forceActiveFocus(Qt.TabFocusReason)
                                focusPolicy: line.index * 24 + index === heat.current ? Qt.TabFocus : Qt.NoFocus
                                Accessible.name: summary
                                Keys.onShortcutOverride: event => event.accepted = [Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down].includes(event.key)
                                Keys.onLeftPressed: heat.move(0, -1)
                                Keys.onRightPressed: heat.move(0, 1)
                                Keys.onUpPressed: heat.move(-1, 0)
                                Keys.onDownPressed: heat.move(1, 0)
                                onClicked: if (!isEmpty)
                                    root.openSlot(modelData)
                                Layout.fillWidth: true
                                Layout.preferredHeight: 18
                                background: Rectangle {
                                    radius: 2
                                    color: Theme.raised
                                    FocusRing {
                                        control: cell
                                    }
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: 2
                                    color: Theme.category("Code")
                                    opacity: cell.modelData.productiveSeconds / heat.strongest
                                }
                                HoverHandler {
                                    enabled: !cell.isEmpty
                                    cursorShape: Qt.PointingHandCursor
                                }
                                Hint {
                                    visible: cell.visualFocus || cell.hovered && !cell.isEmpty
                                    delay: 100
                                    text: cell.summary
                                }
                            }
                        }
                    }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 16
                    Repeater {
                        model: [0, 6, 12, 18]
                        Label {
                            required property int modelData
                            x: 35 + (parent.width - 35) * modelData / 24
                            text: String(modelData).padStart(2, "0") + ":00"
                            color: Theme.muted
                            font.pixelSize: Theme.small
                        }
                    }
                }
            }
            Item {
                Layout.fillHeight: true
            }
        }

        Card {
            id: mix
            readonly property var rows: (root.overview?.categoryBreakdown ?? []).slice(0, 7)
            readonly property var before: {
                const map = {}
                for (const entry of root.overview?.categoryBreakdownPriorPeriod ?? [])
                    map[entry.category] = entry.percent
                return map
            }
            readonly property bool comparable: Object.keys(before).length > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            title: "Categories"
            hint: comparable ? "Change against the " + root.days + " days before, in points" : ""
            spacing: 10
            Repeater {
                model: mix.rows
                RowLayout {
                    id: part
                    required property var modelData
                    readonly property int change: modelData.percent - (mix.before[modelData.category] ?? 0)
                    Layout.fillWidth: true
                    spacing: 12
                    Label {
                        Layout.preferredWidth: 120
                        text: part.modelData.category
                    }
                    Bar {
                        Layout.fillWidth: true
                        value: part.modelData.totalSeconds / mix.rows[0].totalSeconds
                        fill: Theme.category(part.modelData.category)
                    }
                    Label {
                        visible: mix.comparable
                        Layout.preferredWidth: 32
                        horizontalAlignment: Text.AlignRight
                        HoverHandler {
                            id: changeHover
                        }
                        Hint {
                            visible: changeHover.hovered
                            text: part.modelData.percent + "% now, " + (mix.before[part.modelData.category] ?? 0) + "% before"
                        }
                        text: part.change > 0 ? "+" + part.change : part.change === 0 ? "–" : "−" + -part.change
                        color: Theme.muted
                    }
                    Label {
                        Layout.preferredWidth: 70
                        horizontalAlignment: Text.AlignRight
                        text: Format.duration(part.modelData.totalSeconds)
                        color: Theme.soft
                    }
                }
            }
            Item {
                Layout.fillHeight: true
            }
        }

        Card {
            Layout.fillWidth: true
            Layout.fillHeight: true
            title: "Longest stretches in focus categories"
            spacing: 2
            Repeater {
                model: (root.overview?.longestFocusSessions ?? []).slice(0, 6)
                T.AbstractButton {
                    id: longest
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 34
                    leftPadding: 8
                    rightPadding: 8
                    focusPolicy: Qt.TabFocus
                    Accessible.name: (modelData.label || modelData.category) + ", " + Format.longDate(modelData.date) + ", " + Format.duration(modelData.durationSeconds)
                    onClicked: {
                        Session.date = modelData.date
                        Session.activityRequested(modelData.startTime)
                    }
                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                    }
                    background: Rectangle {
                        radius: Theme.controlRadius
                        color: longest.hovered ? Theme.raised : "transparent"
                        FocusRing {
                            control: longest
                        }
                    }
                    contentItem: RowLayout {
                        spacing: 10
                        AppIcon {
                            icon: Desktop.app("", longest.modelData.label ?? "").icon
                            label: longest.modelData.label || longest.modelData.category
                            tint: Theme.category(longest.modelData.category)
                        }
                        Label {
                            Layout.fillWidth: true
                            text: longest.modelData.label ? Session.appName({
                                app: longest.modelData.label
                            }) : longest.modelData.category
                        }
                        Label {
                            visible: root.width > 480
                            text: longest.modelData.category
                            color: Theme.muted
                            font.pixelSize: Theme.small
                        }
                        Label {
                            text: Format.shortDate(longest.modelData.date) + ", " + longest.modelData.startTime
                            color: Theme.muted
                        }
                        Label {
                            Layout.preferredWidth: 70
                            horizontalAlignment: Text.AlignRight
                            text: Format.duration(longest.modelData.durationSeconds)
                            color: Theme.soft
                        }
                    }
                }
            }
            EmptyState {
                visible: (root.overview?.longestFocusSessions ?? []).length === 0
                title: "No time in focus categories"
            }
            Item {
                Layout.fillHeight: true
            }
        }

        Card {
            Layout.fillWidth: true
            Layout.fillHeight: true
            title: "Most time outside focus categories"
            spacing: 0
            Repeater {
                model: (root.overview?.topDistractions ?? []).slice(0, 6)
                ItemRow {
                    required property var modelData
                    item: ({
                            app: modelData.appName,
                            bundleId: modelData.bundleId,
                            domain: modelData.domain ?? null,
                            category: modelData.category,
                            seconds: modelData.totalSeconds
                        })
                    showsCategory: true
                    onPicked: Session.menuRequested(item)
                    onActivated: Session.menuRequested(item)
                }
            }
            EmptyState {
                visible: (root.overview?.topDistractions ?? []).length === 0
                title: "Nothing here"
            }
            Item {
                Layout.fillHeight: true
            }
        }
    }

    Card {
        visible: !root.isEmpty && query.ready
        Layout.fillWidth: true
        title: "Summary"
        Label {
            Layout.fillWidth: true
            Layout.maximumWidth: 720
            wrapMode: Text.WordWrap
            lineHeight: 1.4
            color: root.narrative ? Theme.text : Theme.muted
            text: root.narrative ? [root.narrative.summary, ...[].concat(...["patterns", "wins", "watchouts"].map(key => root.narrative[key] ?? [])).map(line => "•  " + line)].join("\n\n") : "Write a short summary of this period. It sends app names, window titles and totals to Anthropic, and needs an API key on the server."
        }
        AppButton {
            text: root.writing ? "Writing…" : root.narrative ? "Write again" : "Write summary"
            enabled: !root.writing && Api.online
            onClicked: Session.summarize(root.from, root.to)
        }
    }
}
