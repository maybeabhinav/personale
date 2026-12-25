import QtQuick
import QtQuick.Templates as T

/** One bar per day or month. Each has { date, total, parts: [{ color, seconds }], summary }. The time without a part is gray. */
Item {
    id: root
    property var bars: []
    property bool byMonth: false
    readonly property int gutter: Theme.sized(32)
    readonly property int plot: height - Theme.sized(22)
    readonly property real most: Math.max(3600, ...bars.map(bar => bar.total)) / 3600
    readonly property int hourStep: [1, 2, 4, 8, 20, 40, 80, 160].find(step => most / step <= 4) ?? 320
    readonly property real ceiling: Math.ceil(most / hourStep) * hourStep
    /** Room for half of the last label, so it stands under its own bar. */
    readonly property int end: bars.length > 7 ? Theme.sized(12) : 0
    readonly property real space: (width - gutter - end) / Math.max(1, bars.length)
    readonly property int labelStep: Math.max(1, Math.ceil(Theme.sized(56) / space))
    property int current: bars.length - 1
    signal picked(string date)

    implicitHeight: 160

    function move(step) {
        const next = Math.max(0, Math.min(bars.length - 1, current + step))
        columns.itemAt(next).forceActiveFocus(Qt.TabFocusReason)
        current = next
    }
    function nameOf(date) {
        return byMonth ? Qt.formatDate(Format.parse(date), "MMM") : date === Session.today ? "Today" : bars.length <= 7 ? Qt.formatDate(Format.parse(date), "ddd d") : Format.shortDate(date)
    }

    Repeater {
        model: root.bars.length ? root.ceiling / root.hourStep + 1 : 0
        Item {
            id: hourLine
            required property int index
            width: root.width
            y: Math.round(root.plot * (1 - index * root.hourStep / root.ceiling))
            Line {
                x: root.gutter
                width: parent.width - x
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
            readonly property real barWidth: Math.max(2, Math.min(40, width * 0.72))
            function heightOf(seconds) {
                return seconds / 3600 / root.ceiling * root.plot
            }
            x: root.gutter + index * width
            width: root.space
            height: root.height
            focusPolicy: index === Math.min(root.current, root.bars.length - 1) ? Qt.TabFocus : Qt.NoFocus
            Accessible.name: modelData.summary
            Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Left || event.key === Qt.Key_Right
            Keys.onLeftPressed: root.move(-1)
            Keys.onRightPressed: root.move(1)
            onClicked: root.picked(modelData.date)
            HoverHandler {
                enabled: !root.byMonth
                cursorShape: Qt.PointingHandCursor
            }
            background: Rectangle {
                height: root.plot
                color: bar.hovered ? Theme.fade(Theme.text, 0.05) : Theme.clear
                FocusRing {
                    control: bar
                    anchors.margins: 0
                }
            }
            Column {
                id: whole
                x: (bar.width - width) / 2
                y: root.plot - height
                Repeater {
                    model: [
                        {
                            color: Theme.strongBorder,
                            seconds: bar.modelData.total - bar.modelData.parts.reduce((sum, part) => sum + part.seconds, 0)
                        },
                        ...bar.modelData.parts]
                    Item {
                        id: part
                        required property var modelData
                        visible: height >= 1
                        width: bar.barWidth
                        height: bar.heightOf(modelData.seconds)
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: Math.max(1, parent.height - 1)
                            radius: Math.min(Theme.innerRadius, width / 2)
                            color: part.modelData.color
                            Split {
                                visible: !!part.modelData.isSplit
                                isUpright: true
                            }
                        }
                    }
                }
            }
            Label {
                visible: bar.width >= 60 && bar.modelData.total > 0
                anchors.horizontalCenter: parent.horizontalCenter
                y: whole.y - height - 4
                text: Format.duration(bar.modelData.total)
                color: Theme.soft
                font.pixelSize: Theme.small
            }
            Label {
                visible: (root.bars.length - 1 - bar.index) % root.labelStep === 0
                x: Math.max(-bar.x, Math.min(root.width - bar.x - width, (bar.width - width) / 2))
                y: root.plot + 7
                text: root.nameOf(bar.modelData.date)
                color: bar.modelData.date === Session.today ? Theme.text : Theme.muted
                font.pixelSize: Theme.small
            }
            Hint {
                visible: bar.hovered || bar.visualFocus
                delay: Theme.markHintDelay
                text: bar.modelData.summary
            }
        }
    }
}
