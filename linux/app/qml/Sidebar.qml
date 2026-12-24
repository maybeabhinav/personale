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
    signal search

    implicitWidth: compact ? 52 : 184
    color: Theme.card
    Rectangle {
        anchors.right: parent.right
        width: 1
        height: parent.height
        color: Theme.border
        opacity: 0.6
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 8
        anchors.topMargin: 12
        spacing: 2
        Label {
            visible: !root.compact
            Layout.leftMargin: 10
            Layout.preferredHeight: 36
            verticalAlignment: Text.AlignVCenter
            text: "PERSONALE"
            font.weight: Font.DemiBold
            font.letterSpacing: 3
        }
        SidebarItem {
            compact: root.compact
            label: "Search"
            glyph: "search"
            keys: "Ctrl K"
            onClicked: root.search()
        }
        Item {
            Layout.preferredHeight: 8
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
                checked: Session.page === modelData.name || modelData.name === "today" && Session.page === "review" || modelData.name === "clients" && Session.page === "billing"
                onClicked: Session.show(modelData.name)
            }
        }
        Item {
            Layout.fillHeight: true
        }
        SidebarItem {
            compact: root.compact
            label: "Shortcuts"
            glyph: "keyboard"
            keys: "?"
            onClicked: Session.show("shortcuts")
        }
        SidebarItem {
            compact: root.compact
            label: "Settings"
            glyph: "settings"
            keys: "Ctrl ,"
            checked: Session.page === "settings" || Session.page === "categories"
            onClicked: Session.show("settings")
        }
    }
}
