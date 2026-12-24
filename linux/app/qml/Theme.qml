pragma Singleton
import QtQuick

QtObject {
    readonly property var desktop: Settings.appearance === "desktop" ? Desktop.colors : ({})
    readonly property bool follows: !!desktop.background && !!desktop.foreground && !!desktop.accent
    readonly property bool isLight: follows ? luminance(desktop.background) > 0.4 : Settings.appearance === "light"
    readonly property var dark: ({
            background: "#101014",
            card: "#17171c",
            raised: "#1f1f25",
            secondary: "#26262d",
            hover: "#30303a",
            border: "#2b2b31",
            strongBorder: "#5c5c68",
            text: "#e6e6ea",
            soft: "#b4b4be",
            muted: "#92929e",
            primary: "#7b56d2",
            primaryHover: "#8a67dc",
            primaryText: "#ab8ff2",
            accent: "#00ccb8",
            success: "#2bab7c",
            warning: "#f59f0a",
            destructive: "#f0605f",
            clients: ["#b7a3f5", "#74cfe0", "#efc674", "#f295ad", "#8fd6a3", "#8fb5f2", "#f0a47e", "#dd9fe6", "#c5d67a", "#cfb093", "#86cfbd"]
        })
    readonly property var light: ({
            background: "#f4f3f7",
            card: "#ffffff",
            raised: "#f3f2f7",
            secondary: "#eae8f0",
            hover: "#dedbe7",
            border: "#dfdde7",
            strongBorder: "#9390a2",
            text: "#1c1b22",
            soft: "#454350",
            muted: "#696676",
            primary: "#6b46c8",
            primaryHover: "#5a37b3",
            primaryText: "#6340bd",
            accent: "#007f73",
            success: "#17734f",
            warning: "#96600a",
            destructive: "#c22f2f",
            clients: ["#9a7de6", "#1f97b0", "#bd8210", "#d35a7c", "#38965a", "#4a7fd8", "#cc6a36", "#b05cc0", "#7b8f1c", "#a0714f", "#1f957d"]
        })
    readonly property var base: isLight ? light : dark

    readonly property color background: follows ? desktop.background : base.background
    readonly property color text: follows ? desktop.foreground : base.text
    readonly property color primary: follows ? desktop.accent : base.primary
    readonly property color card: follows ? mix(0.04) : base.card
    readonly property color raised: follows ? mix(0.08) : base.raised
    readonly property color secondary: follows ? mix(0.12) : base.secondary
    readonly property color hover: follows ? mix(0.18) : base.hover
    readonly property color border: follows ? mix(0.14) : base.border
    readonly property color strongBorder: follows ? mix(0.42) : base.strongBorder
    readonly property color soft: follows ? readable(0.8, 6) : base.soft
    readonly property color muted: follows ? readable(0.62, 4.6) : base.muted
    readonly property color primaryHover: follows ? Qt.tint(primary, fade(text, 0.15)) : base.primaryHover
    readonly property color primaryText: follows ? legible(primary) : base.primaryText
    readonly property color primaryInk: inkOn(primary)
    readonly property color accent: follows ? primaryText : base.accent
    readonly property color focus: follows ? primaryText : categories["Code"]
    readonly property color success: base.success
    readonly property color warning: base.warning
    readonly property color destructive: base.destructive
    /** The chosen part of a switch, on a control. */
    readonly property color chosen: isLight ? card : follows ? mix(0.26) : "#3a3a46"
    readonly property color scrim: isLight ? "#661c1b22" : "#99000000"

    readonly property int label: 11
    readonly property int small: 12
    readonly property int body: 13
    readonly property int heading: 15
    readonly property int title: 20
    readonly property int display: 34
    readonly property string family: "Inter Variable"
    readonly property string figureStarts: "0123456789<+−€$£¥₹"
    readonly property var figures: ({
            "tnum": 1
        })
    readonly property var words: ({})

    readonly property int gap: 14
    readonly property int pad: 16
    readonly property int margin: 20
    readonly property int radius: 8
    readonly property int controlRadius: 6
    readonly property int innerRadius: 4
    readonly property int dialogRadius: 12
    readonly property int controlHeight: 32
    readonly property int compactHeight: 28
    readonly property int rowHeight: 34
    readonly property int tallRowHeight: 46
    readonly property int narrowPage: 760
    readonly property int widePage: 1320

    /** 0 everywhere when the desktop asks for less motion. Qt knows this from 6.12 on. */
    readonly property bool isStill: Application.styleHints["accessibility"]?.motionPreference === 1
    readonly property int quick: isStill ? 0 : 90
    readonly property int calm: isStill ? 0 : 150
    readonly property int easing: Easing.OutCubic

    readonly property var categories: {
        const known = {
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
            "Meetings": "#a85fb8",
            "In Person Meetings": "#b4567a",
            "Customer Support": "#d9738f",
            "Admin": "#a3895d",
            "Finance": "#c2a14d",
            "Hiring": "#b88a6a",
            "Marketing": "#e0865a",
            "Gaming": "#b565d8",
            "Entertainment": "#c58af0",
            "Break": "#7f9172"
        }
        const found = {}
        for (const name of Object.keys(known))
            found[name] = onCard(known[name])
        return found
    }
    readonly property var clients: base.clients.map(color => onCard(color))

    function category(name) {
        return categories[name] ?? strongBorder
    }

    function luminance(value) {
        const color = Qt.color(value)
        const part = value => value <= 0.03928 ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4)
        return 0.2126 * part(color.r) + 0.7152 * part(color.g) + 0.0722 * part(color.b)
    }
    function contrast(a, b) {
        const [low, high] = [luminance(a), luminance(b)].sort((x, y) => x - y)
        return (high + 0.05) / (low + 0.05)
    }
    function inkOn(color) {
        return contrast(color, "#101014") > contrast(color, "#fafafa") ? "#101014" : "#fafafa"
    }
    function readable(share, wanted) {
        let at = share
        while (at < 1 && contrast(mix(at), raised) < wanted)
            at += 0.02
        return mix(Math.min(1, at))
    }
    /** A color that stands out from a card, as a bar or a dot. */
    function onCard(color) {
        const isDark = luminance(card) < 0.18
        let at = 1
        while (at < 3 && contrast(isDark ? Qt.lighter(color, at) : Qt.darker(color, at), card) < 2.9)
            at += 0.1
        return at === 1 ? color : isDark ? Qt.lighter(color, at) : Qt.darker(color, at)
    }
    function legible(color) {
        let at = 0
        while (at < 1 && contrast(Qt.tint(color, fade(text, at)), raised) < 4.5)
            at += 0.05
        return Qt.tint(color, fade(text, at))
    }
    function mix(share) {
        return Qt.rgba(background.r + (text.r - background.r) * share, background.g + (text.g - background.g) * share, background.b + (text.b - background.b) * share, 1)
    }
    function fade(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha)
    }
}
