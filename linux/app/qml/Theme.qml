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
            strongBorder: "#74747f",
            text: "#e6e6ea",
            soft: "#b4b4be",
            muted: "#92929e",
            primary: "#7b56d2",
            primaryText: "#ab8ff2",
            accent: "#00ccb8",
            success: "#2bab7c",
            warning: "#f59f0a",
            destructive: "#f47271",
            clients: ["#a28df5", "#83e1f3", "#eabc5b", "#e191a2", "#a3e7b7", "#95bafa", "#e79568", "#cb90d1", "#d0e483", "#e1b692", "#82d5c3"]
        })
    readonly property var light: ({
            background: "#f4f3f7",
            card: "#ffffff",
            raised: "#f3f2f7",
            secondary: "#eae8f0",
            hover: "#dedbe7",
            border: "#dfdde7",
            strongBorder: "#827f91",
            text: "#1c1b22",
            soft: "#454350",
            muted: "#605d6d",
            primary: "#6b46c8",
            primaryText: "#6340bd",
            accent: "#00736a",
            success: "#17734f",
            warning: "#8a5608",
            destructive: "#b32828",
            clients: ["#8c74ca", "#006883", "#b3771e", "#c40062", "#365d3e", "#245fcb", "#a75c28", "#a139a9", "#788b58", "#834004", "#107164"]
        })
    readonly property var base: isLight ? light : dark

    readonly property color background: follows ? desktop.background : base.background
    readonly property color text: follows ? desktop.foreground : base.text
    readonly property color primary: follows ? desktop.accent : base.primary
    /** A card is never darker than a light page. */
    readonly property color card: !follows ? base.card : isLight ? Qt.tint(background, fade(inks[1], 0.6)) : mix(0.04)
    readonly property color raised: follows ? mix(0.08) : base.raised
    readonly property color secondary: follows ? mix(0.12) : base.secondary
    readonly property color hover: follows ? mix(0.18) : base.hover
    readonly property color border: follows ? mix(0.14) : base.border
    /** Edges of controls, marks and unassigned time. */
    readonly property color strongBorder: follows ? readable(0.42, 3) : base.strongBorder
    readonly property color soft: follows ? readable(0.8, 6) : base.soft
    readonly property color muted: follows ? readable(0.62, 4.6) : base.muted
    readonly property color primaryInk: inkOn(primary)
    readonly property color primaryHover: Qt.tint(primary, fade(primaryInk === inks[0] ? inks[1] : inks[0], 0.12))
    readonly property color primaryPressed: Qt.tint(primary, fade(primaryInk === inks[0] ? inks[1] : inks[0], 0.24))
    readonly property color primaryText: follows ? adapted(primary, 4.5) : base.primaryText
    readonly property color accent: follows ? primaryText : base.accent
    readonly property color success: adapted(base.success, 4.5)
    readonly property color warning: adapted(base.warning, 4.5)
    readonly property color destructive: adapted(base.destructive, 4.5)
    /** A row that is selected with others, and the open page. */
    readonly property color marked: Qt.tint(card, fade(primary, isLight ? 0.14 : 0.2))
    /** The chosen part of a switch, on a control. */
    readonly property color chosen: isLight ? card : hover
    readonly property color scrim: isLight ? "#661c1b22" : "#99000000"
    readonly property color clear: "transparent"
    readonly property color paper: "#fafafa"
    readonly property color paperInk: "#101014"
    readonly property var surfaces: [card, secondary, marked]
    readonly property var inks: [Qt.color("#000000"), Qt.color("#ffffff")]

    readonly property int small: sized(11)
    readonly property int body: sized(13)
    readonly property int heading: sized(15)
    readonly property int title: sized(20)
    readonly property int display: sized(34)
    readonly property int regular: Font.Normal
    readonly property int strong: Font.DemiBold
    readonly property real lineHeight: 1.2
    readonly property string family: "Inter Variable"
    readonly property string figureStarts: "0123456789<+−€$£¥₹"
    readonly property var figures: ({
            "tnum": 1
        })
    readonly property var words: ({})

    readonly property int tight: 4
    readonly property int snug: 8
    readonly property int gap: 12
    readonly property int pad: 16
    readonly property int loose: 24
    readonly property int wide: 32

    /** The corners of the windows, never rounder than the design. */
    readonly property int corner: follows && Desktop.rounding >= 0 ? Desktop.rounding : 8
    readonly property int radius: Math.min(8, corner)
    readonly property int controlRadius: Math.min(6, corner)
    readonly property int innerRadius: Math.min(4, corner)

    readonly property int controlHeight: sized(32)
    readonly property int smallHeight: sized(26)
    readonly property int rowHeight: sized(34)
    readonly property int tallRowHeight: sized(46)
    readonly property int icon: sized(16)
    readonly property int smallIcon: sized(14)
    readonly property int largeIcon: sized(20)
    readonly property int dot: 8
    readonly property int bar: 6
    readonly property int line: 1
    readonly property int ring: 2
    /** A column of durations. */
    readonly property int figureWidth: sized(70)
    readonly property int narrowPage: 760
    readonly property int widePage: 1320
    /** The widest page. All pages start at its left edge. */
    readonly property int widestPage: 1720

    readonly property int hintDelay: 400
    readonly property int markHintDelay: 100
    /** 0 everywhere when the desktop asks for less motion. Qt knows this from 6.12 on. */
    readonly property bool isStill: Application.styleHints["accessibility"]?.motionPreference === 1
    readonly property int motion: isStill ? 0 : 150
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
            found[name] = adapted(known[name], 3)
        return found
    }
    readonly property var clients: base.clients.map(color => adapted(color, 3))

    function pageMargin(width) {
        return width < 560 ? pad : loose
    }
    function pageLeft(width) {
        return Math.round((width - Math.min(width - 2 * pageMargin(width), widestPage)) / 2)
    }

    /** Grows with the text size of the desktop. */
    function sized(pixels) {
        return Math.round(pixels * Desktop.textSize / 12)
    }

    /** Emptied when a color of the theme changes. */
    readonly property var dims: [raised, text] && ({})
    /** Steps back behind a chosen block and can still be seen. */
    function dimmed(color) {
        const key = String(color)
        if (!dims[key]) {
            let at = 0.5
            while (at < 1 && contrast(Qt.tint(raised, fade(Qt.color(key), at)), raised) < 3)
                at += 0.05
            dims[key] = Qt.tint(raised, fade(Qt.color(key), Math.min(1, at)))
        }
        return dims[key]
    }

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
        return contrast(color, inks[0]) > contrast(color, inks[1]) ? inks[0] : inks[1]
    }
    function stands(color, wanted) {
        return surfaces.every(surface => contrast(color, surface) >= wanted)
    }
    function readable(share, wanted) {
        let at = share
        while (at < 1 && !stands(mix(at), wanted))
            at += 0.02
        return mix(Math.min(1, at))
    }
    /** The same color, moved toward the text until it stands out from each surface. */
    function adapted(color, wanted) {
        let at = 0
        while (at < 1 && !stands(Qt.tint(color, fade(text, at)), wanted))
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
