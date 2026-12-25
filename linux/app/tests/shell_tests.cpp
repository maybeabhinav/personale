#include "app_test.h"

#include <QLocalServer>
#include <QLocalSocket>

#include "desktop.h"

class ShellTests : public AppTest {
    Q_OBJECT

private slots:
    void enterPressesTheFocusedControl() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        settle();
        for (int i = 0; i < 60 && evaluate("focused?.label").toString() != "Clients"; ++i)
            press(Qt::Key_Tab, Qt::ShiftModifier);
        QCOMPARE(evaluate("focused?.label").toString(), "Clients");
        press(Qt::Key_Return);
        QTRY_COMPARE(m_window->property("page").toString(), "clients");
    }

    void anUnknownAppGetsAReadableName() {
        QCOMPARE(evaluate("Session.appName({ app: 'app.slack.example.com' })").toString(), "app.slack.example.com");
        QCOMPARE(evaluate("Session.appName({ app: 'org.example.Notes' })").toString(), "Notes");
        QCOMPARE(evaluate("Session.appName({ app: 'unknown-editor' })").toString(), "Unknown-editor");
    }

    void tabScrollsToTheFocusedControl() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "insights"));
        QTRY_COMPARE(m_window->property("page").toString(), "insights");
        m_window->resize(900, 500);
        QTRY_VERIFY(evaluate("view.contentHeight > view.height").toBool());
        for (int i = 0; i < 40 && evaluate("view.contentY").toReal() == 0; ++i)
            press(Qt::Key_Tab);
        QVERIFY(evaluate("view.contentY > 0").toBool());
    }

    void aFailedUndoCanBeTriedAgain() {
        evaluate("toast.show('x', done => done(false))");
        const int before = evaluate("toast.history.length").toInt();
        press(Qt::Key_Z, Qt::ControlModifier);
        QCOMPARE(evaluate("toast.history.length").toInt(), before);
    }

    void searchFindsClientsAndDates() {
        QCOMPARE(evaluate("Format.readDate('2026-02-03')").toString(), "2026-02-03");
        QCOMPARE(evaluate("Format.readDate('3 oct 2025')").toString(), "2025-10-03");
        QCOMPARE(evaluate("Format.readDate('globex')").toString(), "");
        QCOMPARE(evaluate("Format.readDate('2026-02-31')").toString(), "");
        QCOMPARE(evaluate("Format.readDate('15.11.2025')").toString(), "2025-11-15");
        evaluate("openClient('Globex')");
        QTRY_COMPARE(evaluate("list.rows[0]?.keyword").toString(), "globex");
    }

    void theFirstTabGoesToThePageNotTheSidebar() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "focus"));
        QTRY_COMPARE(m_window->property("page").toString(), "focus");
        settle();
        press(Qt::Key_Tab);
        QCOMPARE(evaluate("focused?.glyph").toString(), "minus");
    }

    void enterOpensAPickerAndKeepsItOpen() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "settings"));
        QTRY_COMPARE(m_window->property("page").toString(), "settings");
        settle();
        for (int i = 0; i < 12 && !evaluate("!!focused?.popup").toBool(); ++i)
            press(Qt::Key_Tab);
        press(Qt::Key_Return);
        settle();
        QVERIFY(evaluate("focused.popup.visible").toBool());
        press(Qt::Key_Escape);
        QTRY_VERIFY(!evaluate("!!focused?.popup?.visible").toBool());
    }

    void enterPressesAButtonInsideADialog() {
        evaluate("assignDialog.get().show({ app: 'foot', detail: 'notes' })");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        for (int i = 0; i < 12 && evaluate("activeFocusItem?.text").toString() != "Cancel"; ++i)
            press(Qt::Key_Tab);
        QCOMPARE(evaluate("activeFocusItem?.text").toString(), "Cancel");
        press(Qt::Key_Return);
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
        QVERIFY(m_server.writes.isEmpty());
    }

    void theRowMenuWorksWithArrowsAndEnter() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("list?.count > 1").toBool());
        press(Qt::Key_J);
        press(Qt::Key_J);
        press(Qt::Key_M);
        QTRY_VERIFY(evaluate("menu.get().opened").toBool());
        QVERIFY(evaluate("menu.get().item.client !== activeFocusItem.text").toBool());
        for (int i = 0; i < 12 && evaluate("activeFocusItem.text").toString() != QString::fromUtf8("Assign to client…"); ++i)
            press(Qt::Key_Down);
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("assignDialog.get().opened && assignDialog.get().once").toBool());
    }

    void enterInTheFilterGoesToTheFirstResult() {
        openLog();
        press(Qt::Key_Slash);
        QTRY_VERIFY(m_window->property("typing").toBool());
        for (const char letter : QByteArray("notes"))
            QTest::keyClick(m_window, letter);
        press(Qt::Key_Return);
        QTRY_COMPARE(evaluate("item?.detail").toString(), "notes");
        QVERIFY(!m_window->property("typing").toBool());
        press(Qt::Key_Escape);
        QTRY_VERIFY(evaluate("list.count > 1").toBool());
    }

    void aDateInAnotherYearShowsItsYear() {
        QVERIFY(evaluate("Format.longDate('2020-01-01')").toString().endsWith("2020"));
        QVERIFY(!evaluate("Format.shortDate(Session.today)").toString().contains("20" + QString::number(QDate::currentDate().year() % 100)));
    }

    void theAiButtonsSendTheirRequests() {
        evaluate("Session.summarize('2026-01-01', '2026-01-07')");
        QTRY_COMPARE(m_server.writes.size(), 1);
        QVERIFY(m_server.writes[0].path.startsWith("/api/insights/narrative?from=2026-01-01"));
        evaluate("Session.writeSession('k', '/api/reviews/k/generate')");
        QTRY_COMPARE(m_server.writes.size(), 2);
        QTRY_VERIFY(evaluate("Session.summarizing === '' && Session.writingSession === ''").toBool());
    }

    void tabLeavesTheNotesForTheNextControl() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("view.sessions?.length > 0").toBool());
        evaluate("view.selected = '09:00'");
        QTRY_VERIFY(evaluate("view.review !== undefined").toBool());
        settle();
        evaluate("view.editTitle()");
        press(Qt::Key_Tab);
        press(Qt::Key_Tab);
        QCOMPARE(evaluate("focused?.text").toString(), "Write with AI");
    }

    void keysDoNothingWhileTheListIsHidden() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("list?.count > 1").toBool());
        press(Qt::Key_J);
        press(Qt::Key_J);
        QTRY_VERIFY(evaluate("!!item").toBool());
        m_window->resize(700, 700);
        evaluate("view.pane = 'sessions'");
        settle();
        QVERIFY(evaluate("item === null").toBool());
        press(Qt::Key_1);
        settle();
        QVERIFY(m_server.writes.isEmpty());
        evaluate("view.pane = 'log'");
    }

    void aWordFindsASettingInEachSection() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "settings"));
        QTRY_COMPARE(m_window->property("page").toString(), "settings");
        const auto found = [this] {
            return evaluate("(() => { const found = []; const walk = item => { if (!item.visible) return; if (item.also !== undefined) found.push(item.label); for (const child of item.children) walk(child) }; walk(view); return found.join('|') })()").toString();
        };
        const auto search = [&](const char *words) {
            evaluate("view.focusFilter()");
            type(words);
            const QString rows = found();
            press(Qt::Key_Escape);
            return rows;
        };
        evaluate("view.section = 'Day'");
        QCOMPARE(found(), "Day starts at|Daily target");
        QCOMPARE(search("THEME"), "Colors");
        QCOMPARE(search("break notification"), "Ask about breaks");
        QCOMPARE(search("privacy"), "Do not record|Hide titles|Private windows");
        QCOMPARE(search("currency"), "");
        evaluate("Settings.billing = true");
        settle();
        QCOMPARE(search("currency"), "Currency");
        evaluate("Settings.billing = false");
        QCOMPARE(found(), "Day starts at|Daily target");
        QVERIFY(!m_window->property("typing").toBool());
    }

    void theGapOfT3CodeShowsOnlyWhileItCounts() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "settings"));
        QTRY_COMPARE(m_window->property("page").toString(), "settings");
        evaluate("view.section = 'Tracking'");
        const auto isShown = [this] { return shownTexts().contains("Join T3 Code activity within"); };
        QVERIFY(isShown());
        evaluate("Settings.remoteWork = false");
        QTRY_VERIFY(!isShown());
        evaluate("Settings.remoteWork = true");
        QTRY_VERIFY(isShown());
    }

    void aRefusedCategoryGoesBackToTheSavedOne() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "categories"));
        const auto shown = [this](const char *change) {
            return evaluate(QString("(() => { const find = item => { if (item.known !== undefined) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; const picker = find(view); %1; return picker?.currentIndex === picker?.known })()").arg(change));
        };
        QTRY_VERIFY(shown("if (!picker) return false").toBool());
        m_server.refusedPath = "/api/categories/assignments";
        QVERIFY(!shown("picker.currentIndex = 1 - picker.known; picker.activated(picker.currentIndex)").toBool());
        QTRY_VERIFY(shown("").toBool());
        QCOMPARE(m_server.writes.size(), 1);
    }

    void aWrongServerAddressIsNotSaved() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "settings"));
        QTRY_COMPARE(m_window->property("page").toString(), "settings");
        evaluate("view.section = 'System'");
        const QString before = evaluate("Settings.serverUrl").toString();
        for (const char *wrong : {"my server", "http://", "localhost:port"}) {
            if (!m_window->property("typing").toBool())
                click("Change", "view");
            press(Qt::Key_A, Qt::ControlModifier);
            type(wrong);
            press(Qt::Key_Return);
            QCOMPARE(evaluate("Settings.serverUrl").toString(), before);
            QTRY_VERIFY(!shownTexts().filter("This is not an address").isEmpty());
        }
        press(Qt::Key_Escape);
        QTRY_VERIFY(shownTexts().filter("This is not an address").isEmpty());
    }

    void tabAfterEscapeStaysOnThePage() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        settle();
        press(Qt::Key_Slash);
        QCOMPARE(m_window->property("page").toString(), "rules");
        QTRY_VERIFY(m_window->property("typing").toBool());
        press(Qt::Key_Escape);
        settle();
        press(Qt::Key_Tab);
        QCOMPARE(evaluate("focused?.hint").toString(), "Back to Clients");
    }

    void buttonsShowTheirWholeText() {
        for (const char *page : {"today", "clients", "focus", "settings"}) {
            QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page));
            QTRY_COMPARE(m_window->property("page").toString(), page);
            settle();
            const QString cut = evaluate(R"((() => {
                const cut = []
                const walk = item => {
                    if (!item.visible) return
                    if (item.iconSpace !== undefined && item.width + 1 < item.implicitWidth) cut.push(item.text)
                    if (item.truncated && item.parent?.parent?.parent?.iconSpace !== undefined) cut.push(item.text)
                    for (const child of item.children) walk(child)
                }
                walk(contentItem)
                return cut.join('|')
            })())").toString();
            QCOMPARE(cut, "");
        }
    }

    void aHeatmapCellOpensItsHour() {
        evaluate("Session.momentRequested('2026-01-05', '2026-01-05T09:05:00Z')");
        QTRY_COMPARE(evaluate("item?.detail").toString(), "notes");
    }

    void aWrongDateIsNotOffered() {
        QCOMPARE(evaluate("Format.readDate('2026-13-05') + Format.readDate('2026-00-15') + Format.readDate('31.02')").toString(), "");
        QCOMPARE(evaluate("Format.readDate('Dec 15 2025')").toString(), "2025-12-15");
        QCOMPARE(evaluate("Format.readDate('15 december 2025')").toString(), "2025-12-15");
    }

    void arrowsMoveBetweenTheSectionsOfTheSettings() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "settings"));
        settle();
        press(Qt::Key_Tab);
        press(Qt::Key_Tab);
        press(Qt::Key_Down);
        press(Qt::Key_Down);
        QCOMPARE(evaluate("view.section + ' ' + focused?.text").toString(), "Rules Rules");
        press(Qt::Key_Up);
        QCOMPARE(evaluate("view.section").toString(), "Privacy");
    }

    void aCutLineNeverEndsInASeparator() {
        const QStringList cut = evaluate("(() => { const parts = Qt.createQmlObject('import Personale; Parts {}', contentItem); parts.line = 'Zed  ·  globex-api, next to Acme  ·  rule'; const found = []; for (let width = 20; width < 320; ++width) { parts.width = width; found.push((parts.children[1].item ?? parts.children[0]).text) } parts.destroy(); return found })()").toStringList();
        QVERIFY(QSet<QString>(cut.cbegin(), cut.cend()).size() > 20);
        QCOMPARE(cut.filter(QRegularExpression(QString::fromUtf8("[\\s·,]…$"))), QStringList());
        QCOMPARE(cut.last(), QString::fromUtf8("Zed  ·  globex-api, next to Acme  ·  rule"));
    }

    void arrowsMoveInsideAChoice() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "insights"));
        QTRY_VERIFY(evaluate("view?.days === 30").toBool());
        settle();
        press(Qt::Key_Tab);
        press(Qt::Key_Right);
        QCOMPARE(evaluate("view.days").toInt(), 90);
        press(Qt::Key_Left);
        QCOMPARE(evaluate("view.days").toInt(), 30);
        QVERIFY(evaluate("view.isNow").toBool());
    }

    void undoReachesBackPastTheLastMessage() {
        evaluate("Apps.ignoreApp({ app: 'a', bundleId: 'a' }, true)");
        evaluate("Apps.ignoreApp({ app: 'b', bundleId: 'b' }, true)");
        evaluate("Session.toast('Copied', undefined)");
        QCOMPARE(evaluate("Settings.ignoredApps.length").toInt(), 2);
        press(Qt::Key_Z, Qt::ControlModifier);
        QCOMPARE(evaluate("Settings.ignoredApps.length").toInt(), 1);
        press(Qt::Key_Z, Qt::ControlModifier);
        QCOMPARE(evaluate("Settings.ignoredApps.length").toInt(), 0);
    }

    void eachDialogHasACloseButton() {
        for (const char *show : {"profile.get().show('Globex')", "shortcuts.get().open()", "assignDialog.get().show({ app: 'foot', detail: 'notes' })", "breakDialog.get().add()",
                 "excludeDialog.get().show({ from: '2026-01-05T09:00:00Z', to: '2026-01-05T09:10:00Z' })", "timesheet.get().show('Globex', undefined, '2026-01-01', '2026-01-31', 'January 2026', false)"}) {
            evaluate(show);
            const QString dialog = QString(show).section('.', 0, 0) + ".get()";
            QTRY_VERIFY2(evaluate(dialog + ".opened").toBool(), show);
            settle();
            const QPointF at = evaluate("(() => { const find = item => { if (!item.visible) return null; if (item.glyph === 'x' && item.hint === 'Close') return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; const button = find(" + dialog + ".contentItem); return button ? button.mapToItem(null, button.width / 2, button.height / 2) : Qt.point(-1, -1) })()").toPointF();
            QVERIFY2(at.x() > 0, show);
            QTest::mouseClick(m_window, Qt::LeftButton, {}, at.toPoint());
            QTRY_VERIFY2(!evaluate("hasPopup").toBool(), show);
        }
    }

    void theSearchRanksNamesBeforeOtherWords() {
        evaluate("chooser.get().choose({ placeholder: '', options: [['Undo', 'about hours'], ['Rush hours'], ['After-hours work'], ['Hours of a client'], ['Hours'], ['Add time', '', 'log hours']].map(([label, detail, also]) => ({ label, detail, also, value: '' })), handler: () => {} })");
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
        type("hours");
        QCOMPARE(evaluate("chooser.get().matches.map(option => option.label).join()").toString(), "Hours,Hours of a client,Rush hours,After-hours work,Undo,Add time");
        closeMenu();
        press(Qt::Key_K, Qt::ControlModifier);
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
        for (const auto &[typed, found] : {std::pair{"export hours", "Export hours"}, {"today", "Today"}, {"theme", "Settings: System"}, {"pomodoro", "Focus"}, {"csv", "Export hours"}}) {
            evaluate("chooser.get().contentItem.children[1].text = ''");
            type(typed);
            QCOMPARE(evaluate("chooser.get().matches[0].label").toString(), found);
        }
    }

    void aMenuHasAHeadingAndTakesTheArrows() {
        evaluate("Session.choiceRequested('Acme, November 2026', [{ label: 'One', value: () => toast.show('one') }, { label: 'Two', value: () => toast.show('two') }])");
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
        QVERIFY(!evaluate("activeFocusItem instanceof TextInput").toBool());
        press(Qt::Key_Down);
        press(Qt::Key_Return);
        QTRY_COMPARE(evaluate("toast.message").toString(), "two");
        QTRY_VERIFY(!evaluate("chooser.visible").toBool());
    }

    void aClientCanBeAddedFromThePalette() {
        press(Qt::Key_K, Qt::ControlModifier);
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
        type("add client");
        QCOMPARE(evaluate("chooser.get().matches[0].label").toString(), "Add client");
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("profile.get().opened && profile.get().client === ''").toBool());
    }

    void theChartOfInsightsAsksOnlyForWhatItShows() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "insights"));
        QTRY_COMPARE(shownTexts().count("Today"), 1);
        settle();
        m_server.reads.clear();
        evaluate("Api.refresh()");
        settle();
        QCOMPARE(m_server.reads.filter(QRegularExpression("/api/(clients/days|stats/range)")), QStringList());
        evaluate("view.by = 'categories'");
        QTRY_COMPARE(m_server.reads.filter("/api/stats/range").size(), 1);
    }

    void aDayWithAlmostNoTimeHasNoBar() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "insights"));
        evaluate("view.anchor = '2026-01-06'");
        QTRY_VERIFY(!evaluate("view.isBlank").toBool());
        settle();
        const QStringList bars = evaluate("(() => { const found = []; const walk = item => { if (item.barWidth !== undefined) found.push([...item.children].some(child => child.width === item.barWidth && child.height >= 1)); for (const child of item.children) walk(child) }; walk(view); return found.map(String) })()").toStringList();
        QCOMPARE(bars.size(), 30);
        QCOMPARE(bars.mid(28), (QStringList{"true", "false"}));
    }

    void eachThemeIsReadable() {
        QStringList looks{"dark", "light"};
        const QDir themes("/usr/share/omarchy/themes");
        for (const QString &name : themes.entryList(QDir::Dirs | QDir::NoDotAndDotDot))
            looks << themes.filePath(name);
        const QTemporaryDir made;
        for (const auto &[name, colors] : {std::pair{"latte", "background = \"#eff1f5\"\nforeground = \"#4c4f69\"\naccent = \"#1e66f5\"\n"}, std::pair{"flexoki-light", "background = \"#fffcf0\"\nforeground = \"#100f0f\"\naccent = \"#205ea6\"\n"}}) {
            QDir(made.path()).mkpath(name);
            QFile file(made.filePath(QString(name) + "/colors.toml"));
            QVERIFY(file.open(QIODevice::WriteOnly) && file.write(colors) > 0);
            looks << made.filePath(name);
        }
        const QByteArray state = qgetenv("XDG_STATE_HOME");
        for (const QString &look : looks) {
            const QTemporaryDir folder;
            const bool isDesktop = look.startsWith('/');
            if (isDesktop) {
                QDir(folder.path()).mkpath("omarchy/current");
                QVERIFY(QFile::link(look, folder.filePath("omarchy/current/theme")));
                qputenv("XDG_STATE_HOME", folder.path().toUtf8());
                evaluate("Desktop.refresh()");
            }
            evaluate(QString("Settings.appearance = '%1'").arg(isDesktop ? "desktop" : look));
            QCOMPARE(evaluate("Theme.follows").toBool(), isDesktop);
            QCOMPARE(evaluate("Theme.isLight").toBool(), look == "light" || look.startsWith(made.path()));
            QVERIFY(!evaluate("Theme.isLight").toBool() || evaluate("Theme.luminance(Theme.card) >= Theme.luminance(Theme.background)").toBool());
            const QString weak = evaluate(R"((() => {
                const weak = []
                const check = (inks, places, wanted) => {
                    for (const [ink, color] of Object.entries(inks))
                        for (const [place, surface] of Object.entries(places))
                            if (Theme.contrast(color, surface) < wanted)
                                weak.push(ink + " on " + place + " " + Theme.contrast(color, surface).toFixed(2))
                }
                const named = names => Object.fromEntries(names.map(name => [name, Theme[name]]))
                const blocks = Object.assign({}, Theme.clients, Theme.categories, named(["strongBorder", "muted"]))
                const surfaces = named(["background", "card", "raised", "secondary", "marked"])
                check(named(["text", "soft", "muted", "primaryText"]), surfaces, 4.5)
                check(named(["success", "warning", "destructive"]), named(["card", "raised", "secondary"]), 4.5)
                check(named(["text", "soft", "primaryText"]), named(["hover", "chosen"]), 4.5)
                check(named(["primaryInk"]), named(["primary", "primaryHover", "primaryPressed"]), 4.5)
                check(named(["strongBorder", "accent"]), named(["background", "card", "raised", "secondary"]), 3)
                check(blocks, named(["card", "raised", "secondary"]), 3)
                check(Object.fromEntries(Object.entries(blocks).map(([name, color]) => ["stepped back " + name, Theme.dimmed(color)])), named(["raised"]), 3)
                for (const [name, color] of Object.entries(blocks))
                    check({ ["ink of " + name]: Theme.inkOn(color) }, { [name]: color }, 4.5)
                return weak.join("\n")
            })())").toString();
            QVERIFY2(weak.isEmpty(), qPrintable(look + "\n" + weak));
        }
        state.isEmpty() ? qunsetenv("XDG_STATE_HOME") : qputenv("XDG_STATE_HOME", state);
        evaluate("Desktop.refresh()");
    }

    void theTextFollowsTheSizeOfTheDesktop() {
        QCOMPARE(evaluate("[Theme.body, Theme.controlHeight].join()").toString(), "13,32");
        QDir(m_config.path()).mkpath("omarchy");
        QFile file(m_config.filePath("omarchy/shell.toml"));
        QVERIFY(file.open(QIODevice::WriteOnly) && file.write("[bar]\nbase-size = 9\n[font]\nfamily = \"x\"\nbase-size = 18 # large\n") > 0);
        file.close();
        evaluate("Desktop.refresh()");
        QTRY_COMPARE(evaluate("[Theme.body, Theme.controlHeight].join()").toString(), "20,48");
        QVERIFY(file.remove());
        evaluate("Desktop.refresh()");
        QTRY_COMPARE(evaluate("[Theme.body, Theme.controlHeight].join()").toString(), "13,32");
    }

    void aClientWithoutAColorOfItsOwnHasALine() {
        const QString order = evaluate("JSON.stringify(Settings.clientOrder)").toString();
        evaluate("Settings.clientOrder = Array.from({ length: 12 }, (_, at) => 'C' + at)");
        QCOMPARE(evaluate("Session.clientColor('C11')").toString(), evaluate("Session.clientColor('C0')").toString());
        QVERIFY(evaluate("Session.sharesColor('C11') && !Session.sharesColor('C10') && !Session.sharesColor('Internal') && !Session.sharesColor('')").toBool());
        evaluate("Settings.clientOrder = " + order);
    }

    void eachKeyOfTheListActs_data() {
        QTest::addColumn<QString>("page");
        QTest::addColumn<QString>("keys");
        QTest::addColumn<QString>("effect");
        const auto row = [](const char *page, const char *keys, const char *effect) { QTest::newRow(qPrintable(QString("%1 %2").arg(page, keys))) << page << keys << effect; };
        for (const char *key : {"?", "F1", "Ctrl+?"})
            row("today", key, "shortcuts.visible");
        row("today", "Ctrl+K", "chooser.visible");
        row("today", "Ctrl+2", "page === 'activity'");
        row("today", "Ctrl+3", "page === 'clients'");
        row("today", "Ctrl+4", "page === 'focus'");
        row("today", "Ctrl+5", "page === 'insights'");
        row("focus", "Ctrl+1", "page === 'today'");
        row("today", "Ctrl+,", "page === 'settings'");
        for (const char *page : {"today", "activity", "review"}) {
            for (const char *key : {"Left", "["})
                row(page, key, "Session.date < Session.today");
            for (const char *keys : {"Left Right", "Left ]", "Left T"})
                row(page, keys, "Session.date === Session.today");
        }
        row("insights", "Left", "!view.isNow");
        row("clients", "Left T", "view.isNow");
        for (const char *key : {"/", "Ctrl+F"}) {
            row("activity", key, "typing");
            row("clients", key, "page === 'rules' && typing");
            row("settings", key, "typing");
            row("categories", key, "typing");
        }
        for (const char *key : {"J", "Down"}) {
            row("today", key, "list.index === 0");
            row("activity", key, "list.currentIndex === 0");
        }
        for (const char *keys : {"J J K", "J J Up"})
            row("today", keys, "list.index === 0");
        for (const char *page : {"today", "activity"}) {
            for (const char *keys : {"J M", "J Menu", "J Shift+F10"})
                row(page, keys, "menu.visible");
            row(page, "J X", "list.marks.items.length > 0");
            row(page, "J X Esc", "list.marks.items.length === 0 && !!list.currentRow");
            row(page, "J Esc", "!list.currentRow");
            row(page, "J C", "chooser.visible");
            row(page, "J G", "chooser.visible");
            row(page, "J A", "view.bar.always");
            row(page, "W", "view.toggleWhole !== undefined && Session.page === page");
            row(page, "R", "page === 'review'");
            row(page, "N", "breakDialog.visible");
        }
        row("today", "J Shift+J", "list.marks.items.length === 2");
        row("today", "J J Shift+K", "list.marks.items.length === 2");
        row("review", "S", "view.passed.length === 1");
        row("review", "J K", "view.passed.length === 0");
        row("review", "P", "view.parts.length > 1");
        row("review", "P P", "view.opened === null && view.hasStarted");
        row("review", "P Esc", "page === 'review' && view.opened === null");
        row("review", "Esc", "page === 'today'");
        row("clients", "1", "list.client === Session.quickClients[0]");
        row("rules", "Esc", "page === 'clients'");
        row("categories", "Esc", "page === 'settings'");
        row("insights", "PgDown", "view.contentY > 0");
        row("insights", "PgDown PgUp", "view.contentY === 0");
        row("today", "Tab", "!!focused");
    }

    /** The keys that the list of shortcuts and the README name. The other tests press the keys that write. */
    void eachKeyOfTheListActs() {
        QFETCH(QString, page);
        QFETCH(QString, keys);
        QFETCH(QString, effect);
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page));
        QTRY_VERIFY(evaluate("!view.isBlank").toBool());
        settle();
        if (page == "activity" && keys.startsWith("J ")) {
            keys.remove(0, 2);
            evaluate("list.select(view.log.findIndex(row => row.app && !row.away && !row.excluded && !row.point && !row.group && !row.entryId))");
            settle();
        }
        for (const QString &step : keys.split(' ')) {
            const QKeyCombination key = QKeySequence(step)[0];
            press(key.key(), key.keyboardModifiers());
            settle();
        }
        const bool acts = QTest::qWaitFor([&] { return evaluate(effect).toBool(); }, 2000);
        evaluate("for (const popup of [chooser, assignDialog, breakDialog, shortcuts, menu]) if (popup.visible) popup.made.close()");
        evaluate("sidebar.forceActiveFocus(); Session.date = Session.today");
        evaluate("list?.marks?.clear(); list?.leave?.(); if (page === 'insights' || page === 'clients') view.anchor = ''; if (page === 'clients') list.client = ''; if (view.passed) { view.opened = null; view.passed = []; view.shown = '' }");
        settle();
        QVERIFY2(acts, qPrintable(effect));
    }

    void anEmptyClientFieldIsRefusedWithAReason() {
        evaluate("assignDialog.get().show({ app: '', detail: '' })");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        click("Add rule", "assignDialog.get().contentItem");
        QTRY_COMPARE(evaluate("assignDialog.get().problem").toString(), "Enter a client");
        QVERIFY(m_server.writes.isEmpty());
    }

    void theCornersFollowHyprland() {
        const QTemporaryDir folder;
        const QByteArray runtime = qgetenv("XDG_RUNTIME_DIR");
        QVERIFY(QDir(folder.path()).mkpath("hypr/test"));
        QLocalServer answers, events;
        QVERIFY(answers.listen(folder.filePath("hypr/test/.socket.sock")) && events.listen(folder.filePath("hypr/test/.socket2.sock")));
        int rounding = 3;
        connect(&answers, &QLocalServer::newConnection, this, [&] {
            QLocalSocket *socket = answers.nextPendingConnection();
            connect(socket, &QLocalSocket::readyRead, socket, [&rounding, socket] {
                QCOMPARE(socket->readAll(), "j/getoption decoration:rounding");
                socket->write(QString("{\"option\": \"decoration:rounding\", \"int\": %1}").arg(rounding).toUtf8());
                socket->disconnectFromServer();
            });
        });
        qputenv("XDG_RUNTIME_DIR", folder.path().toUtf8());
        qputenv("HYPRLAND_INSTANCE_SIGNATURE", "test");
        Desktop desktop;
        qunsetenv("HYPRLAND_INSTANCE_SIGNATURE");
        runtime.isEmpty() ? qunsetenv("XDG_RUNTIME_DIR") : qputenv("XDG_RUNTIME_DIR", runtime);
        QTRY_COMPARE(desktop.rounding(), 3);
        rounding = 0;
        QVERIFY(events.waitForNewConnection(1000));
        QLocalSocket *event = events.nextPendingConnection();
        event->write("workspace>>2\nconfigreloaded>>\n");
        QTRY_COMPARE(desktop.rounding(), 0);
    }

    void allControlsShareOneTooltip() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "insights"));
        QTRY_VERIFY(evaluate("!view.isBlank").toBool());
        for (int i = 0; i < 12 && !evaluate("!!Session.hint").toBool(); ++i)
            press(Qt::Key_Tab);
        QTRY_VERIFY(evaluate("tip.opened && tip.text !== '' && tip.text === Session.hint.text").toBool());
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("!tip.visible && !Session.hint").toBool());
    }

    void typingInTheFilterDoesNotTriggerShortcuts() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("!!view?.focusFilter").toBool());
        press(Qt::Key_Slash);
        QTRY_VERIFY(m_window->property("typing").toBool());
        press(Qt::Key_1);
        press(Qt::Key_C);
        settle();
        QVERIFY(m_server.writes.isEmpty());
        press(Qt::Key_Escape);
        QTRY_VERIFY(!m_window->property("typing").toBool());
        QVERIFY(evaluate("list.count").toInt() == 0);
        press(Qt::Key_Escape);
        QTRY_VERIFY(evaluate("list.count").toInt() > 0);
    }

    void aPauseReplacesTheTimerOfTheLastPause() {
        const QString stop = "systemctl --user stop personale-resume*.timer personale-tracker.service";
        const QString resume = "systemd-run --user --collect --unit=personale-resume --on-calendar=(end) UTC --timer-property=AccuracySec=1s systemctl --user start personale-tracker.service";
        const auto commands = [this] { return takeCommands().replaceInStrings(QRegularExpression("\\d{4}-\\d\\d-\\d\\d \\d\\d:\\d\\d:\\d\\d"), "(end)"); };
        const QDateTime end = QDateTime::currentDateTimeUtc().addSecs(900);
        QFile::remove(m_config.filePath("commands"));
        evaluate("Desktop.stopTracker(15)");
        QTRY_COMPARE(commands(), (QStringList{stop, resume}));
        const auto said = QRegularExpression("=(\\S+ \\S+) UTC").match(takeCommands().last()).captured(1);
        const qint64 late = end.secsTo(QDateTime::fromString(said + "Z", "yyyy-MM-dd HH:mm:sst"));
        QVERIFY2(late >= 0 && late < 5, qPrintable(said));
        evaluate("Desktop.stopTracker(0)");
        QTRY_COMPARE(commands(), (QStringList{stop, resume, stop}));
        QFile broken(m_config.filePath("systemd-run.broken"));
        QVERIFY(broken.open(QIODevice::WriteOnly));
        evaluate("Desktop.stopTracker(15)");
        QTRY_COMPARE(evaluate("toast.message").toString(), "Tracking stays paused until you resume it. no user bus");
        broken.remove();
        QFile::remove(m_config.filePath("commands"));
        evaluate("Desktop.startTracker()");
        QTRY_COMPARE(takeCommands(), (QStringList{"systemctl --user start personale-tracker.service", "systemctl --user stop personale-resume*.timer"}));
        QTRY_VERIFY(!evaluate("Desktop.busy").toBool());
    }

    void aRefusedUndoSaysWhyAndLeavesTheHistory() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("!!list?.rows?.[0]?.times?.length").toBool());
        evaluate("list.select(0)");
        settle();
        const int before = evaluate("toast.history.length").toInt();
        press(Qt::Key_1);
        QTRY_COMPARE(evaluate("toast.history.length").toInt(), before + 1);
        QTRY_COMPARE(m_server.writes.size(), 1);
        m_server.refusedPath = "/api/clients/blocks";
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(evaluate("toast.message").toString(), "Not undone. Globex is locked");
        QCOMPARE(evaluate("toast.history.length").toInt(), before);
    }

    void enterNeverOpensAResultOfAnEarlierText() {
        evaluate("chooser.get().choose({ options: [], placeholder: '', search: (text, done) => { if (text === 'ab') done([{ label: 'Old', value: 'old' }]) }, handler: value => Session.toast('Chose ' + value, undefined) })");
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
        type("ab");
        QTRY_COMPARE(evaluate("chooser.get().matches.length").toInt(), 1);
        type("c");
        press(Qt::Key_Return);
        QVERIFY(evaluate("chooser.get().opened").toBool());
        press(Qt::Key_Backspace);
        settle();
        press(Qt::Key_Return);
        QTRY_COMPARE(evaluate("toast.message").toString(), "Chose old");
    }
};

std::unique_ptr<QObject> shellTests() { return std::make_unique<ShellTests>(); }

#include "shell_tests.moc"
