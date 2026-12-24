import QtQuick
import QtQuick.Layouts

/** Rows of settings that a filter can narrow. The title finds all of them. */
ColumnLayout {
    property string title
    property string filter
    readonly property bool isFound: [...children].some(child => child.isFound === true)
    Layout.fillWidth: true
    spacing: Theme.pad
}
