import QtQuick
import QtQuick.Layouts

Dialog {
    id: root
    heading: "Keyboard shortcuts"
    width: Math.min(720, parent.width - 32)
    /** Each line is the keys that do the same, then what they do. */
    readonly property var groups: ({
            "Go": [[["Ctrl K"], "Search everything"], [["Ctrl 1 – 5"], "Go to a page"], [["Ctrl ,"], "Settings"], [["←", "["], "Earlier"], [["→", "]"], "Later"], [["T"], "Today"], [["/", "Ctrl F"], "Filter"], [["Tab"], "Next control, Enter presses it"], [["PgUp", "PgDn"], "Scroll"], [["Esc"], "Deselect, close or go back"], [["?", "F1"], "This list"], [["Ctrl W"], "Close the window"], [["Ctrl Q"], "Quit"]],
            "Assign": [[["J", "↓"], "Next row"], [["K", "↑"], "Previous row"], [["Enter"], "Take the suggestion, or assign"], [["1 – 9"], "To client 1 to 9, in Clients open it"], [["0"], "Not client work"], [["A"], "Always, or the open days"], [["Ctrl A"], "See the rule of a message"], [["C"], "Choose a client"], [["G"], "Change the category"], [["M", "Menu"], Settings.billing ? "Menu of the row, also in Billing" : "Menu of the row"], [["X", "Ctrl click"], "Select several rows"], [["Shift J", "Shift K"], "Select the next rows"]],
            "Time": [[["N"], "Add time"], [["R"], "Review the day"], [["S", "J"], "Skip in the review"], [["K"], "Back to the skipped item"], [["P"], "Parts of an item or of pauses"], [["Enter"], "Pauses, no input: it was work"], [["0"], "Pauses, no input: it was a break"], [["Shift Enter"], "Accept all suggestions"], [["Ctrl Enter"], "Start or end a focus session"], [["Ctrl Shift Enter"], "Work for a client, or stop"]],
            "Timeline": [[["+", "Ctrl wheel"], "Zoom in Activity"], [["–"], "Show more of the day"], [["W", "Double click"], "Whole day"], [["Wheel"], "Move when zoomed"], [["Drag"], "Choose a time in Activity"], [["←", "→"], "Next block, after Tab"]],
            [Settings.billing ? "Timesheet" : "Hours of a client"]: [[["↓"], "First line with no text"], [["Enter"], "Save, next line with no text"], [["Shift Enter", "↓"], "Next line"], [["Ctrl D"], "Repeat the line above"]],
            "Undo": [[["Ctrl Z"], "Undo, up to 30 changes"]]
        })
    GridLayout {
        Layout.fillWidth: true
        columns: root.width > 560 ? 2 : 1
        columnSpacing: Theme.wide
        rowSpacing: Theme.loose
        uniformCellWidths: true
        Repeater {
            model: Object.keys(root.groups)
            ColumnLayout {
                id: group
                required property string modelData
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: Theme.snug
                SectionTitle {
                    text: group.modelData
                }
                Repeater {
                    model: root.groups[group.modelData]
                    RowLayout {
                        id: line
                        required property var modelData
                        Layout.fillWidth: true
                        Flow {
                            Layout.preferredWidth: Theme.sized(112)
                            Layout.alignment: Qt.AlignTop
                            spacing: Theme.tight
                            Repeater {
                                model: line.modelData[0]
                                KeyCap {
                                    required property string modelData
                                    text: modelData
                                }
                            }
                        }
                        Paragraph {
                            lineHeight: 1
                            text: line.modelData[1]
                            color: Theme.muted
                        }
                    }
                }
            }
        }
    }
}
