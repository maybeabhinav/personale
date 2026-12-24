import QtQuick
import QtQuick.Layouts

Dialog {
    id: root
    width: Math.min(720, parent.width - 32)
    readonly property var groups: [
        {
            title: "Go",
            keys: [["Ctrl K", "Search everything"], ["Ctrl 1 – 5", "Go to a page"], ["Ctrl ,", "Settings"], ["← →", "Earlier, later"], ["T", "Today"], ["/", "Filter"], ["PgUp PgDn", "Scroll"], ["Esc", "Close or go back"], ["Ctrl Q", "Quit"]]
        },
        {
            title: "Assign",
            keys: [["J K", "Move in the list"], ["Enter", "Assign the selected row"], ["1 – 9", "To client 1 to 9"], ["0", "Not client work"], ["A", "Always, with a rule"], ["C", "Choose a client"], ["G", "Change the category"], ["M", "Menu of the row, also in Billing"], ["X", "Select several rows"], ["Shift J K", "Select the next rows"]]
        },
        {
            title: "Time",
            keys: [["N", "Add time"], ["R", "Review the day"], ["S", "Skip in the review"], ["Ctrl Enter", "Start or end a focus session"], ["Ctrl Shift Enter", "Work for a client, or stop"]]
        },
        {
            title: "Timeline in Activity",
            keys: [["+ –", "Zoom, also Ctrl and wheel"], ["W", "Whole day"], ["Wheel", "Move when zoomed"], ["Drag", "Choose a time"]]
        },
        {
            title: "Timesheet",
            keys: [["↓", "Write the first line without a text"], ["Enter", "Save, next line without a text"], ["Shift Enter", "Next line, also ↓ and ↑"], ["Ctrl D", "Repeat the line above"]]
        },
        {
            title: "Undo",
            keys: [["Ctrl Z", "Undo, up to 30 changes"]]
        }
    ]
    Label {
        text: "Keyboard shortcuts"
        font.pixelSize: 15
        font.weight: Font.DemiBold
    }
    GridLayout {
        Layout.fillWidth: true
        columns: root.width > 560 ? 2 : 1
        columnSpacing: 32
        rowSpacing: 20
        uniformCellWidths: true
        Repeater {
            model: root.groups
            ColumnLayout {
                id: group
                required property var modelData
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: 8
                SectionTitle {
                    text: group.modelData.title
                }
                Repeater {
                    model: group.modelData.keys
                    RowLayout {
                        id: line
                        required property var modelData
                        Layout.fillWidth: true
                        Label {
                            Layout.preferredWidth: 104
                            text: line.modelData[0]
                            color: Theme.soft
                            font.weight: Font.Medium
                        }
                        Label {
                            Layout.fillWidth: true
                            text: line.modelData[1]
                            color: Theme.muted
                        }
                    }
                }
            }
        }
    }
    buttons: [
        Item {
            Layout.fillWidth: true
        },
        AppButton {
            text: "Close"
            onClicked: root.close()
        }
    ]
}
