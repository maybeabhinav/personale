import QtQuick
import QtQuick.Layouts

Card {
    id: root
    required property var report
    property string selected
    property bool monthly: false
    property string from
    property string to
    function clientSeconds(client) {
        return (report?.clients ?? []).filter(entry => entry.client === client).reduce((sum, entry) => sum + entry.seconds, 0)
    }
    property var project
    signal picked(string client, var project)
    readonly property bool isEmpty: !report?.totalSeconds
    readonly property real clientTotal: (report?.clients ?? []).filter(entry => entry.client !== Session.internalClient).reduce((sum, entry) => sum + entry.seconds, 0)
    readonly property bool hasNoClients: Session.clientsReady && Session.clients.length === 0
    function wantedOf(client) {
        return monthly ? (Billing.profileOf(client).monthlyHours ?? 0) * 3600 : 0
    }
    readonly property var rows: {
        const isWork = entry => entry.client !== Session.internalClient
        const known = report?.clients ?? []
        const names = [...new Set([...known.filter(isWork), ...known.filter(entry => !isWork(entry))].map(entry => entry.client))]
        const row = (client, name, seconds, part) => ({
                    client: client,
                    project: part ?? "",
                    isPart: part !== undefined,
                    name: name,
                    seconds: seconds,
                    color: Session.clientColor(client)
                })
        const list = []
        for (const client of names.map(name => ({
                    name: name,
                    seconds: clientSeconds(name)
                })).sort((a, b) => (a.name === Session.internalClient) - (b.name === Session.internalClient) || b.seconds - a.seconds)) {
            const parts = known.filter(entry => entry.client === client.name)
            list.push(row(client.name, Session.label(client.name), client.seconds, undefined))
            if (parts.some(entry => entry.project))
                list.push(...parts.map(entry => row(client.name, entry.project || "No project", entry.seconds, entry.project ?? "")))
        }
        if (report?.unmatchedSeconds > 0)
            list.push({
                client: "",
                project: "",
                isPart: false,
                name: "Unassigned",
                seconds: report.unmatchedSeconds,
                color: Theme.strongBorder
            })
        return list
    }
    readonly property bool isThisMonth: monthly && to === Session.today
    readonly property real expected: {
        const days = Number(Format.addDays(Format.month(Session.today, 1), -1).slice(8))
        return Number(Session.today.slice(8)) / days
    }

    function pace(seconds, wanted) {
        const ahead = seconds / wanted - expected
        const left = seconds > wanted ? Format.duration(seconds - wanted) + " over" : Format.duration(wanted - seconds) + " left"
        return left + "  ·  " + (seconds > wanted ? "limit reached" : ahead > 0.1 ? "over pace" : ahead < -0.1 ? "under pace" : "on pace")
    }

    spacing: 0

    GridLayout {
        visible: !root.isEmpty || !root.hasNoClients
        Layout.fillWidth: true
        columns: root.width < Theme.sized(350) ? 2 : 3
        columnSpacing: Theme.snug
        rowSpacing: Theme.snug
        Label {
            Layout.fillWidth: true
            Layout.columnSpan: parent.columns === 2 ? 2 : 1
            text: root.isEmpty ? "" : Format.duration(root.clientTotal)
            font.pixelSize: Theme.display
            font.weight: Theme.strong
        }
        AppButton {
            text: "Rules"
            variant: "quiet"
            compact: true
            hint: "Which words, projects and folders count for which client"
            hintKeys: "/"
            onClicked: Session.show("rules")
        }
        AppButton {
            text: "Add client"
            glyph: "plus"
            variant: "quiet"
            compact: true
            onClicked: Session.profileRequested("")
        }
    }
    Label {
        visible: !root.isEmpty
        Layout.fillWidth: true
        Layout.bottomMargin: Theme.gap
        wrapMode: Text.WordWrap
        text: "client time, of " + Format.duration(root.report?.totalSeconds ?? 0) + " recorded"
        color: Theme.muted
    }
    Repeater {
        model: Rows {
            keys: ["client", "project", "isPart"]
            items: root.rows
        }
        RowButton {
            id: entry
            required property var modelData
            readonly property real wanted: modelData.isPart ? 0 : root.wantedOf(modelData.client)
            implicitHeight: modelData.isPart ? Theme.rowHeight : Theme.tallRowHeight
            verticalPadding: Theme.snug
            enabled: modelData.client !== "" || root.selected !== ""
            checked: root.selected === modelData.client && root.selected !== "" && (modelData.isPart ? root.project === modelData.project : root.project === undefined)
            Accessible.name: modelData.name
            onClicked: root.picked(modelData.client, modelData.isPart ? modelData.project : undefined)
            contentItem: ColumnLayout {
                spacing: Theme.tight
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: entry.modelData.isPart ? Theme.pad : 0
                    spacing: Theme.gap
                    Icon {
                        visible: Settings.billing && root.from !== "" && !!Billing.coveringPeriod(entry.modelData.client, entry.modelData.isPart ? entry.modelData.project : undefined, root.from, root.to)
                        name: "circle-check"
                        size: Theme.smallIcon
                        color: Theme.success
                    }
                    KeyCap {
                        readonly property int key: entry.modelData.isPart ? 0 : Session.quickClients.indexOf(entry.modelData.client) + 1
                        text: key || ""
                    }
                    Label {
                        Layout.fillWidth: true
                        textFormat: Text.StyledText
                        text: Format.plain(entry.modelData.name) + (entry.wanted > 0 ? "&nbsp;&nbsp;<font color='" + (entry.modelData.seconds > entry.wanted ? Theme.destructive : entry.modelData.seconds > entry.wanted * 0.8 && !root.isThisMonth ? Theme.warning : Theme.muted) + "'>" + (root.isThisMonth ? root.pace(entry.modelData.seconds, entry.wanted) : Format.percent(entry.modelData.seconds, entry.wanted) + " of " + entry.wanted / 3600 + "h") + "</font>" : "")
                        color: entry.modelData.isPart || ["Unassigned", "Not client work"].includes(entry.modelData.name) ? Theme.muted : Theme.text
                    }
                    Label {
                        text: Format.percent(entry.modelData.seconds, root.report.totalSeconds)
                        color: Theme.muted
                    }
                    Label {
                        Layout.preferredWidth: Theme.figureWidth
                        horizontalAlignment: Text.AlignRight
                        text: Format.duration(entry.modelData.seconds)
                        color: Theme.soft
                    }
                }
                Bar {
                    visible: !entry.modelData.isPart
                    Layout.fillWidth: true
                    value: entry.modelData.seconds / Math.max(1, root.report.totalSeconds)
                    fill: entry.modelData.color
                }
            }
        }
    }
    EmptyState {
        visible: root.isEmpty
        minimumHeight: 200
        glyph: "briefcase"
        title: root.hasNoClients ? "No clients yet" : "Nothing recorded in this period"
        detail: root.hasNoClients ? "Add a client. Time with its name in a title or address can then count for it." : ""
        action: root.hasNoClients ? "Add client" : ""
        onTriggered: Session.profileRequested("")
    }
}
