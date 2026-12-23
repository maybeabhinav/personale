import QtQuick
import QtQuick.Layouts

Rectangle {
    id: root
    readonly property bool serverDown: !Api.online
    readonly property bool paused: Desktop.installed && !Desktop.trackerRunning
    readonly property bool isLocal: /\/\/(localhost|127\.)/.test(Api.baseUrl)
    readonly property bool broken: Settings.problem !== ""
    visible: serverDown || paused || broken
    implicitHeight: visible ? 44 : 0
    color: Theme.fade(Theme.warning, 0.12)

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 20
        anchors.rightMargin: 12
        spacing: 12
        Icon { name: "triangle-alert"; color: Theme.warning }
        Label {
            Layout.fillWidth: true
            text: root.broken ? "The settings file has an error, so changes are not saved. " + Settings.path + ": " + Settings.problem
                : root.serverDown
                ? (root.isLocal ? "The server is not running." + (Desktop.trackerRunning ? " New time is kept until it returns." : "") : "Cannot reach " + Api.baseUrl)
                : "Tracking is paused. New time is not recorded."
        }
        AppButton {
            visible: root.broken || !root.serverDown || !root.isLocal || Desktop.installed
            enabled: !Desktop.busy
            text: root.broken ? "Open file" : !root.serverDown ? "Resume tracking" : root.isLocal ? "Start server" : "Change address"
            onClicked: root.broken ? Desktop.openUrl("file://" + Settings.path) : !root.serverDown ? Desktop.startTracker() : root.isLocal ? Desktop.startBackend() : Session.show("settings")
        }
    }
}
