import QtQuick

Text {
    color: Theme.text
    font.pixelSize: Theme.body
    font.features: Theme.figureStarts.includes(text.charAt(0)) ? Theme.figures : Theme.words
    lineHeight: wrapMode === Text.NoWrap ? 1 : Theme.lineHeight
    elide: Text.ElideRight
    textFormat: Text.PlainText
}
