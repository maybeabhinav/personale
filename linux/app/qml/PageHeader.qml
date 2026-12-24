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
    columnSpacing: Theme.gap
    rowSpacing: Theme.gap
    RowLayout {
        Layout.fillWidth: true
        Layout.minimumHeight: Theme.controlHeight
        spacing: Theme.gap
        AppButton {
            id: way
            visible: root.origin !== ""
            Layout.leftMargin: -Theme.snug
            Layout.rightMargin: -Theme.snug
            glyph: "chevron-left"
            variant: "quiet"
            hint: "Back to " + root.origin + "  Esc"
            onClicked: root.returned()
        }
        Label {
            id: heading
            text: root.title
            font.pixelSize: Theme.title
            font.weight: Theme.strong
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
        spacing: root.isNarrow ? Theme.snug : Theme.snug
    }
    DateNavigator {
        id: navigator
        visible: root.isTimed
        Layout.row: 0
        Layout.column: root.isStacked ? 1 : 2
        Layout.rightMargin: -Theme.snug
        isNow: root.isNow
        isHome: root.isHome
        nowLabel: root.nowLabel
        onStepped: direction => root.stepped(direction)
    }
}
