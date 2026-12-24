import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Card {
    id: root
    property string from
    property string to
    property string client
    property bool live: false
    property real tracked: 0
    readonly property real total: bars.reduce((sum, bar) => sum + bar.total, 0)
    readonly property bool byMonth: Date.parse(to) - Date.parse(from) > 93 * 86400000
    readonly property var bars: {
        const map = {}
        for (let date = from; date <= to; date = Format.addDays(date, 1))
            map[byMonth ? date.slice(0, 7) : date] = {
                date: date,
                parts: {},
                total: 0
            }
        for (const day of days.data ?? []) {
            const bar = map[byMonth ? day.date.slice(0, 7) : day.date]
            if (!bar || !day.client || day.client === Session.internalClient || client && day.client !== client)
                continue
            bar.parts[day.client] = (bar.parts[day.client] ?? 0) + day.seconds
            bar.total += day.seconds
        }
        return Object.values(map).map(bar => Object.assign(bar, {
                parts: Object.entries(bar.parts).sort((a, b) => a[0] < b[0] ? -1 : 1)
            }))
    }
    readonly property real most: Math.max(3600, ...bars.map(bar => bar.total)) / 3600
    readonly property int hourStep: most > 80 ? 40 : most > 40 ? 20 : most > 8 ? 4 : most > 4 ? 2 : 1
    readonly property real ceiling: Math.ceil(most / hourStep) * hourStep
    property int current: bars.length - 1

    title: byMonth ? "Client hours per month" : "Client hours per day"
    hint: client || (tracked ? Format.duration(total) + ", " + Format.percent(total, tracked) + " of tracked time" : "")

    function move(step) {
        const next = Math.max(0, Math.min(bars.length - 1, current + step))
        columns.itemAt(next).forceActiveFocus(Qt.TabFocusReason)
        current = next
    }

    Query {
        id: days
        live: root.live
        path: Session.range("/api/clients/days", root.from, root.to)
    }

    Legend {
        visible: root.client === "" && entries.length > 1
        entries: {
            const sums = {}
            for (const bar of root.bars)
                for (const [name, seconds] of bar.parts)
                    sums[name] = (sums[name] ?? 0) + seconds
            return Object.entries(sums).sort((a, b) => b[1] - a[1]).map(([name, seconds]) => ({
                        name: name,
                        color: Session.clientColor(name),
                        seconds: seconds
                    }))
        }
    }
    Item {
        id: area
        readonly property int gutter: 34
        Layout.fillWidth: true
        Layout.preferredHeight: 130
        Repeater {
            model: root.ceiling / root.hourStep + 1
            Item {
                id: hourLine
                required property int index
                width: area.width
                y: area.height * (1 - index * root.hourStep / root.ceiling)
                Rectangle {
                    x: area.gutter
                    width: parent.width - x
                    height: 1
                    color: Theme.border
                }
                Label {
                    anchors.verticalCenter: parent.top
                    text: hourLine.index * root.hourStep + "h"
                    color: Theme.muted
                    font.pixelSize: Theme.small
                }
            }
        }
        Repeater {
            id: columns
            model: Rows {
                keys: ["date"]
                items: root.bars
            }
            T.AbstractButton {
                id: bar
                required property var modelData
                required property int index
                readonly property string summary: (root.byMonth ? Qt.formatDate(Format.parse(modelData.date), "MMMM") : Format.longDate(modelData.date)) + "   " + (modelData.parts.map(part => part[0] + " " + Format.duration(part[1])).join(", ") || "no client time")
                x: area.gutter + index * width
                width: (area.width - area.gutter) / root.bars.length
                height: area.height
                focusPolicy: index === Math.min(root.current, root.bars.length - 1) ? Qt.TabFocus : Qt.NoFocus
                Accessible.name: summary
                Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Left || event.key === Qt.Key_Right
                Keys.onLeftPressed: root.move(-1)
                Keys.onRightPressed: root.move(1)
                onClicked: if (!root.byMonth) {
                    Session.date = modelData.date
                    Session.show("today")
                }
                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                }
                FocusRing {
                    control: bar
                    anchors.margins: 0
                }
                Column {
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 1
                    Repeater {
                        model: bar.modelData.parts
                        Rectangle {
                            required property var modelData
                            width: Math.max(2, Math.min(28, bar.width - 3))
                            height: Math.max(1, modelData[1] / 3600 / root.ceiling * area.height - 1)
                            radius: 2
                            color: Session.clientColor(modelData[0])
                        }
                    }
                }
                Hint {
                    visible: bar.hovered || bar.visualFocus
                    delay: 100
                    text: bar.summary
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Label {
            Layout.leftMargin: area.gutter
            Layout.fillWidth: true
            text: root.byMonth ? Qt.formatDate(Format.parse(root.from), "MMM") : Format.shortDate(root.from)
            color: Theme.muted
            font.pixelSize: Theme.small
        }
        Label {
            text: root.byMonth ? Qt.formatDate(Format.parse(root.to), "MMM") : root.to === Session.today ? "Today" : Format.shortDate(root.to)
            color: Theme.muted
            font.pixelSize: Theme.small
        }
    }
}
