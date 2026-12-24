import QtQuick
import QtQuick.Layouts

Page {
    id: root
    maximumWidth: Theme.narrowPage
    /** "apps" or "focus". */
    property string part: "apps"
    property bool showsAll: false
    readonly property bool isTight: width <= 480
    readonly property var apps: query.data ?? []
    isBlank: !query.ready
    readonly property string problem: query.error
    readonly property var options: Session.categoryNames.map(name => ({
                label: name,
                value: name
            }))
    readonly property var found: {
        const words = filter.text.trim().toLowerCase()
        return apps.filter(app => Session.appName(app).toLowerCase().includes(words))
    }
    readonly property var unsorted: found.filter(app => app.category === "Other")
    readonly property var sorted: found.filter(app => app.category !== "Other")
    readonly property var suggested: apps.filter(app => app.category === "Other" && guess(app))

    function guess(app) {
        const category = app.domain ? "" : Desktop.app(app.bundleId ?? "", app.app, Desktop.applications).category
        return Session.categoryNames.includes(category) ? category : ""
    }

    function back() {
        if (filter.text)
            filter.text = ""
        else
            Session.show(Session.categoriesFrom)
    }
    function focusFilter() {
        part = "apps"
        filter.forceActiveFocus()
    }

    function acceptAll() {
        const assignments = suggested.map(app => Object.assign({
                category: guess(app)
            }, Apps.target(app)))
        Apps.assignCategories(assignments, "Set " + Format.plural(assignments.length, "category", "categories"), suggested.map(app => Object.assign({
                category: "Other"
            }, Apps.target(app))))
    }

    Query {
        id: query
        live: false
        path: Session.range("/api/clients/apps", Session.lastMonth().from, Session.today)
    }

    header: PageHeader {
        title: "Categories"
        detail: root.part === "apps" ? "Last 30 days" : ""
        origin: Format.sentence(Session.categoriesFrom)
        onReturned: Session.show(Session.categoriesFrom)
        Segmented {
            options: [["apps", "Apps and websites"], ["focus", "Focus categories"]].map(([value, label]) => ({
                        value,
                        label
                    }))
            value: root.part
            onPicked: value => root.part = value
        }
    }

    Card {
        visible: root.part === "apps" && root.suggested.length > 0
        Layout.fillWidth: true
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gap
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: root.suggested.slice(0, 4).map(app => Session.appName(app) + " → " + root.guess(app)).join(",  ") + (root.suggested.length > 4 ? "  and " + (root.suggested.length - 4) + " more" : "")
                color: Theme.soft
            }
            AppButton {
                text: "Accept " + Format.plural(root.suggested.length, "suggestion", "suggestions")
                variant: "primary"
                onClicked: root.acceptAll()
            }
        }
    }

    Card {
        visible: root.part === "apps"
        Layout.fillWidth: true
        spacing: 0
        Field {
            id: filter
            Layout.fillWidth: true
            Layout.bottomMargin: Theme.gap
            glyph: "search"
            placeholderText: "Filter apps and websites"
            Accessible.name: "Filter"
        }
        Repeater {
            model: [
                {
                    title: "Needs a category",
                    name: "unsorted"
                },
                {
                    title: "Sorted",
                    name: "sorted"
                }
            ]
            ColumnLayout {
                id: group
                required property var modelData
                readonly property var apps: root[modelData.name]
                visible: apps.length > 0
                Layout.fillWidth: true
                Layout.bottomMargin: Theme.gap
                spacing: 0
                RowLayout {
                    Layout.minimumHeight: Theme.smallHeight
                    spacing: Theme.snug
                    SectionTitle {
                        text: group.modelData.title
                    }
                    Label {
                        text: group.apps.length
                        color: Theme.muted
                        font.pixelSize: Theme.small
                    }
                }
                Repeater {
                    model: Rows {
                        keys: ["app", "bundleId", "domain"]
                        items: root.showsAll ? group.apps : group.apps.slice(0, 40)
                    }
                    RowLayout {
                        id: row
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: Theme.tallRowHeight
                        spacing: Theme.gap
                        AppIcon {
                            icon: row.modelData.domain ? "" : Desktop.app(row.modelData.bundleId ?? "", row.modelData.app, Desktop.applications).icon
                            label: Session.appName(row.modelData)
                            tint: Theme.category(row.modelData.category)
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Label {
                                id: name
                                Layout.fillWidth: true
                                text: Session.appName(row.modelData)
                                HoverHandler {
                                    id: hover
                                }
                                Hint {
                                    visible: name.truncated && (hover.hovered || picker.visualFocus)
                                    text: name.text
                                }
                            }
                            Label {
                                visible: root.isTight
                                text: Format.duration(row.modelData.seconds)
                                color: Theme.muted
                                font.pixelSize: Theme.small
                            }
                        }
                        Label {
                            visible: !root.isTight
                            text: Format.duration(row.modelData.seconds)
                            color: Theme.muted
                        }
                        Picker {
                            id: picker
                            swatches: true
                            implicitWidth: root.width > 560 ? 180 : 168
                            model: root.options
                            readonly property int known: Session.categoryNames.indexOf(row.modelData.category)
                            currentIndex: known
                            Accessible.name: "Category of " + Session.appName(row.modelData)
                            onActivated: if (currentValue !== row.modelData.category)
                                Apps.assignCategory(row.modelData, currentValue, () => currentIndex = Qt.binding(() => known))
                        }
                    }
                }
            }
        }
        AppButton {
            visible: !root.showsAll && (root.sorted.length > 40 || root.unsorted.length > 40)
            Layout.fillWidth: true
            variant: "quiet"
            text: "Show all"
            onClicked: root.showsAll = true
        }
        EmptyState {
            visible: query.ready && root.found.length === 0
            title: filter.text ? "No match" : "No apps yet"
            action: filter.text ? "Clear filter" : ""
            onTriggered: filter.text = ""
        }
    }

    Card {
        visible: root.part === "focus" && Session.categoryNames.length > 0
        Layout.fillWidth: true
        spacing: Theme.pad
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: "Insights adds up the time in the categories you switch on. This is separate from focus sessions, which you start yourself."
            color: Theme.muted
        }
        GridLayout {
            Layout.fillWidth: true
            columns: root.width > 740 ? 3 : root.isTight ? 1 : 2
            columnSpacing: Theme.loose
            rowSpacing: Theme.gap
            uniformCellWidths: true
            Repeater {
                model: Session.categoryNames.filter(name => name !== "Break")
                RowLayout {
                    id: kind
                    required property string modelData
                    Layout.fillWidth: true
                    spacing: Theme.snug
                    Swatch {
                        tint: Theme.category(kind.modelData)
                    }
                    Label {
                        Layout.fillWidth: true
                        text: kind.modelData
                    }
                    Toggle {
                        readonly property bool isFocus: Session.focusCategories.includes(kind.modelData)
                        checked: isFocus
                        Accessible.name: kind.modelData + " is a focus category"
                        onToggled: Apps.setFocus(kind.modelData, checked, () => checked = Qt.binding(() => isFocus))
                    }
                }
            }
        }
    }
}
