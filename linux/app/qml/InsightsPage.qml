import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Page {
    id: root
    property int days: 30
    property string by: "focus"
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
    isBlank: !query.ready
    readonly property string problem: query.error
    readonly property var weekdays: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    readonly property var best: [...(overview?.dayOfWeek ?? [])].sort((a, b) => b.avgProductiveSeconds - a.avgProductiveSeconds)[0]
    readonly property bool isEmpty: overview !== undefined && overview.daysWithData === 0

    function openSlot(cell) {
        const days = [...(overview?.dailyTrend ?? [])].reverse()
        const last = days.find(day => day.totalSeconds > 0 && (Format.parse(day.date).getDay() + 6) % 7 === cell.weekday - 1)
        if (!last)
            return
        const start = Format.parse(cell.hour < Settings.dayStartHour ? Format.addDays(last.date, 1) : last.date)
        start.setHours(cell.hour)
        Session.momentRequested(last.date, start.toISOString())
    }

    function perDay(value) {
        return overview?.daysWithData ? value / overview.daysWithData : 0
    }

    Query {
        id: query
        live: root.isNow
        path: Session.range("/api/insights/overview", root.from, root.to)
    }

    header: PageHeader {
        title: "Insights"
        detail: Format.shortDate(root.from) + " – " + Format.shortDate(root.to)
        isTimed: true
        isNow: root.isNow
        nowLabel: "Now"
        onStepped: direction => root.step(direction)
        Segmented {
            options: [7, 30, 90].map(days => ({
                        label: days + " days",
                        value: String(days)
                    }))
            value: String(root.days)
            onPicked: value => root.days = Number(value)
        }
    }

    Card {
        visible: root.isEmpty
        Layout.fillWidth: true
        EmptyState {
            minimumHeight: 240
            glyph: "sparkles"
            title: "Nothing recorded in this period"
            detail: "Insights need at least one day of recorded time."
        }
    }

    Card {
        visible: !root.isEmpty
        Layout.fillWidth: true
        spacing: Theme.loose
        GridLayout {
            Layout.fillWidth: true
            columns: root.wide ? 4 : 2
            rowSpacing: Theme.pad
            uniformCellWidths: true
            Repeater {
                model: root.overview ? [
                    {
                        value: Format.duration(root.perDay(root.overview.totalTrackedSeconds)),
                        label: "recorded per day (" + Format.plural(root.overview.daysWithData, "day", "days") + ")"
                    },
                    {
                        value: Format.duration(root.perDay(root.overview.totalProductiveSeconds)),
                        label: "in focus categories per day"
                    },
                    {
                        value: root.best && root.best.avgProductiveSeconds ? root.weekdays[root.best.weekday - 1] : "–",
                        label: "best day for focus categories"
                    },
                    {
                        value: Math.round(root.perDay(root.overview.totalContextSwitches)),
                        label: "app switches per day"
                    }
                ] : []
                ColumnLayout {
                    id: stat
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 0
                    Label {
                        Layout.fillWidth: true
                        text: stat.modelData.value
                        font.pixelSize: Theme.title
                        font.weight: Theme.strong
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
            spacing: Theme.gap
            Segmented {
                compact: true
                options: [["focus", "Focus categories"], ["categories", "All categories"]].map(([value, label]) => ({
                            value,
                            label
                        }))
                value: root.by
                onPicked: value => root.by = value
            }
            Item {
                Layout.fillWidth: true
            }
            AppButton {
                text: "Edit categories"
                hint: "Choose which categories count as focus"
                variant: "quiet"
                compact: true
                onClicked: Session.focusCategoriesRequested()
            }
        }
        DayChart {
            Layout.fillWidth: true
            Layout.preferredHeight: 200 + (visibleChildren.length > 1 ? Theme.rowHeight : 0)
            by: root.by
            from: root.from
            to: root.to
            live: root.isNow
            hasLegend: true
            trend: root.overview?.dailyTrend ?? []
            onPicked: date => {
                Session.date = date
                Session.show("today")
            }
        }
    }

    GridLayout {
        visible: !root.isEmpty
        Layout.fillWidth: true
        columns: root.wide ? 2 : 1
        columnSpacing: Theme.gap
        rowSpacing: Theme.gap
        uniformCellWidths: true

        Card {
            id: heat
            readonly property var cells: root.overview?.heatmap ?? []
            property int current: 9
            readonly property int nameWidth: Theme.sized(32)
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
                spacing: Theme.tight
                Repeater {
                    model: 7
                    RowLayout {
                        id: line
                        required property int index
                        Layout.fillWidth: true
                        spacing: Theme.tight
                        Label {
                            Layout.preferredWidth: heat.nameWidth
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
                                Layout.preferredHeight: 20
                                background: Rectangle {
                                    radius: Theme.innerRadius
                                    color: Theme.raised
                                    FocusRing {
                                        control: cell
                                    }
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: Theme.innerRadius
                                    color: Theme.accent
                                    opacity: cell.modelData.productiveSeconds / heat.strongest
                                }
                                HoverHandler {
                                    enabled: !cell.isEmpty
                                    cursorShape: Qt.PointingHandCursor
                                }
                                Hint {
                                    visible: cell.visualFocus || cell.hovered && !cell.isEmpty
                                    delay: Theme.markHintDelay
                                    text: cell.summary
                                }
                            }
                        }
                    }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Theme.icon
                    Repeater {
                        model: [0, 6, 12, 18]
                        Label {
                            required property int modelData
                            x: heat.nameWidth + Theme.tight + (parent.width - heat.nameWidth - Theme.tight) * modelData / 24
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
            readonly property var all: root.overview?.categoryBreakdown ?? []
            property bool showsAll: false
            readonly property var rows: showsAll || all.length <= 8 ? all : all.slice(0, 7)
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
            hint: comparable ? "Share, and change against the " + root.days + " days before" : ""
            spacing: Theme.gap
            Repeater {
                model: mix.rows
                RowLayout {
                    id: part
                    required property var modelData
                    readonly property int change: modelData.percent - (mix.before[modelData.category] ?? 0)
                    Layout.fillWidth: true
                    spacing: Theme.gap
                    Label {
                        Layout.preferredWidth: Theme.sized(120)
                        text: part.modelData.category
                    }
                    Bar {
                        Layout.fillWidth: true
                        value: part.modelData.totalSeconds / mix.rows[0].totalSeconds
                        fill: Theme.category(part.modelData.category)
                    }
                    Label {
                        Layout.preferredWidth: Theme.sized(32)
                        horizontalAlignment: Text.AlignRight
                        text: part.modelData.percent + "%"
                        color: Theme.soft
                    }
                    Label {
                        visible: mix.comparable
                        Layout.preferredWidth: Theme.sized(24)
                        horizontalAlignment: Text.AlignRight
                        text: part.change > 0 ? "+" + part.change : part.change === 0 ? "–" : "−" + -part.change
                        color: Theme.muted
                    }
                    Label {
                        Layout.preferredWidth: Theme.figureWidth
                        horizontalAlignment: Text.AlignRight
                        text: Format.duration(part.modelData.totalSeconds)
                        color: Theme.soft
                    }
                }
            }
            AppButton {
                visible: mix.all.length > 8
                Layout.fillWidth: true
                variant: "quiet"
                compact: true
                text: mix.showsAll ? "Show less" : "Show all " + mix.all.length
                onClicked: mix.showsAll = !mix.showsAll
            }
            Item {
                Layout.fillHeight: true
            }
        }

        Card {
            Layout.fillWidth: true
            Layout.fillHeight: true
            title: "Longest stretches in focus categories"
            spacing: 0
            Repeater {
                model: (root.overview?.longestFocusSessions ?? []).slice(0, 6)
                RowButton {
                    id: longest
                    required property var modelData
                    Accessible.name: (modelData.label || modelData.category) + ", " + Format.longDate(modelData.date) + ", " + Format.duration(modelData.durationSeconds)
                    onClicked: {
                        Session.date = modelData.date
                        Session.activityRequested(modelData.startTime)
                    }
                    contentItem: RowLayout {
                        spacing: Theme.gap
                        AppIcon {
                            icon: Desktop.app("", longest.modelData.label ?? "", Desktop.applications).icon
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
                            Layout.preferredWidth: Theme.figureWidth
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
                title: "All time is in focus categories"
            }
            Item {
                Layout.fillHeight: true
            }
        }
    }

    Card {
        visible: !root.isEmpty
        Layout.fillWidth: true
        title: "Summary"
        actions: AppButton {
            text: root.writing ? "Writing…" : root.narrative ? "Write again" : "Write summary"
            compact: true
            enabled: !root.writing && Api.online
            onClicked: Session.summarize(root.from, root.to)
        }
        Label {
            Layout.fillWidth: true
            Layout.maximumWidth: 720
            wrapMode: Text.WordWrap
            color: root.narrative ? Theme.text : Theme.muted
            text: root.narrative ? [root.narrative.summary, ...[].concat(...["patterns", "wins", "watchouts"].map(key => root.narrative[key] ?? [])).map(line => "•  " + line)].join("\n\n") : "Sends app names, window titles and totals to Anthropic. Needs an API key on the server."
        }
    }
}
