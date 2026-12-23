pragma Singleton
import QtQuick

QtObject {
    readonly property var desktop: Settings.desktopColors ? Desktop.colors : ({})
    readonly property bool follows: !!desktop.background && !!desktop.foreground && !!desktop.accent
    readonly property color background: follows ? desktop.background : "#101014"
    readonly property color text: follows ? desktop.foreground : "#e6e6ea"
    readonly property color primary: follows ? desktop.accent : "#7b56d2"
    readonly property color card: follows ? mix(0.04) : "#17171c"
    readonly property color raised: follows ? mix(0.08) : "#1f1f25"
    readonly property color secondary: follows ? mix(0.12) : "#26262d"
    readonly property color hover: follows ? mix(0.17) : "#2e2e36"
    readonly property color border: follows ? mix(0.14) : "#2b2b31"
    readonly property color strongBorder: follows ? mix(0.4) : "#5c5c68"
    readonly property color soft: follows ? mix(0.8) : "#b4b4be"
    readonly property color muted: follows ? mix(0.62) : "#92929e"
    readonly property color primaryHover: follows ? Qt.tint(primary, fade(text, 0.15)) : "#8a67dc"
    readonly property color primaryText: follows ? primary : "#ab8ff2"
    readonly property color primaryInk: follows && 0.3 * primary.r + 0.59 * primary.g + 0.11 * primary.b > 0.55 ? "#101014" : "#fafafa"
    readonly property color accent: follows ? primary : "#00ccb8"
    readonly property color success: "#2bab7c"
    readonly property color warning: "#f59f0a"
    readonly property color destructive: "#f0605f"

    readonly property int small: 11
    readonly property int body: 13
    readonly property int title: 20
    readonly property int display: 34
    readonly property string family: "Inter Variable"

    readonly property int gap: 12
    readonly property int pad: 16
    readonly property int radius: 8
    readonly property int controlRadius: 6
    readonly property int controlHeight: 32

    readonly property var categories: ({
            "Code": "#7c5cfc",
            "Browsing": "#f5a623",
            "Communication": "#d64d8a",
            "Design": "#00ccbf",
            "Writing": "#35a882",
            "Media": "#a3bf4b",
            "Utilities": "#6b7280",
            "Reading": "#3b82f6",
            "Documenting": "#5bbd9a",
            "Learning": "#5aa2f7",
            "Email": "#e2719f",
            "Messaging": "#e88fb4",
            "Meetings": "#c8577f",
            "In Person Meetings": "#b4567a",
            "Customer Support": "#d9738f",
            "Admin": "#a3895d",
            "Finance": "#c2a14d",
            "Hiring": "#b88a6a",
            "Marketing": "#e0865a",
            "Gaming": "#b565d8",
            "Entertainment": "#c58af0",
            "Break": "#7f9172"
        })
    readonly property var clients: ["#7c5cfc", "#00ccbf", "#f5a623", "#d64d8a", "#3b82f6", "#35a882", "#e0865a", "#b565d8", "#5aa2f7", "#c2a14d", "#e2719f"]

    function category(name) {
        return categories[name] ?? "#5b6372"
    }

    function mix(share) {
        return Qt.rgba(background.r + (text.r - background.r) * share, background.g + (text.g - background.g) * share, background.b + (text.b - background.b) * share, 1)
    }
    function fade(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha)
    }
}
