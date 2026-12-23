import QtQuick
import QtQuick.Layouts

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
        path: "/api/activity/current" + Format.query({
            dayStartHour: Settings.dayStartHour,
            targetHours: 0
        })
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
            onClicked: Desktop.trackerRunning ? Desktop.stopTracker() : Desktop.startTracker()
        }
        Label {
            Layout.fillWidth: true
            text: root.recording ? Desktop.app("", root.current.app).name + "  ·  " + root.current.category : ""
            color: Theme.muted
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
            text: FocusTimer.running?.goal ?? ""
            color: Theme.muted
        }
        AppButton {
            glyph: FocusTimer.active ? "square" : "play"
            text: FocusTimer.active ? "End focus" : "Focus " + Settings.focusMinutes + " min"
            hint: "Ctrl+Enter"
            enabled: Api.online
            onClicked: FocusTimer.toggle()
        }
    }
}
