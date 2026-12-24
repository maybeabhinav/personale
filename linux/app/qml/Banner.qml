import QtQuick
import QtQuick.Layouts

Rectangle {
    id: root
    property string problem
    property bool isBlank: false
    readonly property string age: {
        if (!Api.snapshotTime || isBlank)
            return ""
        const time = new Date(Api.snapshotTime)
        const isToday = time.toDateString() === new Date().toDateString()
        return "Showing your time as of " + Qt.formatDateTime(time, isToday ? "HH:mm" : "d MMM, HH:mm") + ". "
    }
    /** Lost time comes first. Only one notice is shown. */
    readonly property var notice: {
        if (Tracking.problem)
            return {
                text: (Api.online ? "" : age) + Tracking.problem,
                action: Session.page === "settings" && Tracking.remedy === "Change address" ? "" : Tracking.remedy,
                run: () => Tracking.repair()
            }
        if (Settings.problem)
            return {
                text: "The settings file has an error, so changes are not saved. " + Settings.path + ": " + Settings.problem,
                action: "Open file",
                run: () => Desktop.openUrl("file://" + Settings.path)
            }
        if (problem)
            return {
                text: "This page could not refresh and shows older numbers. " + problem,
                action: "Try again",
                run: () => Api.refresh()
            }
        return age ? {
            text: age + "The server has not answered yet.",
            action: ""
        } : null
    }
    visible: notice !== null
    implicitHeight: visible ? Math.max(44, words.implicitHeight + 16) : 0
    color: Theme.fade(Theme.warning, Tracking.problem ? 0.2 : 0.12)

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
            id: words
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            text: root.notice?.text ?? ""
        }
        AppButton {
            visible: !!root.notice?.action
            enabled: !Desktop.busy
            text: root.notice?.action ?? ""
            onClicked: root.notice.run()
        }
    }
}
