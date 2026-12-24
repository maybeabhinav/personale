import QtQuick
import QtQuick.Templates as T

T.Popup {
    id: root
    property var item: ({})
    property bool byKey: false
    readonly property string where: Session.appName(item)
    readonly property bool canExclude: Session.canExclude(item)
    readonly property bool isExcluded: !!item.excluded
    readonly property bool isBilled: !!item.billed
    padding: 6
    width: 300
    height: column.implicitHeight + 12
    margins: 8
    focus: true
    background: Rectangle {
        color: Theme.secondary
        border.color: Theme.strongBorder
        radius: Theme.radius
    }

    onOpened: if (byKey)
        step(1)

    function show(item, position, isByKey) {
        byKey = !!isByKey
        root.item = item
        x = position.x
        y = position.y
        open()
    }

    function step(direction) {
        const rows = [...column.children].filter(row => row.visible && row.click)
        const at = rows.indexOf(column.focused)
        rows[(at + direction + rows.length + (at < 0 && direction < 0 ? 1 : 0)) % rows.length].forceActiveFocus(Qt.TabFocusReason)
    }

    function run(action) {
        close()
        action()
    }

    contentItem: Column {
        id: column
        Keys.onDownPressed: root.step(1)
        Keys.onUpPressed: root.step(-1)
        readonly property T.AbstractButton focused: Window.activeFocusItem as T.AbstractButton
        Keys.onReturnPressed: focused?.click()
        Keys.onEnterPressed: focused?.click()
        Label {
            leftPadding: 10
            height: 28
            width: parent.width
            verticalAlignment: Text.AlignVCenter
            text: root.isExcluded ? Session.excludedText(root.item) : Session.title(root.item) || Session.appName(root.item)
            color: Theme.muted
            font.pixelSize: Theme.small
        }
        Repeater {
            model: root.item.app && !root.isBilled ? Session.quickClients.filter(name => name !== root.item.client).slice(0, 4) : []
            MenuRow {
                required property string modelData
                swatch: Session.clientColor(modelData)
                text: modelData
                onClicked: root.run(() => Session.assignClient(root.item, modelData))
            }
        }
        MenuRow {
            visible: !!root.item.app && !root.isBilled && root.item.client !== Session.internalClient
            swatch: Session.clientColor(Session.internalClient)
            text: Session.label(Session.internalClient)
            onClicked: root.run(() => Session.assignClient(root.item, Session.internalClient))
        }
        MenuRow {
            visible: !!root.item.app && !root.isBilled
            glyph: "briefcase"
            text: "Assign to client…"
            onClicked: root.run(() => Session.assignRequested(root.item))
        }
        MenuRow {
            visible: !!root.item.from && !root.item.assigned && !root.isExcluded && !root.isBilled
            glyph: "timer"
            text: "Assign only this time…"
            onClicked: root.run(() => Session.assignRequested(Object.assign({}, root.item, {
                    once: true
                })))
        }
        MenuRow {
            visible: !!root.item.assigned && !root.isBilled
            glyph: "x"
            text: "Follow the rules again"
            onClicked: root.run(() => Session.assignBlock(root.item.from, root.item.to, null, null))
        }
        MenuRow {
            visible: !!root.item.lastDate
            glyph: "activity"
            text: "Show in Activity"
            onClicked: root.run(() => Session.entryOpened(root.item))
        }
        MenuRow {
            visible: !!root.item.ruleId
            glyph: "trash-2"
            text: "Remove rule “" + (root.item.keyword ?? "") + "”"
            onClicked: root.run(() => Session.deleteRule(Session.clientRules.find(rule => rule.id === root.item.ruleId)))
        }
        MenuRow {
            visible: root.isExcluded
            glyph: "undo"
            text: "Restore"
            onClicked: root.run(() => Session.restoreTime(root.item))
        }
        MenuRow {
            visible: Session.canExcludeTime(root.item)
            glyph: "circle-minus"
            text: "Exclude this time…"
            onClicked: root.run(() => Session.exclusionRequested(root.item))
        }
        MenuRow {
            visible: root.isBilled
            glyph: "circle-check"
            text: "Billed. Reopen it in Billing to change it"
            onClicked: root.run(() => Session.billingRequested(Format.month(root.item.lastDate ?? Session.date, 0)))
        }
        MenuRow {
            visible: !!root.item.entryId && !root.isBilled
            glyph: "pencil"
            text: "Edit…"
            onClicked: root.run(() => Session.breakRequested(root.item))
        }
        MenuRow {
            visible: !!root.item.entryId && !root.isBilled
            glyph: "trash-2"
            text: "Delete"
            onClicked: root.run(() => Session.deleteEntry(root.item))
        }
        MenuRow {
            visible: !!root.item.breakId && !root.isBilled
            glyph: "x"
            text: "Mark as away"
            onClicked: root.run(() => Session.clearBreak(root.item))
        }
        MenuRow {
            visible: !root.isExcluded
            glyph: "tag"
            text: "Change category…"
            onClicked: root.run(() => Session.categoryRequested(root.item))
        }
        Rectangle {
            visible: !root.item.breakId && !root.isExcluded
            width: parent.width
            height: 1
            color: Theme.strongBorder
            opacity: 0.4
        }
        MenuRow {
            visible: !root.item.breakId && !root.isExcluded
            glyph: "eye-off"
            text: Session.isUntitled(root.item) ? "Record titles of " + root.where + " again" : "Stop recording titles of " + root.where
            onClicked: root.run(() => Session.recordTitles(root.item, Session.isUntitled(root.item)))
        }
        MenuRow {
            visible: root.canExclude
            glyph: "monitor-off"
            text: Session.isIgnored(root.item) ? "Record " + root.where + " again" : "Do not record " + root.where
            onClicked: root.run(() => Session.ignoreApp(root.item, !Session.isIgnored(root.item)))
        }
    }
}
