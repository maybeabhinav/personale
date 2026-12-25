import QtQuick
import QtQuick.Layouts

Rectangle {
    id: root
    property bool compact: false
    /** The name of each page, its label and its icon. */
    readonly property var pages: [["today", "Today", "house"], ["activity", "Activity", "activity"], ["clients", "Clients", "briefcase"], ["focus", "Focus", "timer"], ["insights", "Insights", "sparkles"]]
    readonly property bool isFromInsights: Session.page === "categories" && Session.categoriesFrom === "insights"
    signal search

    implicitWidth: compact ? 52 : 184
    color: Theme.card
    Line {
        anchors.right: parent.right
        height: parent.height
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.snug
        anchors.topMargin: Theme.gap
        spacing: 0
        Label {
            visible: !root.compact
            Layout.leftMargin: Theme.snug
            Layout.preferredHeight: Theme.rowHeight
            verticalAlignment: Text.AlignVCenter
            text: "Personale"
            font.weight: Theme.strong
            font.pixelSize: Theme.heading
        }
        SidebarItem {
            compact: root.compact
            label: "Search"
            glyph: "search"
            keys: "Ctrl K"
            showsKeys: true
            Layout.bottomMargin: Theme.gap
            onClicked: root.search()
        }
        Repeater {
            model: root.pages
            SidebarItem {
                required property var modelData
                required property int index
                compact: root.compact
                readonly property string page: modelData[0]
                label: modelData[1]
                glyph: modelData[2]
                keys: "Ctrl " + (index + 1)
                checked: Session.page === page || page === "today" && Session.page === "review" || page === "clients" && ["rules", "billing"].includes(Session.page) || page === "insights" && root.isFromInsights
                onClicked: Session.show(page)
            }
        }
        Item {
            Layout.fillHeight: true
        }
        SidebarItem {
            compact: root.compact
            label: "Settings"
            glyph: "settings"
            keys: "Ctrl ,"
            checked: Session.page === "settings" || Session.page === "categories" && !root.isFromInsights
            onClicked: Session.show("settings")
        }
    }
}
