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
        for (const char *page : {"today", "activity", "clients", "billing", "focus", "insights", "categories", "review", "settings"}) {
            open(page);
            const QStringList shown = moneyWords(textsIn("contentItem"));
            QCOMPARE(shown.join(" | "), QLatin1String(page) == "settings" ? "Billing | Rates, invoices and billed periods. Off by default." : "");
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

    void aRefusalNamesTheSwitch() {
        const QString text = "This time is billed. Turn on Billing in Settings to reopen it.";
        QCOMPARE(evaluate("Session.reasonOf('Globex is billed from 2026-01-01 to 2026-01-31. Reopen the period first.')").toString(), text);
        QCOMPARE(evaluate("Session.reasonOf('“x” already counts for Globex')").toString(), QString::fromUtf8("“x” already counts for Globex"));
        m_server.refusedPath = "/api/clients/blocks";
        m_server.refusal = "Globex is billed from 2026-01-01 to 2026-01-31";
        evaluate("Rules.assignBlock('2026-01-05T09:00:00Z', '2026-01-05T09:10:00Z', 'Globex', null)");
        QTRY_COMPARE(evaluate("toast.message").toString(), text);
        m_server.refusedPath.clear();
        m_server.billedPeriod = {{"id", 1}, {"client", "Globex"}, {"project", QJsonValue()}, {"fromDate", "2026-01-01"}, {"toDate", "2026-01-31"}, {"seconds", 7200}};
        evaluate("Api.changed()");
        QTRY_COMPARE(evaluate("Session.billed.length").toInt(), 1);
        openTimesheet();
        QVERIFY(textsIn("timesheet.get().contentItem").contains(text));
        closeTimesheet();
        m_server.billedPeriod = {};
        evaluate("Api.changed()");
    }

    void theSwitchBringsBillingBackWithoutARestart() {
        open("settings");
        evaluate("(() => { const find = item => { if (item.checked !== undefined && item.Accessible?.name === 'Billing') return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; const toggle = find(view); toggle.toggle(); toggle.toggled() })()");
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
