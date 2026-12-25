import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Rectangle {
    id: root
    property bool compact: false
    readonly property var pages: [
        {
            name: "today",
            label: "Today",
            glyph: "house"
        },
        {
            name: "activity",
            label: "Activity",
            glyph: "activity"
        },
        {
            name: "clients",
            label: "Clients",
            glyph: "briefcase"
        },
        {
            name: "focus",
            label: "Focus",
            glyph: "timer"
        },
        {
            name: "insights",
            label: "Insights",
            glyph: "sparkles"
        }
    ]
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
                label: modelData.label
                glyph: modelData.glyph
                keys: "Ctrl " + (index + 1)
                checked: Session.page === modelData.name || modelData.name === "today" && Session.page === "review" || modelData.name === "clients" && ["rules", "billing"].includes(Session.page) || modelData.name === "insights" && root.isFromInsights
                onClicked: Session.show(modelData.name)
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
