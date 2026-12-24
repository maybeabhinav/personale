import QtQuick
import QtQuick.Layouts

Page {
    id: root
    maximumWidth: Theme.narrowPage
    isBlank: !sessionsQuery.ready
    readonly property string problem: sessionsQuery.error
    /** A short window has no room for the ring, so it has only the clock of a running session. */
    readonly property bool isShort: height < 560
    readonly property int ringSize: isShort ? 150 : Math.min(232, height - 420)
    readonly property var past: (sessionsQuery.data ?? []).filter(session => session.status !== "running")
    readonly property var done: past.filter(session => session.status === "completed")

    function start() {
        if (!Api.online)
            return
        FocusTimer.start(goal.text, Settings.focusMinutes, clientField.client, () => goal.text = "")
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
        spacing: 20
        Item {
            readonly property bool isGone: root.isShort && !FocusTimer.active
            Layout.fillWidth: true
            Layout.preferredHeight: isGone ? 0 : root.isShort ? 64 : root.ringSize + 8
            Layout.topMargin: root.isShort ? 0 : 12
            Layout.bottomMargin: isGone ? -20 : 0
            Ring {
                visible: !root.isShort
                anchors.centerIn: parent
                width: root.ringSize
                height: root.ringSize
                thickness: 8
                value: FocusTimer.progress
            }
            Column {
                visible: !parent.isGone
                anchors.centerIn: parent
                spacing: 4
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Format.clock(FocusTimer.active ? FocusTimer.remaining : Settings.focusMinutes * 60)
                    font.pixelSize: Math.round(root.ringSize * 0.207)
                    font.weight: Font.DemiBold
                    font.letterSpacing: -1
                }
                Label {
                    width: root.ringSize * 0.73
                    horizontalAlignment: Text.AlignHCenter
                    text: FocusTimer.active ? [FocusTimer.running.goal, FocusTimer.running.client].filter(part => part).join(", ") : FocusTimer.isKnown ? "Ready" : FocusTimer.problem ? "Could not check for a running session" : "Checking…"
                    color: Theme.muted
                }
            }
        }
        ColumnLayout {
            visible: !FocusTimer.active
            Layout.alignment: Qt.AlignHCenter
            Layout.fillWidth: true
            Layout.maximumWidth: 420
            spacing: 14
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 6
                AppButton {
                    glyph: "minus"
                    hint: "5 minutes less"
                    quiet: true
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
                    quiet: true
                    enabled: Settings.focusMinutes < 180
                    onClicked: Settings.focusMinutes = Math.min(180, Settings.focusMinutes + 5)
                }
            }
            AppButton {
                Layout.fillWidth: true
                text: "Start focus"
                glyph: "play"
                primary: true
                enabled: Api.online && FocusTimer.isKnown
                onClicked: root.start()
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                Label {
                    text: "What will you finish?"
                    color: Theme.soft
                }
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
                text: "Time with no client in this session goes to " + Session.label(clientField.client) + " when it ends."
                color: Theme.muted
                font.pixelSize: Theme.small
            }
        }
        RowLayout {
            visible: FocusTimer.active
            Layout.alignment: Qt.AlignHCenter
            Layout.bottomMargin: 8
            spacing: 8
            AppButton {
                text: "Finish now"
                glyph: "check"
                onClicked: FocusTimer.end(false)
            }
            AppButton {
                text: "+5 min"
                hint: "Continue a little longer"
                onClicked: FocusTimer.extend(5)
            }
            AppButton {
                text: "Discard"
                quiet: true
                onClicked: FocusTimer.end(true)
            }
        }
    }

    Card {
        Layout.fillWidth: true
        title: "Today"
        spacing: 2
        Repeater {
            model: root.past
            RowLayout {
                id: entry
                required property var modelData
                readonly property bool isDone: modelData.status === "completed"
                Layout.fillWidth: true
                Layout.preferredHeight: Theme.rowHeight
                spacing: 12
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
                    Layout.preferredWidth: 70
                    horizontalAlignment: Text.AlignRight
                    text: Format.duration(entry.modelData.durationSeconds)
                    color: Theme.soft
                }
            }
        }
        EmptyState {
            visible: root.past.length === 0
            title: "No focus sessions yet"
            minimumHeight: 80
        }
    }
}
