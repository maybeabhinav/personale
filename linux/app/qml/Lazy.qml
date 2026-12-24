import QtQuick

QtObject {
    id: root
    required property Item host
    default required property Component source
    property var made: null
    readonly property bool visible: made?.visible ?? false

    function get() {
        if (!made)
            made = source.createObject(host)
        return made
    }
}
