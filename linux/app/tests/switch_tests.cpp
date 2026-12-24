#include "app_test.h"

/** Without Billing the app shows and asks for time only. */
class SwitchTests : public AppTest {
    Q_OBJECT

    QStringList moneyRequests() { return m_server.reads.filter(QRegularExpression("/api/(invoices|clients/billing)|currency=|taxPercent=|dueDays=|rounding=")); }

    static QStringList moneyWords(const QStringList &texts) {
        static const QRegularExpression words("\\b(rates?|invoices?|tax|currency|billed|billing|billable|amounts?|timesheet|paid|overdue|business)\\b|[€$£]|CHF", QRegularExpression::CaseInsensitiveOption);
        return QStringList(texts).filter(words);
    }

    QStringList textsIn(const char *item) {
        return evaluate(QString("(() => { const found = []; const walk = item => { if (!item.visible) return; for (const text of [item.text, item.placeholderText, item.hint]) if (typeof text === 'string') found.push(text); for (const child of item.children) walk(child) }; walk(%1); return found })()").arg(item)).toStringList();
    }

    void open(const char *page) {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page));
        QTRY_VERIFY(evaluate("!!view && !view.isBlank").toBool());
        QTest::qWait(80);
    }

private slots:
    void noPageShowsOrLoadsMoney() {
        m_server.invoiceSums = {QJsonObject{{"currency", "€"}, {"open", 1200}, {"overdue", 300}, {"openCount", 2}, {"overdueCount", 1}}};
        for (const char *page : {"today", "activity", "clients", "rules", "billing", "focus", "insights", "categories", "review", "settings"}) {
            open(page);
            const bool isSettings = QLatin1String(page) == "settings";
            QCOMPARE(moneyWords(textsIn("contentItem")).join(" | "), isSettings ? "Billing | Billing" : "");
            if (isSettings)
                evaluate("view.section = 'Billing'");
            QCOMPARE(moneyWords(textsIn("contentItem")).join(" | "), isSettings ? "Billing | Billing | Billing | Use Billing | Rates, invoices and billed periods. Off by default." : "");
        }
        open("clients");
        evaluate("view.openClient('Globex')");
        QTest::qWait(80);
        QCOMPARE(moneyWords(textsIn("contentItem")), QStringList());
        open("billing");
        QCOMPARE(m_window->property("page").toString(), "clients");
        QCOMPARE(moneyRequests(), QStringList());
        QVERIFY(evaluate("stages.itemAt(pages.indexOf('billing')).item === null").toBool());
        m_server.invoiceSums = {};
    }

    void noDialogShowsOrLoadsMoney() {
        for (const char *show : {"profile.get().show('Globex')", "profile.get().show('')", "shortcuts.get().open()", "assignDialog.get().show({ app: 'foot', detail: 'notes' })", "breakDialog.get().add()",
                 "excludeDialog.get().show({ from: '2026-01-05T09:00:00Z', to: '2026-01-05T09:10:00Z' })", "timesheet.get().show('Globex', undefined, '2026-01-01', '2026-01-31', 'January 2026', true)"}) {
            evaluate(show);
            QTest::qWait(120);
            const QByteArray dialog = QByteArray(show).split('.').first() + ".get()";
            QVERIFY2(evaluate(dialog + ".opened").toBool(), show);
            QCOMPARE(moneyWords(textsIn(dialog + ".contentItem")).join(" | "), "");
            evaluate(dialog + ".close()");
            QTRY_VERIFY(!evaluate("hasPopup").toBool());
        }
        press(Qt::Key_K, Qt::ControlModifier);
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
        QVERIFY(menuLabels().contains("Hours: Globex, last month"));
        QCOMPARE(moneyWords(menuLabels() + evaluate("chooser.get().options.map(option => option.detail ?? '')").toStringList()), QStringList());
        closeMenu();
        QCOMPARE(moneyRequests(), QStringList());
    }

    void theHoursDialogExportsHoursAndDescriptions() {
        qputenv("HOME", m_config.path().toUtf8());
        openTimesheet();
        QCOMPARE(evaluate("timesheet.get().table(true)").toString(), QString("\"Date\",\"Project\",\"Description\",\"Hours\"\n"
            "\"2026-01-05\",\"\",\"Cart fix, Call, \"\"launch\"\"\",\"1.11\"\n\"2026-01-06\",\"Shop\",\"Shop\",\"0.44\"\n\"Total\",\"\",\"\",\"1.57\"\n"));
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("timesheet.get().saved").toString().endsWith(".csv"));
        closeTimesheet();
    }

    void theExportOfAllClientsHasHoursAndDescriptions() {
        open("clients");
        evaluate("view.back(); (() => { const find = item => { if (item.chooseHours) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; find(view).click() })()");
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
        QCOMPARE(menuLabels(), (QStringList{"Globex", "Copy the hours of all clients", "Save the hours of all clients as CSV"}));
        press(Qt::Key_Down);
        press(Qt::Key_Return);
        QTRY_COMPARE(QGuiApplication::clipboard()->text(), "Date\tClient\tProject\tDescription\tHours\n2026-01-05\tGlobex\t\tCart fix, Call, \"launch\"\t1.11\n2026-01-06\tGlobex\tShop\tShop\t0.44\n");
        QCOMPARE(moneyRequests(), QStringList());
    }

    void aClientIsSavedWithTheTermsItHad() {
        evaluate("profile.get().show('Globex')");
        QTest::qWait(60);
        fill("profile", "Hours per month", "40");
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(bodyOf(m_server.writes[0])["monthlyHours"].toDouble(), 40.0);
        QCOMPARE(bodyOf(m_server.writes[0])["rate"].toDouble(), 80.0);
        QTRY_VERIFY(!evaluate("profile.visible").toBool());
    }

    void theServerHearsTheSwitchOnlyWhenItsOwnIsAnother() {
        const QString on = "PUT {\"enabled\":true}", off = "PUT {\"enabled\":false}";
        QTRY_VERIFY(m_server.reads.contains("/api/settings/billing"));
        QTest::qWait(60);
        QCOMPARE(m_server.billingSwitch, QStringList());
        const int history = evaluate("toast.history.length").toInt();
        evaluate("Settings.billing = true");
        QTRY_COMPARE(m_server.billingSwitch, QStringList(on));
        evaluate("Settings.billing = false");
        QTRY_COMPARE(m_server.billingSwitch, (QStringList{on, off}));
        m_server.protectsBilled = true;
        evaluate(QString("Settings.serverUrl = 'http://localhost:%1'").arg(m_server.serverPort()));
        QTRY_COMPARE(m_server.billingSwitch, (QStringList{on, off, off}));
        evaluate("Settings.serverUrl = ''");
        QTRY_VERIFY(evaluate("Api.online && !view.isBlank").toBool());
        QVERIFY(evaluate("toast.history.length").toInt() <= history);
    }

    void switchingBillingOffForgetsMoneyStepsAndLeavesThePage() {
        evaluate("Settings.billing = true");
        open("billing");
        evaluate("Session.toast('Invoice 7 is saved', done => Api.send('DELETE', '/api/invoices/7', undefined, done))");
        evaluate("Settings.billing = false");
        QTRY_COMPARE(m_window->property("page").toString(), "clients");
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(evaluate("toast.message").toString(), "Nothing to undo");
        QVERIFY(m_server.writes.isEmpty());
    }

    void theClientChartShowsOnlyTheChosenProject() {
        m_server.openDays = {QJsonObject{{"date", evaluate("Session.today").toString()}, {"client", "Globex"}, {"project", "Shop"}, {"seconds", 600}}};
        evaluate("Api.changed()");
        open("clients");
        const auto totals = [this] {
            return evaluate("(() => { const find = item => { if (item.bars !== undefined && item.sums !== undefined) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(view).bars.reduce((sum, bar) => sum + bar.total, 0) })()").toInt();
        };
        evaluate("list.show('Globex', undefined)");
        QTRY_COMPARE(totals(), 4200);
        evaluate("list.show('Globex', 'Shop')");
        QTRY_COMPARE(totals(), 600);
        evaluate("list.show('Globex', '')");
        QTRY_COMPARE(totals(), 3600);
        evaluate("list.project = undefined; list.client = ''");
        m_server.openDays = {};
        evaluate("Api.changed()");
    }

    void aRefusalNamesTheSwitch() {
        const QString text = "This time is billed. Turn on Billing in Settings to reopen it.";
        const char *other = "“x” already counts for Invoice Ninja";
        QCOMPARE(evaluate(QString("Session.reasonOf('%1', { status: 409, message: '%1' })").arg(QString::fromUtf8(other))).toString(), QString::fromUtf8(other));
        QCOMPARE(evaluate("Session.reasonOf('This day is billed.', { status: 409, message: 'This day is billed.', path: '/api/clients/timesheet/note' })").toString(), text);
        m_server.billedPeriod = {{"id", 1}, {"client", "Globex"}, {"project", QJsonValue()}, {"fromDate", "2026-01-01"}, {"toDate", "2026-01-31"}, {"seconds", 7200}};
        evaluate("Api.changed()");
        QTRY_COMPARE(evaluate("Session.knownPeriods.length").toInt(), 1);
        m_server.refusedPath = "/api/clients/blocks";
        m_server.refusal = "Globex is billed from 2026-01-01 to 2026-01-31";
        evaluate("Rules.assignBlock('2026-01-05T09:00:00Z', '2026-01-05T09:10:00Z', 'Globex', null)");
        QTRY_COMPARE(evaluate("toast.message").toString(), text);
        m_server.refusedPath.clear();
        openTimesheet();
        QVERIFY(!textsIn("timesheet.get().contentItem").contains(text) && !evaluate("timesheet.get().rows.some(row => row.isFixed)").toBool());
        closeTimesheet();
        m_server.billedPeriod = {};
        evaluate("Api.changed()");
    }

    void theSwitchBringsBillingBackWithoutARestart() {
        open("settings");
        evaluate("view.section = 'Billing'");
        evaluate("(() => { const find = item => { if (item.checked !== undefined && item.Accessible?.name === 'Use Billing') return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; const toggle = find(view); toggle.toggle(); toggle.toggled() })()");
        QVERIFY(evaluate("Settings.billing").toBool());
        QTRY_VERIFY(shownTexts().contains("Days to pay"));
        openBilling({billingRow("Globex", QJsonValue(), 9.99, 12.34, "CHF")}, {});
        QCOMPARE(m_window->property("page").toString(), "billing");
        QVERIFY(shownTexts().contains("CHF 12.34"));
        openInvoice();
        closeTimesheet();
        evaluate("Settings.billing = false; Settings.business = ''");
        open("clients");
        QCOMPARE(moneyWords(shownTexts()), QStringList());
        QVERIFY(evaluate("stages.itemAt(pages.indexOf('billing')).item === null").toBool());
        m_server.billingRows = {};
    }
};

std::unique_ptr<QObject> switchTests() { return std::make_unique<SwitchTests>(); }

#include "switch_tests.moc"
