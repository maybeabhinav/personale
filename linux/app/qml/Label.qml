import QtQuick

Text {
    color: Theme.text
    font.pixelSize: Theme.body
    font.features: /^[<+−\d€$£¥₹]/.test(text) ? {
        "tnum": 1
    } : {}
    elide: Text.ElideRight
    textFormat: Text.PlainText
}
