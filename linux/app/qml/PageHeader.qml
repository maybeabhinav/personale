import QtQuick
import QtQuick.Layouts

/** The title and its period, then the controls, then the way through time. A narrow page has the controls in a second row. */
GridLayout {
    id: root
    required property string title
    property string detail
    property string shortDetail
    /** The name of the page that the arrow before the title goes back to. */
    property string origin
    property bool isTimed: false
    property bool isNow: true
    property bool isHome: isNow
    property string nowLabel: "Today"
    default property alias content: controls.data
    signal stepped(int direction)
    signal returned
    readonly property bool isNarrow: width < 480
    readonly property real needed: controls.visibleChildren.reduce((sum, child) => sum + child.implicitWidth + controls.spacing, -controls.spacing)
    readonly property bool isStacked: needed > 0 && needed + (origin ? way.width : 0) + heading.implicitWidth + details.implicitWidth + (isTimed ? navigator.implicitWidth : 0) + 4 * columnSpacing > width

    Layout.fillWidth: true
    columnSpacing: 12
    rowSpacing: 10
    RowLayout {
        Layout.fillWidth: true
        Layout.minimumHeight: Theme.controlHeight
        spacing: 12
        AppButton {
            id: way
            visible: root.origin !== ""
            Layout.leftMargin: -8
            Layout.rightMargin: -8
            glyph: "chevron-left"
            quiet: true
            hint: "Back to " + root.origin + "  Esc"
            onClicked: root.returned()
        }
        Label {
            id: heading
            text: root.title
            font.pixelSize: Theme.title
            font.weight: Font.DemiBold
        }
        Label {
            id: details
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignBaseline
            text: root.isNarrow ? root.shortDetail || root.detail : root.detail
            color: Theme.muted
        }
    }
    Flow {
        id: controls
        visible: children.length > 0
        Layout.row: root.isStacked ? 1 : 0
        Layout.column: root.isStacked ? 0 : 1
        Layout.columnSpan: root.isStacked ? 2 : 1
        Layout.fillWidth: root.isStacked
        Layout.preferredWidth: Math.max(0, root.needed)
        spacing: root.isNarrow ? 6 : 8
    }
    DateNavigator {
        id: navigator
        visible: root.isTimed
        Layout.row: 0
        Layout.column: root.isStacked ? 1 : 2
        Layout.rightMargin: -8
        isNow: root.isNow
        isHome: root.isHome
        nowLabel: root.nowLabel
        onStepped: direction => root.stepped(direction)
    }
}
