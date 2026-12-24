import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Rectangle {
    id: root
    readonly property bool wide: width > 700
    readonly property bool showsWork: !!Work.running && Tracking.reason?.kind !== "work"

    implicitHeight: Theme.controlHeight + Theme.pad
    color: Theme.card
    Line {
        width: parent.width
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.loose
        anchors.rightMargin: Theme.gap
        spacing: Theme.gap
        Swatch {
            tint: Tracking.isRecording ? Theme.success : ["away", "starting", "waiting"].includes(Tracking.kind) ? Theme.muted : Theme.warning
        }
        Label {
            visible: text !== "" && (root.wide || !now.visible)
            text: Tracking.name
            font.weight: Tracking.problem ? Theme.strong : Theme.regular
        }
        AppButton {
            visible: Desktop.installed && Api.online
            glyph: Desktop.trackerRunning ? "pause" : "play"
            variant: "quiet"
            enabled: !Desktop.busy
            hint: Desktop.trackerRunning ? "Pause tracking" : Tracking.remedy || "Resume tracking"
            onClicked: Desktop.trackerRunning ? Session.pauseRequested() : Desktop.startTracker()
        }
        T.AbstractButton {
            id: now
            visible: Tracking.isRecording && !!Tracking.shown
            Layout.fillWidth: true
            Layout.maximumWidth: implicitWidth
            implicitWidth: implicitContentWidth + leftPadding + rightPadding
            implicitHeight: Theme.smallHeight
            leftPadding: Theme.snug
            rightPadding: Theme.snug
            focusPolicy: Qt.TabFocus
            Accessible.name: [app.text, Tracking.clientName, Tracking.why].filter(part => part).join(", ")
            onClicked: Tracking.change()
            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
            background: RowFill {
                control: now
            }
            contentItem: RowLayout {
                spacing: Theme.snug
                Label {
                    id: app
                    Layout.maximumWidth: root.wide ? 260 : 120
                    text: Tracking.shownName
                    color: Theme.soft
                }
                Swatch {
                    hollow: !Tracking.client
                    tint: hollow ? Theme.strongBorder : Session.clientColor(Tracking.client)
                }
                Label {
                    Layout.maximumWidth: root.wide ? 200 : 100
                    text: root.wide ? Tracking.clientName : Session.label(Tracking.client) || Tracking.clientName
                    color: Tracking.client ? Theme.text : Theme.muted
                }
                Label {
                    visible: root.wide && text !== ""
                    Layout.fillWidth: true
                    text: Tracking.why
                    color: Theme.muted
                }
            }
            Hint {
                visible: now.hovered
                text: [Session.nameOf(Tracking.shown ?? {}) || "No title", [Tracking.clientName, Tracking.why].filter(part => part).join(", "), "Click to change it"].join("\n")
            }
        }
        Item {
            Layout.fillWidth: true
        }
        Swatch {
            visible: root.showsWork
            tint: Work.running ? Session.clientColor(Work.running.client) : Theme.clear
        }
        Label {
            visible: root.showsWork
            Layout.maximumWidth: root.wide ? 200 : 100
            text: Work.running ? Work.name + (root.wide ? " since " + Format.timeOf(Work.running.startedAt) : "") : ""
        }
        AppButton {
            visible: !!Work.running || Session.choices.length > 0
            glyph: Work.running ? "square" : "briefcase"
            text: !root.wide ? "" : Work.running ? "Stop" : "Work for…"
            variant: "quiet"
            hint: (Work.running ? "Stop working for " + Work.name + ", since " + Format.timeOf(Work.running.startedAt) : "Time with no client goes to one client until you stop") + "  Ctrl+Shift+Enter"
            enabled: Api.online && !Work.busy
            onClicked: Session.workRequested()
        }
        Ring {
            visible: FocusTimer.active
            Layout.leftMargin: Theme.snug
            Layout.preferredWidth: Theme.largeIcon
            Layout.preferredHeight: Theme.largeIcon
            thickness: Theme.ring
            value: FocusTimer.progress
        }
        Label {
            visible: FocusTimer.active
            Layout.preferredWidth: 48
            text: Format.clock(FocusTimer.remaining)
            color: Theme.accent
            font.weight: Theme.strong
        }
        Label {
            visible: FocusTimer.active && root.wide && !Work.running
            Layout.preferredWidth: 160
            text: [FocusTimer.running?.client, FocusTimer.running?.goal].filter(part => part).join("  ·  ")
            color: Theme.muted
        }
        AppButton {
            visible: FocusTimer.active || Session.page !== "focus"
            glyph: FocusTimer.active ? "square" : root.wide ? "play" : "timer"
            variant: "quiet"
            text: !root.wide ? "" : FocusTimer.active ? "End focus" : "Focus " + Settings.focusMinutes + " min"
            hint: (FocusTimer.active ? "End the focus session" : "Start a focus session of " + Settings.focusMinutes + " minutes") + "  Ctrl+Enter"
            enabled: Api.online && FocusTimer.isKnown
            onClicked: FocusTimer.toggle()
        }
    }
}
