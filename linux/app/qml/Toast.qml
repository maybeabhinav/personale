import QtQuick
import QtQuick.Layouts

Rectangle {
    id: toast
    property string message
    property bool isError: false
    property var undo
    property var history: []
    property bool undoing: false
    visible: opacity > 0
    opacity: 0
    property real space: 600
    width: Math.min(row.implicitWidth + 28, space)
    height: 44
    radius: Theme.radius
    color: Theme.secondary
    border.color: isError ? Theme.destructive : Theme.strongBorder
    Behavior on opacity {
        NumberAnimation {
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
        opacity = 1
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
        opacity = 0
        undo = undefined
    }

    Timer {
        id: timer
        interval: toast.isError ? 10000 : 6000
        onTriggered: toast.hide()
    }
    HoverHandler {
        onHoveredChanged: hovered ? timer.stop() : timer.restart()
    }
    RowLayout {
        id: row
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        spacing: 10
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
            implicitHeight: 28
            implicitWidth: 28
            onClicked: toast.hide()
        }
    }
}
