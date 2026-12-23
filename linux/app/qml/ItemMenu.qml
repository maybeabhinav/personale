import QtQuick
import QtQuick.Templates as T

T.Popup {
    id: root
    property var item: ({})
    readonly property string where: Session.appName(item)
    readonly property bool isBrowser: [item.category, Desktop.app(item.bundleId ?? "", item.app ?? "").category].includes("Browsing")
    readonly property bool canExclude: !!item.bundleId && !item.domain && !item.breakId && !isBrowser
    padding: 6
    width: 300
    height: column.implicitHeight + 12
    margins: 8
    focus: true
    background: Rectangle { color: Theme.secondary; border.color: Theme.strongBorder; radius: Theme.radius }

    function show(item, position) {
        root.item = item
        x = position.x
        y = position.y
        open()
    }

    function run(action) { close(); action() }

    contentItem: Column {
        id: column
        Keys.onReturnPressed: Window.activeFocusItem?.click?.()
        Keys.onEnterPressed: Window.activeFocusItem?.click?.()
        Label { leftPadding: 10; height: 28; width: parent.width; verticalAlignment: Text.AlignVCenter; text: Session.title(root.item) || Session.appName(root.item); color: Theme.muted; font.pixelSize: Theme.small }
        Repeater {
            model: root.item.app ? Session.quickClients.slice(0, 4) : []
            MenuRow {
                required property string modelData
                swatch: Session.clientColor(modelData)
                text: modelData
                onClicked: root.run(() => Session.assignClient(root.item, modelData))
            }
        }
        MenuRow { visible: !!root.item.app; glyph: "briefcase"; text: "Assign to client…"; onClicked: root.run(() => Session.assignRequested(root.item)) }
        MenuRow { visible: !!root.item.from && !root.item.assigned; glyph: "timer"; text: "Assign only this time…"; onClicked: root.run(() => Session.assignRequested(Object.assign({}, root.item, { once: true }))) }
        MenuRow { visible: !!root.item.assigned; glyph: "x"; text: "Follow the rules again"; onClicked: root.run(() => Session.assignBlock(root.item.from, root.item.to, null, null)) }
        MenuRow { visible: !!root.item.lastDate; glyph: "activity"; text: "Show in Activity"; onClicked: root.run(() => Session.entryOpened(root.item)) }
        MenuRow { visible: !!root.item.ruleId; glyph: "trash-2"; text: "Remove rule “" + (root.item.keyword ?? "") + "”"; onClicked: root.run(() => Session.deleteRule(Session.clientRules.find(rule => rule.id === root.item.ruleId))) }
        MenuRow { visible: !!root.item.breakId; glyph: "x"; text: "Mark as away again"; onClicked: root.run(() => Session.clearBreak(root.item)) }
        MenuRow { glyph: "tag"; text: "Change category…"; onClicked: root.run(() => Session.categoryRequested(root.item)) }
        Rectangle { width: parent.width; height: 1; color: Theme.strongBorder; opacity: 0.4 }
        MenuRow { visible: !root.item.breakId; glyph: "eye-off"; text: Session.isUntitled(root.item) ? "Record titles of " + root.where + " again" : "Stop recording titles of " + root.where; onClicked: root.run(() => Session.recordTitles(root.item, Session.isUntitled(root.item))) }
        MenuRow { visible: root.canExclude; glyph: "monitor-off"; text: Session.isIgnored(root.item) ? "Record " + root.where + " again" : "Do not record " + root.where; onClicked: root.run(() => Session.ignoreApp(root.item, !Session.isIgnored(root.item))) }
    }
}
