import QtQuick
import QtQuick.Layouts

Dialog {
    id: root
    Label {
        text: "Keyboard shortcuts"
        font.pixelSize: 15
        font.weight: Font.DemiBold
    }
    Repeater {
        model: [["Ctrl K", "Search clients, pages, dates"], ["Ctrl 1 – 5", "Go to a page"], ["Ctrl ,", "Settings"], ["← →", "Earlier, later"], ["T", "Today"], ["J K", "Move in the list"], ["Enter", "Assign the selected row"], ["1 – 9", "Assign it to client 1 to 9"], ["0", "It is not client work"], ["X", "Select several rows, also Shift J K"], ["C", "Choose a client"], ["G", "Change its category"], ["N", "Add time"], ["R", "Review the day"], ["S", "Skip an item in the review"], ["M", "Menu of the selected row"], ["Esc", "Close a session or a client"], ["/", "Filter"], ["Ctrl Z", "Undo the last change"], ["Ctrl Enter", "Start or end focus"], ["Ctrl Q", "Quit"]]
        RowLayout {
            id: line
            required property var modelData
            Layout.fillWidth: true
            Layout.topMargin: -6
            Label {
                Layout.preferredWidth: 110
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
