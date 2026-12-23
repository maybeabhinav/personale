import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

T.AbstractButton {
    id: row
    required property var item
    property string heading: Session.appName(item)
    property string subheading
    property string trailing: Format.duration(item.seconds)
    property real share: -1
    property color tint: Theme.category(item.category ?? "Other")
    property bool current: false
    property bool marked: false
    property bool assignable: false
    property string verb: "Assign"
    signal picked
    property bool showsCategory: false
    signal activated
    signal markToggled

    Layout.fillWidth: true
    implicitHeight: subheading ? 46 : 34
    leftPadding: 8
    rightPadding: 8
    focusPolicy: Qt.TabFocus
    Accessible.role: Accessible.ListItem
    Accessible.name: [heading, subheading, trailing].filter(text => text).join(", ")
    onClicked: picked()
    onDoubleClicked: activated()
    onVisualFocusChanged: if (visualFocus && assignable)
        picked()
    background: Rectangle {
        radius: Theme.controlRadius
        color: row.marked ? Theme.fade(Theme.primary, 0.28) : row.current ? Theme.raised : row.hovered ? Theme.fade(Theme.raised, 0.6) : "transparent"
        Rectangle {
            visible: row.marked && row.current
            anchors.fill: parent
            radius: parent.radius
            color: "transparent"
            border.color: Theme.primaryText
        }
        FocusRing {
            control: row
        }
    }

    function act() {
        activated()
    }

    TapHandler {
        acceptedModifiers: Qt.ControlModifier
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: row.markToggled()
    }
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: Session.menuRequested(row.item)
    }

    contentItem: RowLayout {
        spacing: 10
        AppIcon {
            icon: row.item.domain ? "" : Desktop.app(row.item.bundleId ?? "", row.item.app).icon
            label: Session.appName(row.item)
            tint: row.tint
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1
            Label {
                Layout.fillWidth: true
                text: row.heading
            }
            Label {
                Layout.fillWidth: true
                visible: text !== ""
                text: row.subheading
                color: Theme.muted
                font.pixelSize: Theme.small
            }
        }
        AppButton {
            visible: row.assignable && (row.hovered || row.current)
            text: row.verb
            implicitHeight: 26
            onClicked: row.activated()
        }
        Row {
            visible: row.showsCategory
            spacing: 6
            Rectangle {
                width: 8
                height: 8
                radius: 4
                color: row.tint
                anchors.verticalCenter: parent.verticalCenter
            }
            Label {
                text: row.item.category ?? ""
                color: Theme.muted
                font.pixelSize: Theme.small
            }
        }
        Bar {
            visible: row.share >= 0
            Layout.preferredWidth: Math.min(120, row.width * 0.2)
            value: row.share
            fill: row.tint
        }
        Label {
            Layout.preferredWidth: 70
            horizontalAlignment: Text.AlignRight
            text: row.trailing
            color: Theme.soft
        }
    }
}
