import QtQuick
import QtQuick.Layouts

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
    title: isNow ? "This week" : "Week of " + Format.shortDate(from)
    hint: !weekQuery.ready ? "" : Format.duration(days.reduce((sum, day) => sum + day.clientSeconds, 0)) + " client time"
    spacing: 0

    /** In one step, so a new date makes one request. */
    function pathOf(date) {
        const from = Format.week(date)
        const to = Format.addDays(from, 6)
        return Session.range("/api/clients/days", from, to > Session.today ? Session.today : to)
    }

    function dayOn(date) {
        const parts = (weekQuery.data ?? []).filter(part => part.date === date)
        const report = Format.shown({
            totalSeconds: Format.total(parts),
            clients: parts.filter(part => part.client),
            unmatchedSeconds: Format.total(parts.filter(part => !part.client)),
            unmatched: []
        })
        const names = Session.inOrder(report.clients.map(part => part.client))
        const work = report.clients.filter(part => part.client !== Session.internalClient).sort((a, b) => names.indexOf(a.client) - names.indexOf(b.client))
        return {
            date: date,
            parts: work.map(part => ({
                        color: Session.clientColor(part.client),
                        isSplit: Session.sharesColor(part.client),
                        seconds: part.seconds
                    })),
            clientSeconds: Format.total(work),
            openSeconds: report.unmatchedSeconds
        }
    }

    Query {
        id: weekQuery
        live: Session.date === Session.today
        path: root.isShown ? root.pathOf(Session.date) : ""
    }

    Placeholder {
        query: weekQuery
        rows: 7
    }
    Repeater {
        model: Rows {
            keys: ["date"]
            items: weekQuery.ready ? root.days : []
        }
        RowButton {
            id: day
            required property var modelData
            readonly property bool isOpen: modelData.openSeconds >= 60
            readonly property string summary: [Format.longDate(modelData.date), Format.duration(modelData.clientSeconds) + " client time", isOpen ? Format.duration(modelData.openSeconds) + " unassigned" : "nothing unassigned"].join(", ")
            enabled: modelData.date <= Session.today
            opacity: enabled ? 1 : 0.5
            checked: modelData.date === Session.date
            Accessible.name: summary
            onClicked: Session.date = modelData.date
            contentItem: RowLayout {
                spacing: Theme.gap
                Label {
                    Layout.preferredWidth: Theme.sized(48)
                    text: Qt.formatDate(Format.parse(day.modelData.date), "ddd d")
                    color: day.checked ? Theme.text : Theme.muted
                }
                Shares {
                    Layout.fillWidth: true
                    color: day.checked ? Theme.hover : Theme.secondary
                    whole: root.most
                    parts: [...day.modelData.parts,
                        {
                            color: Theme.strongBorder,
                            seconds: day.modelData.openSeconds
                        }
                    ]
                }
                Label {
                    Layout.preferredWidth: Theme.sized(60)
                    horizontalAlignment: Text.AlignRight
                    text: !day.enabled ? "" : day.modelData.clientSeconds ? Format.duration(day.modelData.clientSeconds) : "–"
                    color: Theme.soft
                }
                Label {
                    Layout.preferredWidth: Theme.sized(122)
                    horizontalAlignment: Text.AlignRight
                    text: day.isOpen ? Format.duration(day.modelData.openSeconds) + " unassigned" : ""
                    color: Theme.muted
                }
            }
        }
    }
}
