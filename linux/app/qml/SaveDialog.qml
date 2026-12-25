import QtQuick
import QtQuick.Layouts

/** A form with buttons of its own, then "Cancel" and the one that saves. */
Dialog {
    id: root
    property alias extras: left.data
    /** Without a text there is no such button. */
    property string action: "Save"
    property bool isDanger: false
    property bool canSave: true
    property bool saving: false
    signal confirmed

    /** The dialog stays open with the reason when nothing was saved. */
    function finish(ok, message) {
        saving = false
        if (ok)
            close()
        else
            problem = message
    }

    buttons: [
        RowLayout {
            id: left
            spacing: Theme.snug
        },
        Item {
            Layout.fillWidth: true
        },
        AppButton {
            text: "Cancel"
            variant: "quiet"
            onClicked: root.close()
        },
        AppButton {
            visible: root.action !== ""
            text: root.action
            variant: root.isDanger ? "danger" : "primary"
            enabled: Api.online && !root.saving && root.canSave
            busy: root.saving
            onClicked: root.confirmed()
        }
    ]
}
