import QtQuick
import QtQuick.Templates as T

T.ComboBox {
    id: picker
    property string prefix
    property bool swatches: false
    property bool opening: false
    implicitHeight: Theme.controlHeight
    implicitWidth: 180
    focusPolicy: Qt.TabFocus
    leftPadding: 10
    rightPadding: 28
    textRole: "label"
    valueRole: "value"
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }

    function act() {
        opening = true
        popup.open()
    }
    Keys.onReleased: event => {
        if (!opening || event.isAutoRepeat || event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter)
            return
        opening = false
        event.accepted = true
    }

    contentItem: Row {
        spacing: 8
        Rectangle {
            visible: picker.swatches && picker.currentText !== ""
            width: 8
            height: 8
            radius: 4
            anchors.verticalCenter: parent.verticalCenter
            color: Theme.category(picker.currentText)
        }
        Label {
            width: parent.width - x
            height: parent.height
            verticalAlignment: Text.AlignVCenter
            text: picker.currentIndex < 0 ? picker.displayText : picker.prefix + picker.currentText
            color: picker.currentIndex < 0 ? Theme.muted : Theme.text
        }
    }
    indicator: Icon {
        name: "chevron-down"
        size: 14
        x: picker.width - width - 9
        y: (picker.height - height) / 2
    }
    background: Rectangle {
        radius: Theme.controlRadius
        color: picker.hovered || picker.popup.visible ? Theme.hover : Theme.secondary
        FocusRing {
            control: picker
        }
    }
    delegate: T.ItemDelegate {
        id: option
        required property var modelData
        required property int index
        width: ListView.view.width
        implicitHeight: 30
        highlighted: picker.highlightedIndex === index
        contentItem: Row {
            leftPadding: 8
            spacing: 8
            Rectangle {
                visible: picker.swatches
                width: 8
                height: 8
                radius: 4
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.category(option.modelData.label)
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: option.modelData.label
                font.weight: picker.currentIndex === option.index ? Font.DemiBold : Font.Normal
            }
        }
        background: Rectangle {
            radius: 4
            color: option.highlighted ? Theme.hover : "transparent"
        }
    }
    popup: T.Popup {
        y: picker.height + 4
        width: Math.max(picker.width, 180)
        height: Math.min(contentItem.implicitHeight + 8, 320)
        padding: 4
        margins: 8
        contentItem: ListView {
            clip: true
            implicitHeight: contentHeight
            model: picker.popup.visible ? picker.delegateModel : null
            currentIndex: picker.highlightedIndex
            boundsBehavior: Flickable.StopAtBounds
            T.ScrollBar.vertical: ScrollThumb {}
        }
        background: Rectangle {
            color: Theme.secondary
            border.color: Theme.strongBorder
            radius: Theme.radius
        }
    }
}
