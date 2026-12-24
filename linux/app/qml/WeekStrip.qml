import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Card {
    id: root
    property bool isShown: false
    readonly property string from: Format.week(Session.date)
    readonly property string to: Format.addDays(from, 6)
    readonly property bool isNow: to >= Session.today
    readonly property var days: Array.from({
        length: 7
    }, (_, at) => dayOn(Format.addDays(from, at)))
    readonly property real most: Math.max(3600, ...days.map(day => day.clientSeconds + day.openSeconds))

    visible: isShown

    function pathOf(date) {
        const from = Format.week(date)
        const to = Format.addDays(from, 6)
        return Session.range("/api/clients/days", from, to > Session.today ? Session.today : to)
    }

    function dayOn(date) {
        const parts = (query.data ?? []).filter(part => part.date === date && part.client !== Session.internalClient)
        const sum = parts => parts.reduce((sum, part) => sum + part.seconds, 0)
        const work = parts.filter(part => part.client)
        return {
            date: date,
            parts: work.map(part => ({
                        color: Session.clientColor(part.client),
                        seconds: part.seconds
                    })),
            clientSeconds: sum(work),
            openSeconds: sum(parts.filter(part => !part.client))
        }
    }

    Query {
        id: query
        live: Session.date === Session.today
        path: root.isShown ? root.pathOf(Session.date) : ""
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: -8
        Layout.bottomMargin: -8
        Layout.rightMargin: -8
        spacing: 12
        SectionTitle {
            Layout.preferredWidth: 84
            text: root.isNow ? "This week" : "Week of " + Format.shortDate(root.from).replace(" ", "\u00a0")
            wrapMode: Text.WordWrap
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 4
            uniformCellSizes: true
            Repeater {
                model: Rows {
                    keys: ["date"]
                    items: root.days
                }
                T.AbstractButton {
                    id: day
                    required property var modelData
                    readonly property bool isOpen: modelData.openSeconds >= 60
                    readonly property string summary: [Format.longDate(modelData.date), Format.duration(modelData.clientSeconds) + " client time", isOpen ? Format.duration(modelData.openSeconds) + " open" : "nothing open"].join(", ")
                    Layout.fillWidth: true
                    padding: 8
                    implicitHeight: implicitContentHeight + 16
                    enabled: modelData.date <= Session.today
                    checked: modelData.date === Session.date
                    focusPolicy: Qt.TabFocus
                    Accessible.name: summary
                    onClicked: Session.date = modelData.date
                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                    }
                    Hint {
                        visible: day.hovered
                        text: day.summary
                    }
                    background: Rectangle {
                        radius: Theme.controlRadius
                        color: day.checked ? Theme.secondary : day.hovered ? Theme.raised : "transparent"
                        FocusRing {
                            control: day
                        }
                    }
                    contentItem: ColumnLayout {
                        spacing: 3
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Label {
                                Layout.fillWidth: true
                                text: Qt.formatDate(Format.parse(day.modelData.date), "ddd d")
                                color: day.checked ? Theme.text : Theme.muted
                            }
                            Label {
                                visible: day.enabled
                                text: day.modelData.clientSeconds ? Format.duration(day.modelData.clientSeconds) : "–"
                                color: day.modelData.clientSeconds ? Theme.text : Theme.muted
                            }
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 4
                            radius: 2
                            color: day.checked ? Theme.hover : Theme.secondary
                            Row {
                                Repeater {
                                    model: [...day.modelData.parts,
                                        {
                                            color: Theme.strongBorder,
                                            seconds: day.modelData.openSeconds
                                        }
                                    ]
                                    Rectangle {
                                        required property var modelData
                                        width: day.availableWidth * modelData.seconds / root.most
                                        height: 4
                                        radius: 2
                                        color: modelData.color
                                    }
                                }
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignRight
                            text: day.isOpen ? Format.duration(day.modelData.openSeconds) + " open" : " "
                            color: Theme.primaryText
                        }
                    }
                }
            }
        }
    }
}
