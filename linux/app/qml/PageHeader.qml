import QtQuick
import QtQuick.Layouts

GridLayout {
    id: root
    required property string title
    property string detail
    default property alias content: controls.data
    property alias corner: corner.data
    readonly property real needed: controls.visibleChildren.reduce((sum, child) => sum + child.implicitWidth + controls.spacing, -controls.spacing)
    readonly property bool stacked: needed > 0 && needed + heading.implicitWidth + details.implicitWidth + corner.implicitWidth + 36 > width

    Layout.fillWidth: true
    Layout.minimumHeight: Theme.controlHeight
    Layout.bottomMargin: 4
    columns: stacked ? 1 : 2
    columnSpacing: 12
    rowSpacing: 10
    RowLayout {
        Layout.fillWidth: true
        spacing: 12
        Label {
            id: heading
            text: root.title
            font.pixelSize: Theme.title
            font.weight: Font.DemiBold
        }
        Label {
            id: details
            Layout.fillWidth: true
            Layout.topMargin: 5
            text: root.detail
            color: Theme.muted
        }
        Row {
            id: corner
        }
    }
    Flow {
        id: controls
        visible: children.length > 0
        Layout.fillWidth: root.stacked
        Layout.preferredWidth: root.needed
        spacing: 8
    }
}
