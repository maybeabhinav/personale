import QtQuick
import QtQuick.Layouts

Card {
    id: root
    property bool isShown: false
    property string startKey: "Enter"
    property bool showsActivity: false
    property bool isWriting: false
    property int focusedLine: -1
    readonly property var rows: (sheet.data ?? []).map(row => Object.assign({
            date: Session.date
        }, row))
    readonly property bool canWrite: visible && rows.some(row => !row.billed)
    visible: isShown && rows.length > 0
    title: "What did you deliver?"
    hint: width > 480 ? "Optional, for the timesheet. " + startKey + " to write." : "Optional"
    spacing: 14
    actions: AppButton {
        visible: root.rows.some(row => row.raw)
        text: root.showsActivity ? "Hide activity" : "Show activity"
        hint: "What was recorded. Only you see it"
        quiet: true
        implicitHeight: 24
        onClicked: root.showsActivity = !root.showsActivity
    }

    Query {
        id: sheet
        live: false
        snapshot: false
        path: root.isShown ? Session.day("/api/clients/timesheet/day") : ""
    }

    signal wanted(int index)

    function checkWriting() {
        isWriting = focusedLine >= 0
    }

    /** Puts the cursor in the first open field from this line on. */
    function write(from) {
        const at = rows.findIndex((row, index) => index >= from && !row.billed)
        if (at >= 0)
            wanted(at)
        else
            forceActiveFocus()
    }

    Repeater {
        id: lines
        model: Rows {
            keys: ["date", "client", "project"]
            items: root.rows
        }
        GridLayout {
            id: line
            required property var modelData
            required property int index
            readonly property string name: modelData.client + (modelData.project ? " · " + modelData.project : "")
            readonly property bool isWide: root.width > 560
            property string sent
            function save() {
                const [text, known] = [noteField.text.trim(), noteField.known]
                if (text === sent)
                    return
                sent = text
                Billing.describeDay(modelData.client, {
                    project: modelData.project,
                    date: modelData.date,
                    note: known
                }, text, ok => {
                    if (!ok && line)
                        line.sent = known
                })
            }
            function leave() {
                save()
                if (noteField.activeFocus)
                    root.focusedLine = -1
                Qt.callLater(root.checkWriting)
            }
            Connections {
                target: lines
                function onItemRemoved(index, item) {
                    if (item === line)
                        line.leave()
                }
            }
            Layout.fillWidth: true
            columns: isWide ? 3 : 2
            columnSpacing: 12
            rowSpacing: 6
            RowLayout {
                Layout.fillWidth: !line.isWide
                Layout.preferredWidth: line.isWide ? 170 : -1
                Layout.maximumWidth: line.isWide ? 170 : Infinity
                spacing: 10
                Rectangle {
                    implicitWidth: 8
                    implicitHeight: 8
                    radius: 4
                    color: Session.clientColor(line.modelData.client)
                }
                Label {
                    Layout.fillWidth: true
                    text: line.name
                }
            }
            Label {
                Layout.preferredWidth: 60
                horizontalAlignment: Text.AlignRight
                text: Format.duration(line.modelData.seconds)
                color: Theme.soft
            }
            Field {
                id: noteField
                readonly property string known: line.modelData.note ?? ""
                visible: !line.modelData.billed
                Layout.fillWidth: true
                Layout.columnSpan: line.isWide ? 1 : 2
                Accessible.name: "What did you deliver for " + line.name + "?"
                placeholderText: line.modelData.raw ? "What did you deliver?" : line.modelData.descriptions.join(", ")
                maximumLength: 1000
                text: known
                onKnownChanged: {
                    text = known
                    line.sent = known
                }
                onAccepted: root.write(line.index + 1)
                Connections {
                    target: root
                    function onWanted(index) {
                        if (index === line.index)
                            noteField.forceActiveFocus()
                    }
                }
                onActiveFocusChanged: {
                    if (!activeFocus)
                        line.save()
                    if (activeFocus)
                        root.focusedLine = line.index
                    else if (root.focusedLine === line.index)
                        root.focusedLine = -1
                    Qt.callLater(root.checkWriting)
                }
            }
            Label {
                visible: line.modelData.billed
                Layout.fillWidth: true
                Layout.columnSpan: line.isWide ? 1 : 2
                text: "Billed, so it is fixed" + (line.modelData.note || !line.modelData.raw ? ":  " + (line.modelData.note || line.modelData.descriptions.join(", ")) : "")
                color: Theme.muted
            }
            Label {
                visible: root.showsActivity && line.modelData.raw
                Layout.fillWidth: true
                Layout.columnSpan: line.isWide ? 3 : 2
                wrapMode: Text.WordWrap
                text: "Only for you:  " + line.modelData.descriptions.join(", ")
                color: Theme.muted
                font.pixelSize: Theme.small
            }
        }
    }
}
