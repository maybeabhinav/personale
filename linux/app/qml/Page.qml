import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Flickable {
    id: page
    default property alias content: body.data
    property alias header: head.data
    property int maximumWidth: Theme.widePage
    property bool isBlank: false
    readonly property int margin: width < 560 ? Theme.pad : Theme.loose
    contentWidth: width
    contentHeight: column.implicitHeight + 2 * margin
    boundsBehavior: Flickable.StopAtBounds
    clip: true
    T.ScrollBar.vertical: ScrollThumb {}

    function scroll(pages) {
        contentY = Math.max(0, Math.min(contentHeight - height, contentY + pages * height * 0.8))
    }

    function holds(item) {
        for (let at = item; at; at = at.parent)
            if (at === column)
                return true
        return false
    }

    function shows(item) {
        const top = item.mapToItem(page, 0, 0).y
        return top > -1 && top + item.height < height + 1
    }

    function reveal(item) {
        if (!item)
            return
        const top = item.mapToItem(contentItem, 0, 0).y
        contentY = Math.max(0, Math.min(contentHeight - height, Math.max(top + item.height + 20 - height, Math.min(top - 20, contentY))))
    }

    ColumnLayout {
        id: column
        x: Math.round((page.width - width) / 2)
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
