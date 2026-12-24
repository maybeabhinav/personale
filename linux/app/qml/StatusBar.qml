import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Rectangle {
    id: root
    readonly property var current: currentQuery.data
    readonly property bool recording: Api.online && !!current?.app && (Desktop.trackerRunning || !Desktop.installed)
    readonly property string status: !Api.online ? "Server not reachable" : currentQuery.error ? "Server error" : Desktop.installed && !Desktop.trackerRunning ? "Tracking paused" : recording ? "Recording" : "Away"

    implicitHeight: 50
    color: Theme.card
    Rectangle {
        width: parent.width
        height: 1
        color: Theme.border
        opacity: 0.6
    }

    Query {
        id: currentQuery
        snapshot: false
        path: "/api/clients/current"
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
        Ring {
            visible: FocusTimer.active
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
            visible: FocusTimer.active && root.width > 700
            Layout.preferredWidth: 160
            text: [FocusTimer.running?.client, FocusTimer.running?.goal].filter(part => part).join("  ·  ")
            color: Theme.muted
        }
        AppButton {
            visible: FocusTimer.active || Session.page !== "focus"
            glyph: FocusTimer.active ? "square" : "play"
            text: FocusTimer.active ? "End focus" : "Focus " + Settings.focusMinutes + " min"
            hint: "Ctrl+Enter"
            enabled: Api.online
            onClicked: FocusTimer.toggle()
        }
    }
}
