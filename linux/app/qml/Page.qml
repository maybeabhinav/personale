import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Flickable {
    id: page
    default property alias content: body.data
    property alias header: head.data
    /** Stays at the lower edge of the window. */
    property AssignBar dock: null
    onDockChanged: dock.parent = dockBody
    readonly property real dockHeight: dockCard.visible ? dockCard.height : 0
    readonly property real space: height - dockHeight
    property int maximumWidth: Theme.widePage
    property bool isBlank: false
    readonly property int margin: Theme.pageMargin(width)
    contentWidth: width
    contentHeight: column.implicitHeight + 2 * margin + dockHeight
    boundsBehavior: Flickable.StopAtBounds
    clip: true
    T.ScrollBar.vertical: ScrollThumb {}

    function scroll(pages) {
        contentY = Math.max(0, Math.min(contentHeight - height, contentY + pages * space * 0.8))
    }

    function holds(item) {
        for (let at = item; at; at = at.parent)
            if (at === column)
                return true
        return false
    }

    function shows(item) {
        const top = item.mapToItem(page, 0, 0).y
        return top > -1 && top + item.height < space + 1
    }

    function reveal(item) {
        if (!item)
            return
        const top = item.mapToItem(contentItem, 0, 0).y
        contentY = Math.max(0, Math.min(contentHeight - height, Math.max(top + item.height + 20 - space, Math.min(top - 20, contentY))))
    }

    Rectangle {
        id: dockCard
        parent: page
        z: 1
        visible: page.dock?.isShown ?? false
        y: page.height - height
        width: page.width
        height: dockBody.implicitHeight + 2 * Theme.gap
        color: Theme.card
        Line {
            width: parent.width
        }
        ColumnLayout {
            id: dockBody
            x: column.x
            anchors.verticalCenter: parent.verticalCenter
            width: column.width
        }
    }
    ColumnLayout {
        id: column
        x: Theme.pageLeft(page.width)
        y: page.margin
        width: Math.min(page.width - 2 * page.margin, page.maximumWidth)
        spacing: Theme.gap
        ColumnLayout {
            id: head
            Layout.fillWidth: true
        }
        ColumnLayout {
            id: body
            Layout.fillWidth: true
            spacing: Theme.gap
            enabled: !page.isBlank
            opacity: page.isBlank ? 0 : 1
            Behavior on opacity {
                enabled: !page.isBlank
                NumberAnimation {
                    duration: Theme.motion
                    easing.type: Theme.easing
                }
            }
        }
    }
}
