import QtQuick
import QtQuick.Layouts

Rectangle {
    id: row
    required property var item
    property string heading: Session.appName(item)
    property string subheading
    property string trailing: Format.duration(item.seconds)
    property real share: -1
    property color tint: Theme.category(item.category ?? "Other")
    property bool current: false
    property bool assignable: false
    property string action: "Assign"
    property bool showsCategory: false
    signal activated()

    Layout.fillWidth: true
    implicitHeight: subheading ? 46 : 34
    radius: Theme.controlRadius
    color: current ? Theme.raised : hover.hovered ? Theme.fade(Theme.raised, 0.6) : "transparent"

    HoverHandler { id: hover }
    TapHandler { acceptedButtons: Qt.LeftButton; onTapped: row.activated() }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: Session.menuRequested(row.item) }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 8
        anchors.rightMargin: 8
        spacing: 10
        AppIcon {
            icon: row.item.domain ? "" : Desktop.app(row.item.bundleId ?? "", row.item.app).icon
            label: Session.appName(row.item)
            tint: row.tint
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1
            Label { Layout.fillWidth: true; text: row.heading }
            Label {
                Layout.fillWidth: true
                visible: text !== ""
                text: row.subheading
                color: Theme.muted
                font.pixelSize: Theme.small
            }
        }
        AppButton {
            visible: row.assignable && (hover.hovered || row.current)
            text: row.action
            implicitHeight: 26
            onClicked: Session.assignRequested(row.item)
        }
        Row {
            visible: row.showsCategory
            spacing: 6
            Rectangle { width: 8; height: 8; radius: 4; color: row.tint; anchors.verticalCenter: parent.verticalCenter }
            Label { text: row.item.category ?? ""; color: Theme.muted; font.pixelSize: Theme.small }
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
