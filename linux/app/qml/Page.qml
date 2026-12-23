import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Flickable {
    id: page
    default property alias content: column.data
    property int maximumWidth: 1240
    contentWidth: width
    contentHeight: column.implicitHeight + 40
    boundsBehavior: Flickable.StopAtBounds
    clip: true
    T.ScrollBar.vertical: ScrollThumb {}

    function scroll(pages) {
        contentY = Math.max(0, Math.min(contentHeight - height, contentY + pages * height * 0.8))
    }

    ColumnLayout {
        id: column
        x: Math.round((page.width - width) / 2)
        y: 20
        width: Math.min(page.width - 40, page.maximumWidth)
        spacing: Theme.gap
    }
}
