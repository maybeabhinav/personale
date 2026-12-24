#include "app_test.h"

class BillingTests : public AppTest {
    Q_OBJECT

private slots:
    void theClientsPageKeepsItsPeriod() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        QTRY_VERIFY(evaluate("!!view?.openClient").toBool());
        evaluate("view.step(-1)");
        const QString from = evaluate("view.from").toString();
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_COMPARE(m_window->property("page").toString(), "today");
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        QTRY_COMPARE(evaluate("view?.from ?? ''").toString(), from);
        evaluate("view.step(0)");
    }

    void aTimesheetShowsAndExportsTheNumbersOfTheServer() {
        evaluate("timesheet.get().show('Globex', undefined, '2026-01-01', '2026-01-31', 'January 2026', false)");
        QTRY_COMPARE(evaluate("timesheet.get().rows.length").toInt(), 2);
        QCOMPARE(evaluate("timesheet.get().table(true)").toString(), QString("\"Date\",\"Project\",\"Description\",\"Hours\",\"Amount CHF\"\n"
            "\"2026-01-05\",\"\",\"Cart fix, Call, \"\"launch\"\"\",\"1.11\",\"77.77\"\n\"2026-01-06\",\"Shop\",\"Shop\",\"0.44\",\"33.33\"\n\"Total\",\"\",\"\",\"1.57\",\"111.12\"\n"));
        const QString page = evaluate("timesheet.get().page('')").toString();
        for (const char *shown : {"Timesheet", "1.11", "CHF 77.77", "1.57", "CHF 111.12"})
            QVERIFY2(page.contains(shown), shown);
        evaluate("Settings.rounding = 15");
        QTRY_VERIFY(m_server.reads.last().contains("rounding=15"));
        qputenv("HOME", m_config.path().toUtf8());
        const QString pdf = evaluate("Desktop.savePdf('Globex.pdf', timesheet.get().page(''))").toString();
        QFile file(pdf);
        QVERIFY2(pdf.startsWith(m_config.path()) && file.open(QIODevice::ReadOnly) && file.read(4) == "%PDF", qPrintable(pdf));
        evaluate("Settings.rounding = 0");
        evaluate("timesheet.get().close()");
        QTRY_VERIFY(!evaluate("timesheet.visible").toBool());
    }

    void theNextNumberFollowsTheYearOfTheInvoice() {
        const auto next = [this](const char *numbers, const char *date) { return evaluate(QString("Billing.nextNumber([%1], '%2')").arg(numbers, date)).toString(); };
        QCOMPARE(next("", "2026-12-24"), "2026-1");
        QCOMPARE(next("'2026-12', '2026-1'", "2026-12-31"), "2026-13");
        QCOMPARE(next("'2026-12', '2026-1'", "2027-01-02"), "2027-1");
        QCOMPARE(next("'2026-12', '2026-01', '2025-1'", "2027-01-02"), "2027-01");
        QCOMPARE(next("'2026-012-A'", "2027-01-02"), "2027-001-A");
        QCOMPARE(next("'2026-A'", "2026-12-31"), "2026-A-2");
        QCOMPARE(next("'INV-041'", "2027-01-02"), "INV-042");
        QCOMPARE(next("'INV-A'", "2027-01-02"), "INV-A-2");
        QCOMPARE(next("'20260042'", "2027-01-02"), "20260043");
    }

    void aDueDateWithoutAYearIsAfterTheInvoice() {
        QCOMPARE(evaluate("['7 Jan', '7.1', '24 Dec', '31 Dec', '7 Jan 2026'].map(text => Format.readDate(text, '2026-12-24')).join()").toString(), "2027-01-07,2027-01-07,2026-12-24,2026-12-31,2026-01-07");
        openTimesheet();
        evaluate("timesheet.get().startInvoice()");
        QTest::qWait(60);
        fill("timesheet", "Invoice date", "2026-12-24");
        fill("timesheet", "Due date", "7 Jan");
        QCOMPARE(evaluate("timesheet.get().dueOn").toString(), "2027-01-07");
        closeTimesheet();
    }

    void aTypedNumberFollowsTheAmountsFormat() {
        const QString read = "['1,250', '1.250', '85.50', '85,50', '1,250.50', '1.250,50', '0,125', '1,25,0', ''].map(text => String(Format.number(text))).join(' ')";
        QCOMPARE(evaluate(read).toString(), "1250 1.25 85.5 85.5 1250.5 NaN NaN NaN null");
        evaluate("Settings.decimalComma = true");
        QCOMPARE(evaluate(read).toString(), "1.25 1250 85.5 85.5 NaN 1250.5 0.125 NaN null");
        QCOMPARE(evaluate("Format.number(Format.typed(85.125))").toDouble(), 85.125);
        evaluate("Settings.decimalComma = false");
    }

    void anInvoiceIsSentWithTheAmountsOfTheServer() {
        qputenv("HOME", m_config.path().toUtf8());
        evaluate("Settings.taxPercent = 19; timesheet.get().show('Globex', undefined, '2026-01-01', '2026-01-31', 'January 2026', false)");
        QTRY_VERIFY(evaluate("timesheet.get().opened && timesheet.get().canInvoice").toBool());
        QTRY_COMPARE(evaluate("timesheet.get().nextNumber").toString(), "2026-08");
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("timesheet.get().invoicing").toBool());
        QVERIFY(m_server.writes.isEmpty());
        evaluate("timesheet.get().createInvoice()");
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonObject invoice = QJsonDocument::fromJson(m_server.writes[0].body).object();
        QCOMPARE(m_server.writes[0].path, "/api/invoices");
        QCOMPARE(invoice["number"].toString(), "2026-08");
        QCOMPARE(invoice["net"].toDouble(), 111.12);
        QCOMPARE(invoice["tax"].toDouble(), 21.07);
        QCOMPARE(invoice["taxPercent"].toDouble(), 19.0);
        QCOMPARE(invoice["currency"].toString(), "CHF");
        QCOMPARE(invoice["bill"]["currency"].toString(), "CHF");
        QVERIFY(!invoice["bill"].toObject().contains("rate"));
        QVERIFY(invoice["page"].toString().contains("Invoice 2026-08") && invoice["page"].toString().contains("CHF 132.19"));
        QTRY_VERIFY(evaluate("timesheet.get().saved").toString().endsWith("Invoice 2026-08 Globex.pdf"));
        QVERIFY(m_server.reads.contains("/api/invoices/4/page"));
        evaluate("Settings.taxPercent = 0; timesheet.get().close()");
        QTRY_VERIFY(!evaluate("timesheet.visible").toBool());
    }

    void billingOpensOnTheLastCompletedMonthAndARowOpensItsTimesheet() {
        openBilling({billingRow("Acme", QJsonValue(), 9.99, 12.34, "CHF"), billingRow("Globex", QJsonValue(), 1.23, 45.67, "$")},
            {QJsonObject{{"currency", "CHF"}, {"hours", 9.98}, {"amount", 12.35}, {"billedAmount", 0}, {"openAmount", 12.35}},
                QJsonObject{{"currency", "$"}, {"hours", 1.24}, {"amount", 45.68}, {"billedAmount", 1.01}, {"openAmount", 44.67}}});
        const QDate today = QDate::fromString(evaluate("Session.today").toString(), Qt::ISODate);
        const QDate first = QDate(today.year(), today.month(), 1);
        QCOMPARE(evaluate("view.from").toString(), first.addMonths(-1).toString(Qt::ISODate));
        QCOMPARE(evaluate("view.to").toString(), first.addDays(-1).toString(Qt::ISODate));
        const QStringList shown = shownTexts();
        for (const char *text : {"9.99", "CHF 12.34", "1.23", "$ 45.67", "9.98", "CHF 12.35", "1.24", "$ 45.68", "$ 1.01", "$ 44.67", "1h 30m of this month has no client yet"})
            QVERIFY2(shown.contains(text), text);
        QVERIFY(shown.contains("NOK 100.00  +  NOK 19.00 tax"));
        press(Qt::Key_Left);
        QCOMPARE(evaluate("view.from").toString(), first.addMonths(-2).toString(Qt::ISODate));
        press(Qt::Key_T);
        QCOMPARE(evaluate("view.from").toString(), first.addMonths(-1).toString(Qt::ISODate));
        press(Qt::Key_Right);
        press(Qt::Key_Right);
        QCOMPARE(evaluate("view.from").toString(), first.toString(Qt::ISODate));
        press(Qt::Key_T);
        evaluate("list.select(0)");
        press(Qt::Key_J);
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("timesheet.get().opened").toBool());
        QCOMPARE(evaluate("timesheet.get().client + ' ' + timesheet.get().from").toString(), "Globex " + first.addMonths(-1).toString(Qt::ISODate));
        evaluate("timesheet.get().close()");
        QTRY_VERIFY(!evaluate("timesheet.visible").toBool());
    }

    void aBilledProjectOffersNoInvoice() {
        const QString month = evaluate("view.from").toString();
        m_server.billedPeriod = {{"id", 1}, {"client", "Globex"}, {"project", "Shop"}, {"fromDate", month}, {"toDate", evaluate("view.to").toString()}, {"seconds", 7200}, {"rate", 70}, {"rounding", 0}};
        QJsonObject billed = billingRow("Globex", "Shop", 2, 140, "CHF");
        billed["billed"] = m_server.billedPeriod;
        billed["invoice"] = QJsonObject{{"id", 3}, {"number", "2026-07"}, {"paidOn", QJsonValue()}, {"canceled", false}, {"net", 100}, {"tax", 19}, {"currency", "NOK"}};
        openBilling({billingRow("Globex", QJsonValue(), 2, 140, "CHF"), billed}, {});
        QVERIFY(shownTexts().contains("Partly billed") && shownTexts().contains("2026-07 overdue") && shownTexts().contains("NOK 100.00"));
        openMenuOf(0);
        QVERIFY(!menuLabels().contains("Create invoice") && !menuLabels().contains("Mark as billed"));
        closeMenu();
        openMenuOf(1);
        QVERIFY(menuLabels().contains("Create invoice") && menuLabels().contains("Mark as billed"));
        closeMenu();
        openMenuOf(2);
        QVERIFY(!menuLabels().contains("Create invoice") && menuLabels().contains("Mark as paid"));
        closeMenu();
        evaluate("Session.timesheetRequested('Globex', 'Shop', view.from, view.to, 'x', true)");
        QTRY_VERIFY(evaluate("!!timesheet.get().statement && !!timesheet.get().invoice").toBool());
        QVERIFY(!evaluate("timesheet.get().canInvoice || timesheet.get().invoicing").toBool());
        evaluate("timesheet.get().close()");
        QTRY_VERIFY(!evaluate("timesheet.visible").toBool());
        m_server.billedPeriod = {};
        openBilling({}, {});
    }

    void theExportHasTheNumbersOfTheServer() {
        openBilling({billingRow("Globex", "Shop", 9.99, 12.34, "CHF")}, {});
        press(Qt::Key_Tab);
        press(Qt::Key_Tab);
        QCOMPARE(evaluate("focused?.text").toString(), "Export");
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
        QCOMPARE(evaluate("chooser.get().options[0].detail").toString(), "Exact hours");
        press(Qt::Key_Return);
        QTRY_COMPARE(QGuiApplication::clipboard()->text(), "Client\tProject\tRecorded seconds\tHours\tRate\tAmount\tCurrency\nGlobex\tShop\t7200\t9.99\t70.00\t12.34\tCHF\n");
        openBilling({}, {});
    }

    void thePaletteOffersTheTimesheetOfAClient() {
        press(Qt::Key_K, Qt::ControlModifier);
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
        for (const char letter : QByteArray("time glob"))
            QTest::keyClick(m_window, letter);
        QCOMPARE(evaluate("chooser.get().matches[0].label").toString(), "Timesheet: Globex, last month");
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("timesheet.get().opened").toBool());
        QCOMPARE(evaluate("timesheet.get().from").toString(), evaluate("Format.month(Session.today, -1)").toString());
        evaluate("timesheet.get().close()");
        QTRY_VERIFY(!evaluate("timesheet.visible").toBool());
    }

    void aClickedButtonUsesTheTextThatIsStillBeingTyped() {
        qputenv("HOME", m_config.path().toUtf8());
        evaluate("timesheet.get().show('Globex', undefined, '2026-01-01', '2026-01-31', 'January 2026', false)");
        QTRY_COMPARE(evaluate("timesheet.get().rows.length").toInt(), 2);
        QTest::qWait(100);
        click("Shop");
        press(Qt::Key_A, Qt::ControlModifier);
        for (const char letter : QByteArray("Built it"))
            QTest::keyClick(m_window, letter);
        QVERIFY(m_server.writes.isEmpty());
        click("Save PDF");
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/timesheet/note");
        QVERIFY(evaluate("timesheet.get().page('')").toString().contains("Built it"));
        QTRY_VERIFY(evaluate("timesheet.get().saved").toString().endsWith(".pdf"));
        click("Invoice…");
        QTRY_VERIFY(evaluate("timesheet.get().invoicing").toBool());
        for (int i = 0; i < 3; ++i)
            press(Qt::Key_Tab);
        press(Qt::Key_9);
        press(Qt::Key_5);
        click("Mark as billed");
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(m_server.writes[1].path, "/api/clients/billed");
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[1].body).object()["rate"].toDouble(), 95.0);
        evaluate("timesheet.get().close()");
        QTRY_VERIFY(!evaluate("timesheet.visible").toBool());
    }

    void aClientRowShowsTheNumbersOfTheWholeClient() {
        const QJsonArray rows{billingRow("Globex", QJsonValue(), 1.11, 11.11, "CHF"), billingRow("Globex", "Shop", 2.22, 22.22, "CHF")};
        const QJsonArray totals{QJsonObject{{"currency", "CHF"}, {"hours", 3.34}, {"amount", 33.34}, {"billedAmount", 0}, {"openAmount", 33.34}}};
        QJsonObject whole{{"client", "Globex"}, {"seconds", 14400}, {"hours", 3.34}, {"amount", 33.34}, {"currency", "CHF"}, {"lines", 4}, {"missing", 2},
            {"billed", QJsonValue()}, {"invoice", QJsonValue()}, {"perProject", false}};
        m_server.billingClients = {whole};
        m_server.reads.clear();
        openBilling(rows, totals);
        QCOMPARE(shownTexts().count("3.34"), 2);
        QVERIFY(shownTexts().contains("CHF 11.11") && shownTexts().contains("CHF 22.22"));
        QCOMPARE(m_server.reads.filter("/api/clients/statement").size(), 0);
        whole["perProject"] = true;
        m_server.billingClients = {whole};
        openBilling(rows, totals);
        QTRY_COMPARE(shownTexts().count("3.34"), 1);
        m_server.billingClients = {};
        openBilling({billingRow("Globex", QJsonValue(), 1.11, 11.11, "CHF")}, {});
        QVERIFY(shownTexts().contains("CHF 11.11"));
        openBilling({}, {});
    }

    void aClearedDescriptionIsNotExported() {
        qputenv("HOME", m_config.path().toUtf8());
        m_server.notes = {{"2026-01-06", "Old text"}};
        openTimesheet();
        click("Old text");
        press(Qt::Key_A, Qt::ControlModifier);
        press(Qt::Key_Backspace);
        click("Save CSV");
        QTRY_VERIFY(evaluate("timesheet.get().saved").toString().endsWith(".csv"));
        QFile file(evaluate("timesheet.get().saved").toString());
        QVERIFY(file.open(QIODevice::ReadOnly));
        const QByteArray text = file.readAll();
        QVERIFY2(text.contains("\"Shop\",\"Shop\",\"0.44\"") && !text.contains("Old text"), text);
        closeTimesheet();
        m_server.notes = {};
    }

    void aPendingInvoiceNeverRunsLater() {
        openTimesheet();
        click("Invoice…");
        QTRY_VERIFY(evaluate("timesheet.get().invoicing").toBool());
        for (int i = 0; i < 3; ++i)
            press(Qt::Key_Tab);
        const auto statement = [this](int rate) { return evaluate(QString("Billing.statementPath('Globex', undefined, '2026-01-01', '2026-01-31', { rate: %1 })").arg(rate)).toString(); };
        m_server.heldPath = statement(9);
        press(Qt::Key_9);
        click("Create invoice");
        click("Back");
        QVERIFY(!evaluate("timesheet.get().invoicing").toBool());
        m_server.heldPath.clear();
        QTest::qWait(50);
        for (const auto &answer : std::exchange(m_server.held, {}))
            answer();
        QTest::qWait(150);
        QVERIFY(m_server.writes.isEmpty());

        click("Invoice…");
        for (int i = 0; i < 3; ++i)
            press(Qt::Key_Tab);
        m_server.broken = true;
        press(Qt::Key_5);
        click("Create invoice");
        QTest::qWait(150);
        m_server.broken = false;
        evaluate("Api.refresh()");
        QTest::qWait(150);
        QVERIFY(m_server.writes.isEmpty());
        closeTimesheet();
    }

    void aTimesheetWithSeveralCurrenciesShowsNoSum() {
        m_server.lineCurrency = "$";
        openTimesheet();
        QVERIFY(evaluate("timesheet.get().table(true)").toString().endsWith("\"33.33\",\"$\"\n\"Total\",\"\",\"\",\"1.57\",\"\",\"Several currencies\"\n"));
        const QString page = evaluate("timesheet.get().page('')").toString();
        QVERIFY(page.contains("$ 33.33") && page.contains("CHF 77.77") && !page.contains("111.12"));
        closeTimesheet();
        m_server.lineCurrency.clear();
        QJsonObject row = billingRow("Globex", QJsonValue(), 2, 140, "CHF");
        row["mixedCurrency"] = true;
        openBilling({row}, {});
        QVERIFY(shownTexts().contains("Several currencies") && !shownTexts().contains("CHF 140.00"));
        openBilling({}, {});
    }
};

std::unique_ptr<QObject> billingTests() { return std::make_unique<BillingTests>(); }

#include "billing_tests.moc"
