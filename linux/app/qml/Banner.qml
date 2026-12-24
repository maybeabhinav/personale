import QtQuick
import QtQuick.Layouts

Rectangle {
    id: root
    readonly property bool serverDown: !Api.online
    readonly property bool paused: Desktop.installed && !Desktop.trackerRunning
    readonly property bool isLocal: Api.baseUrl === Settings.localUrl
    readonly property bool broken: Settings.problem !== ""
    property string problem
    property bool isBlank: false
    readonly property string age: {
        if (!Api.snapshotTime || isBlank)
            return ""
        const time = new Date(Api.snapshotTime)
        const isToday = time.toDateString() === new Date().toDateString()
        return "Showing your time as of " + Qt.formatDateTime(time, isToday ? "HH:mm" : "d MMM, HH:mm") + ". "
    }
    readonly property bool stale: problem !== "" && !serverDown && !broken
    readonly property bool slow: !serverDown && !broken && !stale && age !== ""
    visible: serverDown || paused || broken || stale || slow
    implicitHeight: visible ? 44 : 0
    color: Theme.fade(Theme.warning, 0.12)

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.margin
        anchors.rightMargin: 12
        spacing: 12
        Icon {
            name: "triangle-alert"
            color: Theme.warning
        }
        Label {
            Layout.fillWidth: true
            text: root.broken ? "The settings file has an error, so changes are not saved. " + Settings.path + ": " + Settings.problem : root.stale ? "This page could not refresh and shows older numbers. " + root.problem : root.serverDown ? root.age + (root.isLocal ? "The server is not running." + (Desktop.trackerRunning ? " New time is kept until it returns." : "") : "Cannot reach " + Api.baseUrl) : root.slow ? root.age + "The server has not answered yet." : "Tracking is paused. New time is not recorded."
        }
        AppButton {
            visible: !root.slow && !(root.serverDown && !root.isLocal && Session.page === "settings") && (root.broken || !root.serverDown || !root.isLocal || Desktop.installed)
            enabled: !Desktop.busy
            text: root.broken ? "Open file" : root.stale ? "Try again" : !root.serverDown ? "Resume tracking" : root.isLocal ? "Start server" : "Change address"
            onClicked: root.broken ? Desktop.openUrl("file://" + Settings.path) : root.stale ? Api.refresh() : !root.serverDown ? Desktop.startTracker() : root.isLocal ? Desktop.startBackend() : Session.serverEditRequested()
        }
    }
}
