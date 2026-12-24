import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Flickable {
    id: page
    default property alias content: column.data
    property int maximumWidth: 1640
    contentWidth: width
    contentHeight: column.implicitHeight + 40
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
        y: 20
        width: Math.min(page.width - 40, page.maximumWidth)
        spacing: Theme.gap
    }
}
