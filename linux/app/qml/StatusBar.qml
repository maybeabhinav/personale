import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Rectangle {
    id: root
    readonly property var current: Work.current
    readonly property bool wide: width > 700
    readonly property bool recording: Api.online && !!current?.app && (Desktop.trackerRunning || !Desktop.installed)
    readonly property string status: !Api.online ? "Server not reachable" : Work.error ? "Server error" : Desktop.installed && !Desktop.trackerRunning ? "Tracking paused" : recording ? "Recording" : "Away"

    implicitHeight: 50
    color: Theme.card
    Rectangle {
        width: parent.width
        height: 1
        color: Theme.border
        opacity: 0.6
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 20
        anchors.rightMargin: 12
        spacing: 10
        Rectangle {
            implicitWidth: 8
            implicitHeight: 8
            radius: 4
            color: root.recording ? Theme.success : root.status === "Away" ? Theme.muted : Theme.warning
        }
        Label {
            text: root.status
        }
        AppButton {
            visible: Desktop.installed && Api.online
            glyph: Desktop.trackerRunning ? "pause" : "play"
            quiet: true
            enabled: !Desktop.busy
            hint: Desktop.trackerRunning ? "Pause tracking" : "Resume tracking"
            onClicked: Desktop.trackerRunning ? Session.pauseRequested() : Desktop.startTracker()
        }
        T.AbstractButton {
            id: now
            visible: root.recording
            Layout.maximumWidth: implicitWidth
            Layout.fillWidth: true
            implicitHeight: 28
            leftPadding: 6
            rightPadding: 6
            focusPolicy: Qt.TabFocus
            Accessible.name: nowText.text
            onClicked: Session.assignRequested(root.current)
            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
            background: Rectangle {
                radius: Theme.controlRadius
                color: now.hovered ? Theme.raised : "transparent"
                FocusRing {
                    control: now
                }
            }
            contentItem: Label {
                id: nowText
                verticalAlignment: Text.AlignVCenter
                text: root.recording ? Session.appName(root.current) + "  ·  " + (Session.label(root.current.client) || "No client") : ""
                color: Theme.muted
            }
            Hint {
                visible: now.hovered
                text: (Session.title(root.current ?? {}) || "No title") + "\nClick to choose the client"
            }
        }
        Item {
            Layout.fillWidth: true
        }
        Rectangle {
            visible: !!Work.running
            implicitWidth: 8
            implicitHeight: 8
            radius: 4
            color: Work.running ? Session.clientColor(Work.running.client) : "transparent"
        }
        Label {
            visible: !!Work.running
            Layout.maximumWidth: root.wide ? 260 : 120
            text: Work.running ? Work.name + (root.wide ? " since " + Format.timeOf(Work.running.startedAt) : "") : ""
        }
        AppButton {
            visible: !!Work.running || Session.choices.length > 0
            glyph: Work.running ? "square" : "briefcase"
            text: !root.wide ? "" : Work.running ? "Stop" : "Work for…"
            hint: (Work.running ? "Stop working for " + Work.name : "Open time goes to a client until you stop") + "  Ctrl+Shift+Enter"
            enabled: Api.online && !Work.busy
            onClicked: Session.workRequested()
        }
        Ring {
            visible: FocusTimer.active
            Layout.leftMargin: 6
            Layout.preferredWidth: 20
            Layout.preferredHeight: 20
            thickness: 2
            value: FocusTimer.progress
        }
        Label {
            visible: FocusTimer.active
            Layout.preferredWidth: 48
            text: Format.clock(FocusTimer.remaining)
            color: Theme.accent
            font.weight: Font.DemiBold
        }
        Label {
            visible: FocusTimer.active && root.wide && !Work.running
            Layout.preferredWidth: 160
            text: [FocusTimer.running?.client, FocusTimer.running?.goal].filter(part => part).join("  ·  ")
            color: Theme.muted
        }
        AppButton {
            visible: FocusTimer.active || Session.page !== "focus"
            glyph: FocusTimer.active ? "square" : "play"
            text: FocusTimer.active ? (root.wide ? "End focus" : "") : "Focus " + Settings.focusMinutes + " min"
            hint: (FocusTimer.active ? "End the focus session" : "Start a focus session") + "  Ctrl+Enter"
            enabled: Api.online
            onClicked: FocusTimer.toggle()
        }
    }
}
