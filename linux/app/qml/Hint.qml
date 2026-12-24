import QtQuick

Item {
    id: hint
    property string text
    property string keys
    property int delay: Theme.hintDelay
    property bool beside: false
    onVisibleChanged: {
        if (visible)
            Session.hint = hint
        else if (Session.hint === hint)
            Session.hint = null
    }
}
