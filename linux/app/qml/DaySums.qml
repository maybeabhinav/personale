import QtQuick
import QtQuick.Layouts

/** The recorded time of a day and its parts. Today and the end of the review show the same lines. */
ColumnLayout {
    id: root
    required property DayWork dayWork
    /** Each client has its own line. */
    property bool showsClients: true
    property bool canPick: false
    property string selected
    signal picked(string client)
    Layout.fillWidth: true
    spacing: 0
    Repeater {
        model: Rows {
            keys: ["name"]
            items: root.dayWork.totals.filter(line => root.showsClients || !line.client)
        }
        RowButton {
            id: line
            required property var modelData
            readonly property string client: modelData.client ?? ""
            enabled: root.canPick && client !== ""
            checked: client !== "" && client === root.selected
            Accessible.name: modelData.name + ", " + Format.duration(modelData.seconds)
            onClicked: root.picked(client)
            contentItem: DayLine {
                name: line.modelData.name
                detail: line.modelData.detail ?? ""
                seconds: line.modelData.seconds
                trailing: root.dayWork.ready ? Format.duration(seconds) : "–"
                swatch: line.client ? Session.clientColor(line.client) : Theme.clear
                isSplit: Session.sharesColor(line.client)
                strong: !!line.modelData.isStrong
            }
        }
    }
}
