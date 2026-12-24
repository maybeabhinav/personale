import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

/** The descriptions of a timesheet, one field per line, made for writing with the keyboard only. */
ListView {
    id: root
    required property var lines
    property bool narrow: false
    property bool showsProject: false
    property bool showsMoney: false
    property bool isOneMonth: true
    signal written(var line, string text)
    signal dropped(var line)
    signal finished
    signal wanted(int index)

    clip: true
    keyNavigationEnabled: false
    boundsBehavior: Flickable.StopAtBounds
    T.ScrollBar.vertical: ScrollThumb {}
    model: Rows {
        keys: ["date", "project"]
        items: root.lines
    }

    function write(index) {
        positionViewAtIndex(index, ListView.Contain)
        wanted(index)
    }

    function step(index) {
        if (index >= 0 && index < count)
            write(index)
    }

    /** The next line without a text. After the last one it begins at the top again. */
    function writeEmpty(from) {
        const empty = lines.map((line, index) => index).filter(index => lines[index].isMissing && !lines[index].isFixed)
        if (empty.length)
            write(empty.find(index => index >= from) ?? empty[0])
        else
            finished()
    }

    delegate: ColumnLayout {
        id: line
        required property var modelData
        required property int index
        width: ListView.view.width - 14
        spacing: 0

        function save() {
            field.text = field.text.trim() || (modelData.note ? "" : modelData.typed)
            if (field.text !== modelData.typed)
                root.written(modelData, field.text)
            else if (modelData.problem)
                root.dropped(modelData)
        }

        Connections {
            target: root
            function onWanted(index) {
                if (index === line.index)
                    field.forceActiveFocus()
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            spacing: 12
            Label {
                Layout.preferredWidth: 48
                text: Qt.formatDate(Format.parse(line.modelData.date), root.isOneMonth ? "ddd d" : "d MMM")
                color: field.activeFocus ? Theme.text : Theme.muted
            }
            Label {
                visible: root.showsProject
                Layout.preferredWidth: root.narrow ? 60 : 110
                text: line.modelData.project
                color: Theme.soft
            }
            Field {
                id: field
                readonly property string known: line.modelData.wanted
                Layout.fillWidth: true
                implicitHeight: 28
                text: known
                placeholderText: line.modelData.text
                readOnly: line.modelData.isFixed
                maximumLength: 1000
                Accessible.name: "Description, " + Format.longDate(line.modelData.date)
                onKnownChanged: text = known
                onEditingFinished: line.save()
                onActiveFocusChanged: {
                    if (activeFocus)
                        Qt.callLater(root.positionViewAtIndex, line.index, ListView.Contain)
                    else
                        cursorPosition = 0
                }
                Keys.onPressed: event => {
                    const isEnter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                    const isShift = event.modifiers & Qt.ShiftModifier
                    if (event.key === Qt.Key_D && event.modifiers & Qt.ControlModifier) {
                        if (!readOnly && line.index > 0)
                            text = root.lines[line.index - 1].wanted || text
                    } else if (isEnter && !isShift) {
                        line.save()
                        root.writeEmpty(line.index + 1)
                    } else if (isEnter || event.key === Qt.Key_Down) {
                        root.step(line.index + 1)
                    } else if (event.key === Qt.Key_Up) {
                        root.step(line.index - 1)
                    } else {
                        return
                    }
                    event.accepted = true
                }
                Component.onCompleted: cursorPosition = 0
            }
            Label {
                Layout.preferredWidth: 44
                horizontalAlignment: Text.AlignRight
                text: Format.decimal(line.modelData.hours)
                color: Theme.soft
            }
            Label {
                visible: root.showsMoney && !root.narrow
                Layout.preferredWidth: 90
                horizontalAlignment: Text.AlignRight
                font.features: Theme.figures
                text: Format.money(line.modelData.amount, line.modelData.currency)
                color: Theme.soft
            }
        }
        RowLayout {
            visible: line.modelData.problem !== ""
            Layout.fillWidth: true
            Layout.leftMargin: 60
            Layout.bottomMargin: 6
            spacing: 12
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: "Not saved. " + line.modelData.problem
                color: Theme.destructive
                font.pixelSize: Theme.small
            }
            AppButton {
                text: "Use the saved text"
                quiet: true
                focusPolicy: Qt.NoFocus
                implicitHeight: 24
                font.pixelSize: Theme.small
                onClicked: root.dropped(line.modelData)
            }
        }
        Label {
            visible: field.activeFocus && line.modelData.raw
            Layout.fillWidth: true
            Layout.leftMargin: 60
            Layout.bottomMargin: 6
            wrapMode: Text.WordWrap
            maximumLineCount: 3
            text: (Settings.windowTitles && line.modelData.isMissing ? "Printed:  " : "Only for you:  ") + line.modelData.titles
            color: Theme.muted
            font.pixelSize: Theme.small
        }
    }
}
