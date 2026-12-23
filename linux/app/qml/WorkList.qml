import QtQuick
import QtQuick.Layouts

Card {
    id: root
    required property var report
    property int limit: 6
    property bool showsSmall: false
    property int index: 0
    property string chosen

    readonly property var known: (report?.unmatched ?? []).filter(item => item.detail || item.domain)
    readonly property var large: known.filter(item => item.seconds >= 60)
    readonly property var rows: showsSmall ? known : large.slice(0, limit)
    readonly property var hidden: showsSmall ? [] : [...large.slice(limit), ...known.filter(item => item.seconds < 60)]
    readonly property var current: rows[Math.min(index, rows.length - 1)]

    title: "Needs a client"
    hint: report?.unmatchedSeconds ? Format.duration(report.unmatchedSeconds) : ""
    spacing: 2

    onRowsChanged: {
        const at = rows.findIndex(row => keyOf(row) === chosen)
        select(at >= 0 ? at : index)
    }

    function keyOf(row) { return row ? [row.app, row.domain, row.detail].join("\n") : "" }
    function select(at) {
        index = Math.max(0, Math.min(rows.length - 1, at))
        chosen = keyOf(rows[index])
    }
    function move(step) { select(index + step) }

    actions: AppButton {
        visible: root.showsSmall
        text: "Show less"
        quiet: true
        implicitHeight: 24
        onClicked: root.showsSmall = false
    }

    Repeater {
        model: root.rows
        ItemRow {
            required property var modelData
            required property int index
            item: modelData
            heading: Session.title(modelData) || Session.appName(modelData)
            subheading: Session.appName(modelData)
            tint: Theme.muted
            assignable: true
            current: root.index === index
            onActivated: { root.select(index); Session.assignRequested(modelData) }
        }
    }
    AppButton {
        visible: root.hidden.length > 0
        Layout.fillWidth: true
        quiet: true
        text: Format.plural(root.hidden.length, "smaller item", "smaller items") + "  ·  "
            + Format.duration(root.hidden.reduce((sum, item) => sum + item.seconds, 0))
        onClicked: root.showsSmall = true
    }
    EmptyState {
        visible: root.rows.length === 0 && root.hidden.length === 0
        title: root.report ? "All time has a client" : ""
    }
    Flow {
        visible: root.rows.length > 0 && Session.quickClients.length > 0
        Layout.fillWidth: true
        Layout.topMargin: 8
        spacing: 6
        Repeater {
            model: root.width > 420 ? Session.quickClients.slice(0, 6) : Session.quickClients.slice(0, 3)
            AppButton {
                required property string modelData
                required property int index
                implicitHeight: 26
                font.pixelSize: Theme.small
                text: (index + 1) + "  " + modelData
                hint: "Assign the selected row"
                onClicked: Session.assignClient(root.current, modelData)
            }
        }
        AppButton {
            implicitHeight: 26
            font.pixelSize: Theme.small
            text: "C  Other…"
            onClicked: Session.clientRequested(root.current)
        }
    }
}
