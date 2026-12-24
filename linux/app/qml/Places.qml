import QtQuick
import QtQuick.Layouts

/** The projects and folders of the last 30 days, and which of them can name a client. */
ColumnLayout {
    id: root
    readonly property var names: query.data ?? []
    property bool showsAll: false
    readonly property int limit: 5
    spacing: 0

    function stateOf(place) {
        const clients = place.clients.map(part => Session.label(part.client))
        if (place.state === "mapped")
            return "Counts for " + Session.fullName(place.client, place.project)
        if (place.state === "shared")
            return place.why === "owner" ? "Shared, as you said" : place.why === "name" ? "Shared, a common name" : "Shared: " + Format.list(clients)
        return place.openSeconds > 0 ? Format.duration(place.openSeconds) + " with no client" : Format.list(clients)
    }

    function map(place) {
        Session.assignRequested({
            heading: "Everything in “" + place.name + "”",
            place: {
                name: place.name,
                shared: false
            },
            isPlace: true,
            app: "",
            detail: "",
            once: false
        })
    }

    Query {
        id: query
        live: false
        path: Session.range("/api/clients/places", Session.lastMonth().from, Session.today)
    }

    RowLayout {
        Layout.fillWidth: true
        SectionTitle {
            Layout.fillWidth: true
            text: "Projects and folders"
        }
        Label {
            text: "Last 30 days"
            color: Theme.muted
            font.pixelSize: Theme.small
        }
    }
    Repeater {
        model: root.showsAll ? root.names : root.names.slice(0, root.limit)
        RowLayout {
            id: place
            required property var modelData
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.tallRowHeight
            spacing: Theme.snug
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Label {
                    Layout.fillWidth: true
                    text: place.modelData.name
                }
                Label {
                    Layout.fillWidth: true
                    text: root.stateOf(place.modelData)
                    color: Theme.muted
                    font.pixelSize: Theme.small
                }
            }
            AppButton {
                visible: place.modelData.state === "open"
                text: "Give to…"
                hint: "All of it counts for one client. Shows what it covers first"
                compact: true
                variant: "quiet"
                onClicked: root.map(place.modelData)
            }
            AppButton {
                visible: place.modelData.state !== "mapped"
                text: place.modelData.state === "shared" ? "Mark as not shared" : "Mark as shared"
                hint: place.modelData.state === "shared" ? "It can then count for one client" : "Several clients use it, so it never names one"
                compact: true
                variant: "quiet"
                enabled: Api.online
                onClicked: Rules.markPlace(place.modelData.name, place.modelData.state !== "shared")
            }
            AppButton {
                readonly property var rule: Session.clientRules.find(rule => rule.id === place.modelData.ruleId)
                visible: !!rule
                text: "Edit rule"
                compact: true
                variant: "quiet"
                onClicked: Session.ruleOpened(rule)
            }
        }
    }
    AppButton {
        visible: root.names.length > root.limit
        text: root.showsAll ? "Show less" : Format.plural(root.names.length - root.limit, "more", "more")
        variant: "quiet"
        compact: true
        onClicked: root.showsAll = !root.showsAll
    }
}
