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
    opacity: enabled ? 1 : 0.5
    leftPadding: Theme.gap
    rightPadding: Theme.wide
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
        spacing: Theme.snug
        Swatch {
            visible: picker.swatches && picker.currentText !== ""
            anchors.verticalCenter: parent.verticalCenter
            tint: Theme.category(picker.currentText)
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
        size: Theme.smallIcon
        x: picker.width - width - Theme.snug
        y: (picker.height - height) / 2
    }
    background: Rectangle {
        radius: Theme.controlRadius
        color: picker.hovered || picker.down || picker.popup.visible ? Theme.hover : Theme.secondary
        FocusRing {
            control: picker
        }
    }
    delegate: MenuRow {
        required property var modelData
        required property int index
        text: modelData.label
        detail: modelData.detail ?? ""
        swatch: picker.swatches ? Theme.category(modelData.label) : undefined
        highlighted: picker.highlightedIndex === index
        isChosen: picker.currentIndex === index
    }
    popup: T.Popup {
        y: picker.height + Theme.tight
        width: Math.max(picker.width, 180)
        height: Math.min(contentItem.implicitHeight + 2 * padding, 320)
        padding: Theme.tight
        margins: Theme.snug
        contentItem: ListView {
            clip: true
            implicitHeight: contentHeight
            model: picker.popup.visible ? picker.delegateModel : null
            currentIndex: picker.highlightedIndex
            boundsBehavior: Flickable.StopAtBounds
            T.ScrollBar.vertical: ScrollThumb {}
        }
        background: Surface {}
    }
}
