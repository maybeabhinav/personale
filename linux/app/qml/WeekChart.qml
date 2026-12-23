import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Card {
    id: root
    property bool shown: true
    readonly property var source: Settings.byClient ? clientQuery : query
    readonly property bool ready: source.ready
    readonly property string error: source.error
    readonly property var clientDays: Array.from({
        length: 7
    }, (_, back) => Format.addDays(Session.date, back - 6)).map(date => {
        const parts = {}
        for (const row of clientQuery.data ?? [])
            if (row.date === date) {
                const name = Session.label(row.client) || "No client"
                parts[name] = (parts[name] ?? 0) + row.seconds
            }
        const categories = Object.entries(parts).map(([category, seconds]) => ({
                    category,
                    seconds
                }))
        return {
            date: date,
            totalTrackedSeconds: categories.reduce((sum, entry) => sum + entry.seconds, 0),
            categories: categories
        }
    })
    property int current: 6
    signal picked(string date)
    readonly property var days: Settings.byClient ? clientDays : query.data?.days ?? []
    readonly property var order: {
        const sums = {}
        for (const day of days)
            for (const entry of day.categories)
                sums[entry.category] = (sums[entry.category] ?? 0) + entry.seconds
        return Object.keys(sums).sort((a, b) => sums[b] - sums[a])
    }
    readonly property real longest: Math.max(3600, ...days.map(day => day.totalTrackedSeconds))
    readonly property real total: days.reduce((sum, day) => sum + day.totalTrackedSeconds, 0)

    Query {
        id: query
        live: root.shown && Session.date === Session.today
        path: !root.shown || Settings.byClient ? "" : Session.range("/api/stats/range", Format.addDays(Session.date, -6), Session.date)
    }

    Query {
        id: clientQuery
        live: root.shown && Session.date === Session.today
        path: !root.shown || !Settings.byClient ? "" : Session.range("/api/clients/days", Format.addDays(Session.date, -6), Session.date)
    }

    function colorOf(name) {
        return !Settings.byClient ? Theme.category(name) : name === "No client" ? Theme.strongBorder : Session.clientColor(Session.clientNamed(name))
    }
    function move(step) {
        const next = Math.max(0, Math.min(days.length - 1, current + step))
        columns.itemAt(next).forceActiveFocus(Qt.TabFocusReason)
        current = next
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        Label {
            text: Format.duration(root.total)
            font.pixelSize: Theme.display
            font.weight: Font.DemiBold
            font.letterSpacing: -0.6
        }
        Label {
            Layout.topMargin: 14
            Layout.fillWidth: true
            text: "in 7 days"
            color: Theme.muted
        }
        Segmented {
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
    }
    Row {
        id: chart
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 240
        Repeater {
            id: columns
            model: root.days
            T.AbstractButton {
                id: day
                required property var modelData
                required property int index
                readonly property string summary: Format.longDate(modelData.date) + "   " + Format.duration(modelData.totalTrackedSeconds) + [...modelData.categories].sort((a, b) => b.seconds - a.seconds).slice(0, 5).map(entry => "\n" + entry.category + "  " + Format.duration(entry.seconds)).join("")
                Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Left || event.key === Qt.Key_Right
                Keys.onLeftPressed: root.move(-1)
                Keys.onRightPressed: root.move(1)
                width: chart.width / 7
                height: chart.height
                focusPolicy: index === Math.min(root.current, root.days.length - 1) ? Qt.TabFocus : Qt.NoFocus
                Accessible.name: summary
                onClicked: root.picked(modelData.date)
                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                }
                background: Rectangle {
                    radius: Theme.radius
                    color: day.hovered ? Theme.raised : "transparent"
                    FocusRing {
                        control: day
                        anchors.margins: 0
                    }
                }
                Hint {
                    visible: day.hovered || day.visualFocus
                    delay: 200
                    text: day.summary
                }
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: labels.top
                    anchors.bottomMargin: 10
                    spacing: 2
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        bottomPadding: 4
                        visible: day.modelData.totalTrackedSeconds > 0
                        text: day.width < 58 ? Math.round(day.modelData.totalTrackedSeconds / 3600) + "h" : Format.duration(day.modelData.totalTrackedSeconds)
                        color: Theme.soft
                    }
                    Repeater {
                        model: [...root.order].reverse().map(name => day.modelData.categories.find(entry => entry.category === name)).filter(entry => entry)
                        Rectangle {
                            required property var modelData
                            width: Math.min(56, day.width * 0.5)
                            height: Math.max(2, modelData.seconds / root.longest * (chart.height - 90))
                            radius: 2
                            color: root.colorOf(modelData.category)
                        }
                    }
                }
                Column {
                    id: labels
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 8
                    anchors.horizontalCenter: parent.horizontalCenter
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Qt.formatDate(Format.parse(day.modelData.date), "ddd")
                        color: day.modelData.date === Session.today ? Theme.accent : Theme.text
                        font.weight: Font.Medium
                    }
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Format.shortDate(day.modelData.date)
                        color: Theme.muted
                        font.pixelSize: Theme.small
                    }
                }
            }
        }
    }
    Flow {
        Layout.fillWidth: true
        spacing: 18
        Repeater {
            model: root.order
            Row {
                id: legend
                required property string modelData
                spacing: 7
                Rectangle {
                    width: 8
                    height: 8
                    radius: 4
                    color: root.colorOf(legend.modelData)
                    anchors.verticalCenter: parent.verticalCenter
                }
                Label {
                    text: legend.modelData
                    color: Theme.muted
                }
            }
        }
    }
}
