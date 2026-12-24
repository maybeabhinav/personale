pragma Singleton
import QtQuick

QtObject {
    function target(item) {
        return {
            kind: item.domain ? "website" : "app",
            name: item.domain || item.bundleId || item.app
        }
    }

    /** A control that has changed at once goes back with "refused". */
    function assignCategories(assignments, message, previous, refused) {
        Api.send("PUT", "/api/categories/assignments", assignments, ok => {
            if (ok)
                Session.toast(message, done => Api.send("PUT", "/api/categories/assignments", previous, done))
            else
                refused?.()
        })
    }

    function assignCategory(item, category, refused) {
        if (category === item.category)
            return
        assignCategories([Object.assign({
                category: category
            }, target(item))], "All time in " + Session.appName(item) + " is now " + category, [Object.assign({
                category: item.category || "Other"
            }, target(item))], refused)
    }

    function setFocus(category, focus, refused) {
        const path = "/api/categories/" + encodeURIComponent(category)
        Api.send("PUT", path, {
            focus: focus
        }, ok => {
            if (ok)
                Session.toast(category + (focus ? " is a focus category" : " is no longer a focus category"), done => Api.send("PUT", path, {
                        focus: !focus
                    }, done))
            else
                refused?.()
        })
    }

    function recordTitles(item, enabled) {
        const rule = Object.assign({
            enabled: !enabled
        }, target(item))
        const what = item.domain ? "Titles of " + item.domain + " and of browser windows" : "Titles of " + Session.appName(item)
        Api.send("PUT", "/api/tracking-rules/titles", Object.assign({
            enabled: enabled
        }, target(item)), ok => {
            if (ok)
                Session.toast(what + (enabled ? " are recorded again" : " are no longer recorded"), done => Api.send("PUT", "/api/tracking-rules/titles", rule, done))
        })
    }

    function isUntitled(item) {
        const name = (target(item).name ?? "").toLowerCase()
        return Session.untitled.some(rule => rule.appName.toLowerCase() === name && (rule.source === "browser") === !!item.domain)
    }

    /** The one step that connects the browser, with the text that a button copies. */
    function extensionStep() {
        const {
            folder,
            isBuilt
        } = Desktop.extension()
        if (!folder)
            return {
                help: "It is in the folder “extension” of the source of Personale.",
                action: "How to",
                run: () => Desktop.openUrl("https://github.com/maybeabhinav/personale#browser-extension")
            }
        const command = "cd '" + folder + "' && npm install && npx tsc"
        const copy = (text, message) => {
            Desktop.copy(text)
            Session.toast(message, undefined)
        }
        return isBuilt ? {
            help: "Open brave://extensions or chrome://extensions, turn on Developer mode, press “Load unpacked” and choose " + folder,
            action: "Copy path",
            run: () => copy(folder, "Path copied")
        } : {
            help: "It must be built once before the browser can load it. Run in a terminal: " + command,
            action: "Copy command",
            run: () => copy(command, "Command copied")
        }
    }

    function canExclude(item) {
        return !!item.bundleId && !item.domain && !item.breakId && item.bundleId !== "offline"
    }

    function extensionBrowser(id) {
        const name = id.toLowerCase()
        return name.includes("brave") ? "brave" : name.includes("edge") ? "edge" : name.includes("chrom") ? "chrome" : ""
    }

    function isIgnored(item) {
        return Settings.ignoredApps.includes(item.bundleId || item.app)
    }

    function setIgnored(apps, browser, recorded, done) {
        const save = () => {
            Settings.ignoredApps = apps
            done(Settings.ignoredApps.join() === apps.join())
        }
        if (!browser)
            save()
        else
            Api.send("PUT", "/api/tracking-rules/browsers", {
                browser: browser,
                enabled: recorded
            }, (ok, answer) => ok ? save() : done(false, answer))
    }

    function ignoreApp(item, ignored) {
        const id = item.bundleId || item.app
        if (isIgnored(item) === ignored)
            return
        const before = [...Settings.ignoredApps]
        const after = ignored ? [...before, id] : before.filter(other => other !== id)
        const browser = /^(brave|chrome|chromium|msedge)-.+__/.test(id) ? "" : extensionBrowser(id)
        setIgnored(after, browser, !ignored, ok => {
            if (ok)
                Session.toast(ignored ? Session.appName(item) + " is no longer recorded" : Session.appName(item) + " is recorded again", done => setIgnored(before, browser, ignored, done))
        })
    }
}
