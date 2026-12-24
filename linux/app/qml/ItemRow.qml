import QtQuick
import QtQuick.Layouts

RowButton {
    id: row
    required property var item
    property string heading: Session.appName(item)
    property string subheading
    property string trailing: Format.duration(item.seconds)
    property real share: -1
    property color tint: Theme.category(item.category ?? "Other")
    property bool assignable: false
    property string verb: "Assign"
    /** Stands for a row that has no app. */
    property string glyph
    signal picked
    property bool showsCategory: false
    signal activated
    signal markToggled

    implicitHeight: subheading ? Theme.tallRowHeight : Theme.rowHeight
    Accessible.role: Accessible.ListItem
    Accessible.name: [heading, subheading, trailing].filter(text => text).join(", ")
    onClicked: picked()
    onDoubleClicked: activated()
    onVisualFocusChanged: if (visualFocus && assignable)
        picked()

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
        spacing: Theme.gap
        Item {
            visible: row.glyph !== ""
            implicitWidth: Theme.largeIcon
            implicitHeight: Theme.largeIcon
            Icon {
                anchors.centerIn: parent
                name: row.glyph
                color: Theme.muted
            }
        }
        AppIcon {
            visible: row.glyph === ""
            icon: row.item.domain ? "" : Desktop.app(row.item.bundleId ?? "", row.item.app, Desktop.applications).icon
            label: Session.appName(row.item)
            tint: row.tint
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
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
        Loader {
            active: row.assignable && row.hovered && !row.current
            visible: active
            sourceComponent: AppButton {
                text: row.verb
                compact: true
                onClicked: row.activated()
            }
        }
        Loader {
            active: row.showsCategory
            visible: active
            sourceComponent: Row {
                spacing: Theme.snug
                Swatch {
                    tint: row.tint
                    anchors.verticalCenter: parent.verticalCenter
                }
                Label {
                    text: row.item.category ?? ""
                    color: Theme.muted
                    font.pixelSize: Theme.small
                }
            }
        }
        Loader {
            active: row.share >= 0
            visible: active
            Layout.preferredWidth: Math.min(120, row.width * 0.2)
            sourceComponent: Bar {
                value: row.share
                fill: row.tint
            }
        }
        Label {
            Layout.preferredWidth: Theme.figureWidth
            horizontalAlignment: Text.AlignRight
            text: row.trailing
            color: Theme.soft
        }
    }
}
