import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

T.Popup {
    id: root
    property var options: []
    property string placeholder: "Search"
    property string heading
    property string createLabel
    property string dateLabel
    property var handler
    property var search
    property var results: []
    property string searched
    property int asked: 0
    readonly property var matches: {
        const words = field.text.trim().toLowerCase().split(/\s+/)
        const found = options.filter(option => {
            const text = (option.label + " " + (option.detail ?? "") + " " + (option.keys ?? "")).toLowerCase()
            return words.every(word => text.includes(word))
        })
        const typed = field.text.trim()
        if (createLabel && typed && !options.some(option => option.label.toLowerCase() === typed.toLowerCase()))
            found.push({
                label: createLabel.arg(typed),
                value: typed,
                glyph: "plus"
            })
        const date = dateLabel ? Format.readDate(typed) : ""
        found.push(...results)
        if (date && date <= Session.today && !found.some(option => option.detail === date))
            found.unshift({
                label: dateLabel.arg(Format.longDate(date)),
                detail: date,
                value: date,
                glyph: "calendar"
            })
        return found
    }

    parent: T.Overlay.overlay
    x: Math.round((parent.width - width) / 2)
    y: Math.min(110, parent.height * 0.15)
    width: Math.min(520, parent.width - Theme.wide)
    height: Math.min(parent.height - y - Theme.loose, headHeight + Theme.line + 2 * Theme.snug + Math.max(1, Math.min(matches.length, 9)) * Theme.rowHeight)
    readonly property int headHeight: Theme.tallRowHeight
    modal: true
    focus: true
    T.Overlay.modal: Rectangle {
        color: Theme.scrim
    }
    background: Surface {
        color: Theme.card
    }

    function choose(settings) {
        later.stop()
        options = settings.options
        placeholder = settings.placeholder ?? ""
        heading = settings.heading ?? ""
        createLabel = settings.createLabel ?? ""
        dateLabel = settings.dateLabel ?? ""
        handler = settings.handler
        search = settings.search
        results = []
        field.text = ""
        list.currentIndex = 0
        open()
    }

    function accept(option) {
        if (!option)
            return
        const act = handler
        close()
        act(option.value)
    }

    onOpened: (heading ? list : field).forceActiveFocus()

    Timer {
        id: later
        interval: 80
        onTriggered: {
            const request = ++root.asked
            const text = field.text.trim()
            if (text.length < 2) {
                root.results = []
                root.searched = text
            } else
                root.search(text, found => {
                    if (request !== root.asked)
                        return
                    root.results = found
                    root.searched = text
                })
        }
    }

    contentItem: ColumnLayout {
        spacing: 0
        Label {
            visible: root.heading !== ""
            Layout.fillWidth: true
            Layout.preferredHeight: root.headHeight
            leftPadding: Theme.pad
            rightPadding: Theme.pad
            verticalAlignment: Text.AlignVCenter
            text: root.heading
            font.pixelSize: Theme.heading
            font.weight: Theme.strong
        }
        T.TextField {
            id: field
            visible: root.heading === ""
            Layout.fillWidth: true
            Layout.preferredHeight: root.headHeight
            leftPadding: 2 * Theme.pad + Theme.icon
            rightPadding: Theme.pad
            verticalAlignment: TextInput.AlignVCenter
            color: Theme.text
            font.family: Theme.family
            font.pixelSize: Theme.heading
            selectionColor: Theme.primary
            selectedTextColor: Theme.primaryInk
            Accessible.name: root.placeholder
            onTextChanged: {
                list.currentIndex = 0
                root.asked++
                if (root.search)
                    later.restart()
            }
            onAccepted: {
                const option = root.matches[list.currentIndex]
                if (root.searched === text.trim() || !root.results.includes(option))
                    root.accept(option)
            }
            Keys.onDownPressed: list.incrementCurrentIndex()
            Keys.onUpPressed: list.decrementCurrentIndex()
            Icon {
                name: "search"
                x: Theme.pad
                anchors.verticalCenter: parent.verticalCenter
            }
            Label {
                x: field.leftPadding
                anchors.verticalCenter: parent.verticalCenter
                visible: field.text === ""
                text: root.placeholder
                color: Theme.muted
                font.pixelSize: Theme.heading
            }
        }
        Line {
            Layout.fillWidth: true
        }
        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: Theme.snug
            clip: true
            model: root.matches
            Accessible.name: root.heading
            Keys.onReturnPressed: root.accept(root.matches[currentIndex])
            Keys.onEnterPressed: root.accept(root.matches[currentIndex])
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationWraps: true
            highlightMoveDuration: 0
            T.ScrollBar.vertical: ScrollThumb {}
            delegate: Column {
                id: option
                required property var modelData
                required property int index
                readonly property string group: field.text.trim() === "" && root.matches[index - 1]?.group !== modelData.group ? modelData.group ?? "" : ""
                width: ListView.view.width
                Label {
                    visible: option.group !== ""
                    width: parent.width
                    height: Theme.rowHeight
                    leftPadding: Theme.snug
                    bottomPadding: Theme.tight
                    verticalAlignment: Text.AlignBottom
                    text: option.group
                    color: Theme.muted
                    font.pixelSize: Theme.small
                    font.weight: Theme.strong
                }
                MenuRow {
                    focusPolicy: Qt.NoFocus
                    highlighted: option.ListView.isCurrentItem
                    glyph: option.modelData.glyph ?? ""
                    swatch: option.modelData.color
                    isSplit: !!option.modelData.isSplit
                    isDanger: !!option.modelData.isDanger
                    text: option.modelData.label
                    detail: option.modelData.detail ?? ""
                    keys: option.modelData.keys ?? ""
                    onHoveredChanged: if (hovered)
                        list.currentIndex = option.index
                    onClicked: root.accept(option.modelData)
                }
            }
            Label {
                anchors.centerIn: parent
                visible: list.count === 0
                text: root.search && field.text.trim() !== root.searched ? "Searching…" : "No match"
                color: Theme.muted
            }
        }
    }
}
