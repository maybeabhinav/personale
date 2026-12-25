import QtQuick
import QtQuick.Layouts

Page {
    id: root
    maximumWidth: Theme.narrowPage
    isBlank: !sessionsQuery.ready
    readonly property string problem: sessionsQuery.error
    /** A short window has no room for the ring. */
    readonly property bool isShort: height < 560
    readonly property bool hasRing: FocusTimer.active && !isShort
    readonly property int ringSize: isShort ? 150 : Math.min(232, height - 420)
    readonly property var past: (sessionsQuery.data ?? []).filter(session => session.status !== "running")
    readonly property var done: past.filter(session => session.status === "completed")

    function start() {
        if (!Api.online)
            return
        FocusTimer.start(goal.text, Settings.focusMinutes, clientField.client, () => goal.text = "")
    }

    /** The server cannot bring a discarded session back. */
    function askDiscard() {
        Session.choiceRequested("Discard this focus session?", [
            {
                label: "Keep it",
                glyph: "undo",
                value: () => {}
            },
            {
                label: "Discard " + Format.duration(FocusTimer.target - FocusTimer.remaining),
                detail: "It cannot be undone",
                glyph: "trash-2",
                isDanger: true,
                value: () => FocusTimer.end(true)
            }
        ])
    }

    Query {
        id: sessionsQuery
        path: "/api/pomodoro" + Format.query({
            date: Session.today,
            dayStartHour: Settings.dayStartHour
        })
    }

    header: PageHeader {
        title: "Focus"
        detail: root.done.length ? Format.duration(root.done.reduce((sum, session) => sum + session.durationSeconds, 0)) + " in " + Format.plural(root.done.length, "focus session", "focus sessions") + " today" : ""
    }

    Card {
        Layout.fillWidth: true
        spacing: Theme.loose
        Item {
            readonly property bool isGone: root.isShort && !FocusTimer.active
            Layout.fillWidth: true
            Layout.preferredHeight: isGone ? 0 : root.hasRing ? root.ringSize + Theme.snug : clock.implicitHeight
            Layout.topMargin: root.hasRing ? Theme.gap : 0
            Layout.bottomMargin: isGone ? -Theme.loose : 0
            Ring {
                visible: root.hasRing
                anchors.centerIn: parent
                width: root.ringSize
                height: root.ringSize
                thickness: Theme.snug
                value: FocusTimer.progress
            }
            Column {
                id: clock
                visible: !parent.isGone
                anchors.centerIn: parent
                spacing: Theme.tight
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Format.clock(FocusTimer.active ? FocusTimer.remaining : Settings.focusMinutes * 60)
                    font.pixelSize: Math.round(root.ringSize * 0.207)
                    font.weight: Theme.strong
                }
                Label {
                    visible: text !== ""
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(implicitWidth, root.hasRing ? root.ringSize * 0.73 : 360)
                    text: FocusTimer.active ? [FocusTimer.running.goal, FocusTimer.running.client].filter(part => part).join(", ") : FocusTimer.isKnown ? "" : FocusTimer.problem ? "Could not check for a running session" : "Checking…"
                    color: Theme.muted
                }
            }
        }
        ColumnLayout {
            visible: !FocusTimer.active
            Layout.alignment: Qt.AlignHCenter
            Layout.fillWidth: true
            Layout.maximumWidth: 420
            spacing: Theme.gap
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: Theme.snug
                AppButton {
                    glyph: "minus"
                    hint: "5 minutes less"
                    variant: "quiet"
                    enabled: Settings.focusMinutes > 5
                    onClicked: Settings.focusMinutes = Math.max(5, Settings.focusMinutes - 5)
                }
                Segmented {
                    options: [15, 25, 50, 90].map(minutes => ({
                                label: root.width > 480 ? minutes + " min" : minutes + "m",
                                value: String(minutes)
                            }))
                    value: String(Settings.focusMinutes)
                    onPicked: value => Settings.focusMinutes = Number(value)
                }
                AppButton {
                    glyph: "plus"
                    hint: "5 minutes more"
                    variant: "quiet"
                    enabled: Settings.focusMinutes < 180
                    onClicked: Settings.focusMinutes = Math.min(180, Settings.focusMinutes + 5)
                }
            }
            AppButton {
                Layout.fillWidth: true
                text: "Start focus"
                keys: "Ctrl Enter"
                variant: "primary"
                enabled: Api.online && FocusTimer.isKnown
                onClicked: root.start()
            }
            FormField {
                label: "What will you finish?"
                Field {
                    id: goal
                    Layout.fillWidth: true
                    Accessible.name: "Goal"
                    placeholderText: "Draft the migration spec"
                    onAccepted: root.start()
                }
            }
            ClientField {
                id: clientField
                Layout.fillWidth: true
                onAccepted: root.start()
            }
            Label {
                visible: clientField.client !== ""
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: "When it ends, only the unassigned time of this session goes to " + Session.label(clientField.client) + "."
                color: Theme.muted
                font.pixelSize: Theme.small
            }
        }
        RowLayout {
            visible: FocusTimer.active
            Layout.alignment: Qt.AlignHCenter
            Layout.bottomMargin: Theme.snug
            spacing: Theme.snug
            AppButton {
                text: "End focus"
                keys: "Ctrl Enter"
                onClicked: FocusTimer.end(false)
            }
            AppButton {
                text: "+5 min"
                hint: "Continue a little longer"
                onClicked: FocusTimer.extend(5)
            }
            AppButton {
                text: "Discard"
                variant: "quiet"
                onClicked: root.askDiscard()
            }
        }
    }

    Card {
        visible: root.past.length > 0
        Layout.fillWidth: true
        title: "Today"
        spacing: 0
        Repeater {
            model: root.past
            RowLayout {
                id: entry
                required property var modelData
                readonly property bool isDone: modelData.status === "completed"
                Layout.fillWidth: true
                Layout.preferredHeight: Theme.rowHeight
                spacing: Theme.gap
                Icon {
                    name: entry.isDone ? "circle-check" : "x"
                    color: entry.isDone ? Theme.success : Theme.muted
                }
                Label {
                    Layout.fillWidth: true
                    text: [entry.modelData.goal, entry.modelData.client].filter(part => part).join("  ·  ")
                    color: entry.isDone ? Theme.text : Theme.muted
                }
                Label {
                    text: Qt.formatTime(new Date(entry.modelData.startedAt), "HH:mm")
                    color: Theme.muted
                }
                Label {
                    Layout.preferredWidth: Theme.figureWidth
                    horizontalAlignment: Text.AlignRight
                    text: Format.duration(entry.modelData.durationSeconds)
                    color: Theme.soft
                }
            }
        }
    }
}
