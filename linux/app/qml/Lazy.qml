import QtQuick

/** A dialog that is read from the program after the first page is there, and made on its first use. */
QtObject {
    id: root
    required property Item host
    required property url source
    property var values: ({})
    property var made: null
    readonly property bool visible: made?.visible ?? false
    readonly property Component early: Session.hasStarted ? Qt.createComponent(source, Component.Asynchronous) : null

    function get() {
        if (!made)
            made = Qt.createComponent(source).createObject(host, values)
        return made
    }
}
