import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

/** An error is above an open dialog. Everything else stays below it. */
T.Popup {
    id: toast
    property string message
    property bool isError: false
    property var undo
    property var history: []
    property bool undoing: false
    property real sidebar: 0
    property bool isRaised: false
    readonly property real start: isRaised ? 0 : sidebar
    parent: T.Overlay.overlay
    z: isRaised ? 2 : -1
    x: Math.round((parent.width + start - width) / 2)
    y: isRaised ? 12 : parent.height - height - 66
    width: Math.min(row.implicitWidth + 28, parent.width - start - 40)
    height: 44
    leftPadding: 14
    rightPadding: 14
    closePolicy: T.Popup.NoAutoClose
    background: Rectangle {
        radius: Theme.radius
        color: Theme.secondary
        border.color: toast.isError ? Theme.destructive : Theme.strongBorder
    }
    enter: Transition {
        NumberAnimation {
            property: "opacity"
            from: 0
            to: 1
            duration: 150
        }
    }
    exit: Transition {
        NumberAnimation {
            property: "opacity"
            to: 0
            duration: 150
        }
    }

    function show(text, undoAction, error) {
        message = text
        undo = undoAction
        if (undoAction)
            history = [...history,
                {
                    message: text,
                    action: undoAction
                }
            ].slice(-30)
        isError = error ?? false
        open()
        timer.restart()
    }

    function undoLast() {
        if (history.length === 0) {
            show("Nothing to undo", undefined)
            return
        }
        if (undoing)
            return
        const last = history[history.length - 1]
        undoing = true
        last.action((ok, answer, raw) => {
            const data = raw ?? answer
            undoing = false
            const isFinal = !ok && data?.status >= 400 && data.status < 500
            if (!ok && !isFinal)
                return
            history = history.filter(entry => entry !== last)
            show(ok ? "Undone: " + last.message : "Not undone. " + (data.message || last.message), undefined, !ok)
        })
    }

    function forget() {
        history = []
        hide()
    }

    function hide() {
        close()
        undo = undefined
    }

    Timer {
        id: timer
        interval: toast.isError ? 10000 : 6000
        onTriggered: toast.hide()
    }
    contentItem: RowLayout {
        id: row
        spacing: 10
        HoverHandler {
            onHoveredChanged: hovered ? timer.stop() : timer.restart()
        }
        Icon {
            visible: toast.isError
            name: "triangle-alert"
            color: Theme.destructive
        }
        Label {
            Layout.fillWidth: true
            Layout.maximumWidth: Math.ceil(implicitWidth)
            text: toast.message
        }
        AppButton {
            visible: toast.undo !== undefined
            text: "Undo"
            quiet: true
            hint: "Ctrl+Z"
            implicitHeight: 28
            onClicked: toast.undoLast()
        }
        AppButton {
            glyph: "x"
            quiet: true
            hint: "Close"
            focusPolicy: Qt.NoFocus
            implicitHeight: 28
            implicitWidth: 28
            onClicked: toast.hide()
        }
    }
}
