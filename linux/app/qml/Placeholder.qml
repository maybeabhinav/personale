import QtQuick
import QtQuick.Layouts

/** Stands where rows will be until the first answer. A fast answer shows no bars. If it fails, it says so. */
ColumnLayout {
    id: root
    property Query query: null
    property bool isWaiting: !!query && query.path !== "" && !query.ready
    readonly property string problem: isWaiting ? query?.error ?? "" : ""
    property int rows: 3
    property bool isLate: false

    visible: isWaiting
    Layout.fillWidth: true
    spacing: Theme.gap
    onIsWaitingChanged: isLate = false
    Accessible.role: Accessible.StaticText
    Accessible.name: problem || "Loading"

    Timer {
        running: root.isWaiting && !root.isLate
        interval: 300
        onTriggered: root.isLate = true
    }
    Label {
        visible: root.problem !== ""
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: "This could not be loaded. " + root.problem + " Your recorded time is safe."
        color: Theme.soft
    }
    Repeater {
        model: !root.isWaiting || root.problem ? 0 : root.rows
        Item {
            id: row
            required property int index
            Layout.fillWidth: true
            implicitHeight: Theme.icon
            Rectangle {
                visible: root.isLate
                width: parent.width * (row.index % 2 ? 0.6 : 0.85)
                height: parent.height
                radius: Theme.innerRadius
                color: Theme.secondary
            }
        }
    }
}
