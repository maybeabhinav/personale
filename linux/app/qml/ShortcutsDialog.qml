import QtQuick
import QtQuick.Layouts

Dialog {
    id: root
    heading: "Keyboard shortcuts"
    width: Math.min(720, parent.width - 32)
    readonly property var groups: [
        {
            title: "Go",
            keys: [["Ctrl K", "Search everything"], ["Ctrl 1 – 5", "Go to a page"], ["Ctrl ,", "Settings"], ["← →", "Earlier, later"], ["T", "Today"], ["/", "Filter"], ["PgUp PgDn", "Scroll"], ["Esc", "Deselect, close or go back"], ["Ctrl Q", "Quit"]]
        },
        {
            title: "Assign",
            keys: [["J K", "Move in the list"], ["Enter", "Take the suggestion, or assign"], ["1 – 9", "To client 1 to 9"], ["0", "Not client work"], ["A", "Always, with a rule"], ["C", "Choose a client"], ["G", "Change the category"], ["M", Settings.billing ? "Menu of the row, also in Billing" : "Menu of the row"], ["X", "Select several rows"], ["Shift J K", "Select the next rows"]]
        },
        {
            title: "Time",
            keys: [["N", "Add time"], ["R", "Review the day"], ["S", "Skip in the review"], ["Shift Enter", "Accept all suggestions"], ["Ctrl Enter", "Start or end a focus session"], ["Ctrl Shift Enter", "Work for a client, or stop"]]
        },
        {
            title: "Timeline",
            keys: [["+ –", "Zoom, also Ctrl and wheel"], ["W", "Whole day, or active hours"], ["Wheel", "Move when zoomed"], ["Drag", "Choose a time in Activity"]]
        },
        {
            title: Settings.billing ? "Timesheet" : "Hours of a client",
            keys: [["↓", "First line with no text"], ["Enter", "Save, next line with no text"], ["Shift Enter", "Next line, also ↓ and ↑"], ["Ctrl D", "Repeat the line above"]]
        },
        {
            title: "Undo",
            keys: [["Ctrl Z", "Undo, up to 30 changes"]]
        }
    ]
    GridLayout {
        Layout.fillWidth: true
        columns: root.width > 560 ? 2 : 1
        columnSpacing: Theme.wide
        rowSpacing: Theme.loose
        uniformCellWidths: true
        Repeater {
            model: root.groups
            ColumnLayout {
                id: group
                required property var modelData
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: Theme.snug
                SectionTitle {
                    text: group.modelData.title
                }
                Repeater {
                    model: group.modelData.keys
                    RowLayout {
                        id: line
                        required property var modelData
                        Layout.fillWidth: true
                        Item {
                            Layout.preferredWidth: 104
                            implicitHeight: cap.implicitHeight
                            KeyCap {
                                id: cap
                                text: line.modelData[0]
                            }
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
