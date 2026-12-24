import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Rectangle {
    id: root
    readonly property bool wide: width > 700
    readonly property bool showsWork: !!Work.running && Tracking.reason?.kind !== "work"

    implicitHeight: 48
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
        Swatch {
            color: Tracking.isRecording ? Theme.success : ["away", "starting", "waiting"].includes(Tracking.kind) ? Theme.muted : Theme.warning
        }
        Label {
            visible: text !== "" && (root.wide || !now.visible)
            text: Tracking.name
            font.weight: Tracking.problem ? Font.DemiBold : Font.Normal
        }
        AppButton {
            visible: Desktop.installed && Api.online
            glyph: Desktop.trackerRunning ? "pause" : "play"
            quiet: true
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
            implicitHeight: Theme.compactHeight
            leftPadding: 6
            rightPadding: 6
            focusPolicy: Qt.TabFocus
            Accessible.name: [app.text, Tracking.clientName, Tracking.why].filter(part => part).join(", ")
            onClicked: Tracking.change()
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
            contentItem: RowLayout {
                spacing: 8
                Label {
                    id: app
                    Layout.maximumWidth: root.wide ? 260 : 120
                    text: Tracking.shownName
                    color: Theme.soft
                }
                Swatch {
                    color: Tracking.client ? Session.clientColor(Tracking.client) : "transparent"
                    border.width: Tracking.client ? 0 : 1
                    border.color: Theme.strongBorder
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
            color: Work.running ? Session.clientColor(Work.running.client) : "transparent"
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
            quiet: true
            hint: (Work.running ? "Stop working for " + Work.name + ", since " + Format.timeOf(Work.running.startedAt) : "Time with no client goes to one client until you stop") + "  Ctrl+Shift+Enter"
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
            glyph: FocusTimer.active ? "square" : root.wide ? "play" : "timer"
            quiet: true
            text: !root.wide ? "" : FocusTimer.active ? "End focus" : "Focus " + Settings.focusMinutes + " min"
            hint: (FocusTimer.active ? "End the focus session" : "Start a focus session of " + Settings.focusMinutes + " minutes") + "  Ctrl+Enter"
            enabled: Api.online && FocusTimer.isKnown
            onClicked: FocusTimer.toggle()
        }
    }
}
