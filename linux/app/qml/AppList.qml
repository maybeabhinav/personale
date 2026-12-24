import QtQuick
import QtQuick.Layouts

Card {
    id: root
    required property var apps
    required property real total
    /** The query of these apps. */
    property Query query: null
    property bool showsAll: false
    readonly property var rows: showsAll ? apps : apps.slice(0, 8)
    title: "Apps and websites"
    spacing: 0

    Repeater {
        model: Rows {
            keys: ["app", "bundleId", "domain"]
            items: root.rows
        }
        ItemRow {
            required property var modelData
            item: modelData
            showsCategory: root.width > 420
            share: root.apps.length ? modelData.seconds / root.apps[0].seconds : 0
            onPicked: Session.menuRequested(modelData)
            onActivated: Session.menuRequested(modelData)
        }
    }
    Placeholder {
        query: root.query
        rows: 6
    }
    AppButton {
        visible: root.apps.length > 8
        Layout.fillWidth: true
        variant: "quiet"
        text: root.showsAll ? "Show less" : (root.apps.length - 8) + " more"
        onClicked: root.showsAll = !root.showsAll
    }
    Item {
        Layout.fillHeight: true
    }
}
