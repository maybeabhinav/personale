import QtQuick

Item {
    id: hint
    property string text
    property int delay: Theme.hintDelay
    property bool beside: false
    onVisibleChanged: {
        if (visible)
            Session.hint = hint
        else if (Session.hint === hint)
            Session.hint = null
    }
}
