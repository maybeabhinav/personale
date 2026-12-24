#include "app_test.h"

class BillingTests : public AppTest {
    Q_OBJECT

public:
    BillingTests() { m_hasBilling = true; }

private slots:
    void theBillingPageFitsEachWindow() {
        for (const QSize size : {QSize(1920, 1080), QSize(1280, 860), QSize(420, 700)}) {
            m_window->resize(size);
            openBilling({billingRow("Acme", QJsonValue(), 9.99, 12.34, "CHF"), billingRow("Globex", "Shop", 1.23, 45.67, "$")}, {});
            QVERIFY(evaluate("view.contentItem.children[0].width <= view.width").toBool());
        }
        m_window->resize(1280, 860);
        openBilling({}, {});
    }

    void theClientsHeaderHasTwoRowsInANarrowWindow() {
        m_window->resize(470, 700);
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        QTest::qWait(100);
        QVERIFY(evaluate("(() => { const find = item => { if (item.isStacked !== undefined) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(view) })().height <= 76").toBool());
        m_window->resize(1280, 860);
    }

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
        const QString paper = page();
        for (const char *shown : {"Timesheet", "1.11", "CHF 77.77", "1.57", "CHF 111.12"})
            QVERIFY2(paper.contains(shown), shown);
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
        QCOMPARE(next("'2027-1', '2026-13'", "2026-12-31"), "2026-14");
        QCOMPARE(next("'2026-5', '2026-7', '2026-6'", "2026-12-31"), "2026-8");
        QCOMPARE(next("'2026-A', '2026-A-2'", "2026-12-31"), "2026-A-3");
    }

    void aDueDateWithoutAYearIsAfterTheInvoice() {
        QCOMPARE(evaluate("['7 Jan', '7.1', '24 Dec', '31 Dec', '7 Jan 2026'].map(text => Format.readDate(text, '2026-12-24')).join()").toString(), "2027-01-07,2027-01-07,2026-12-24,2026-12-31,2026-01-07");
        openTimesheet();
        evaluate("timesheet.get().startInvoice()");
        QTest::qWait(60);
        fill("timesheet", "Invoice date", "2026-12-24");
        fill("timesheet", "Due date", "7 Jan");
        QVERIFY(page("7").contains("7 January 2027"));
        closeTimesheet();
    }

    void aTypedNumberFollowsTheAmountsFormat() {
        const QString read = "['1,250', '1.250', '85.50', '85,50', '1,250.50', '1.250,50', '0,125', '1,25,0', '', '-1,250'].map(text => String(Format.number(text))).join(' ')";
        QCOMPARE(evaluate(read).toString(), "1250 1.25 85.5 85.5 1250.5 NaN NaN NaN null -1250");
        evaluate("Settings.decimalComma = true");
        QCOMPARE(evaluate(read).toString(), "1.25 1250 85.5 85.5 NaN 1250.5 0.125 NaN null -1.25");
        QCOMPARE(evaluate("Format.number(Format.typed(85.125))").toDouble(), 85.125);
        evaluate("Settings.decimalComma = false");
    }

    void anInvoiceIsSentWithTheAmountsOfTheServer() {
        qputenv("HOME", m_config.path().toUtf8());
        evaluate("Settings.business = 'Jane Doe'; Settings.taxPercent = 19; timesheet.get().show('Globex', undefined, '2026-01-01', '2026-01-31', 'January 2026', false)");
        QTRY_VERIFY(evaluate("timesheet.get().opened && timesheet.get().canInvoice").toBool());
        QTRY_COMPARE(evaluate("timesheet.get().invoices.length").toInt(), 1);
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("timesheet.get().invoicing").toBool());
        QVERIFY(m_server.writes.isEmpty());
        evaluate("timesheet.get().createInvoice()");
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonObject invoice = QJsonDocument::fromJson(m_server.writes[0].body).object();
        QCOMPARE(m_server.writes[0].path, evaluate("Billing.invoicesPath()").toString());
        QCOMPARE(invoice["number"].toString(), "2026-08");
        QCOMPARE(invoice["net"].toDouble(), 111.12);
        QCOMPARE(invoice["tax"].toDouble(), 21.07);
        QCOMPARE(invoice["taxPercent"].toDouble(), 19.0);
        QCOMPARE(invoice["currency"].toString(), "CHF");
        QCOMPARE(invoice["bill"]["currency"].toString(), "CHF");
        QCOMPARE(invoice["bill"]["from"].toString() + invoice["bill"]["to"].toString(), "2026-01-012026-01-31");
        QVERIFY(!invoice["bill"].toObject().contains("rate"));
        QVERIFY(invoice["page"].toString().contains(">2026-08<") && invoice["page"].toString().replace(QChar(0xa0), ' ').contains("CHF 132.19"));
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
        QVERIFY(shown.contains("NOK 119.01"));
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
        QVERIFY(!menuLabels().contains("Create invoice") && menuLabels().contains("Mark as paid…"));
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
        QVERIFY(page().contains("Built it"));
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
        QTRY_COMPARE(evaluate("Api.writes").toInt(), 0);
        QTest::qWait(60);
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
        openInvoice();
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
        const QString paper = page();
        QVERIFY(paper.contains("$ 33.33") && paper.contains("CHF 77.77") && !paper.contains("111.12"));
        closeTimesheet();
        m_server.lineCurrency.clear();
        QJsonObject row = billingRow("Globex", QJsonValue(), 2, 140, "CHF");
        row["mixedCurrency"] = true;
        openBilling({row}, {});
        QVERIFY(shownTexts().contains("Several currencies") && !shownTexts().contains("CHF 140.00"));
        openBilling({}, {});
    }

    void aMonthIsDescribedWithTheKeyboardOnly() {
        m_server.unwrittenDays = 25;
        openTimesheet();
        const auto missing = [this] { return evaluate("timesheet.get().missing").toInt(); };
        const auto focused = [this] { return evaluate("activeFocusItem.Accessible.name").toString(); };
        QCOMPARE(missing(), 25);
        press(Qt::Key_Down);
        QVERIFY(focused().contains("1 January"));
        QCOMPARE(evaluate("activeFocusItem.text + '|' + activeFocusItem.placeholderText").toString(), "|Work");
        QVERIFY(evaluate("(() => { const walk = item => item.visible && (item.text === 'Only for you:  secret 1' || [...item.children].some(walk)); return walk(timesheet.get().contentItem) })()").toBool());
        press(Qt::Key_Return);
        QVERIFY(focused().contains("2 January"));
        press(Qt::Key_Up);
        QVERIFY(m_server.writes.isEmpty());
        type("Work");
        press(Qt::Key_Return);
        QVERIFY(focused().contains("2 January"));
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonObject note = bodyOf(m_server.writes[0]);
        QCOMPARE(note["note"].toString() + note["date"].toString() + note["project"].toString(), "Work2026-01-01");
        QTRY_COMPARE(missing(), 24);
        for (int day = 2; day <= 25; ++day) {
            press(Qt::Key_D, Qt::ControlModifier);
            if (day == 3)
                type("!");
            press(Qt::Key_Return);
        }
        QTRY_COMPARE(m_server.writes.size(), 25);
        QTRY_COMPARE(evaluate("Api.writes").toInt(), 0);
        QTRY_COMPARE(missing(), 0);
        const QJsonObject second = bodyOf(m_server.writes[1]);
        QCOMPARE(second["note"].toString() + second["date"].toString() + second["project"].toString(), "Work2026-01-02Shop");
        QCOMPARE(m_server.notes["2026-01-25"].toString(), "Work!");
        QVERIFY(!evaluate("typing && activeFocusItem.cursorPosition !== undefined").toBool());
        evaluate("toast.undoLast()");
        QTRY_COMPARE(missing(), 1);
        closeTimesheet();
        m_server.unwrittenDays = 0;
        m_server.notes = {};
    }

    void onlyLinesWithoutTextStayUntilTheSwitchIsTurnedOff() {
        m_server.unwrittenDays = 4;
        m_server.notes = {{"2026-01-02", "Done"}};
        openTimesheet();
        evaluate("timesheet.get().emptyOnly = timesheet.get().rows.filter(row => row.isMissing).map(timesheet.get().keyOf)");
        press(Qt::Key_Down);
        type("a");
        press(Qt::Key_Return);
        QVERIFY(evaluate("activeFocusItem.Accessible.name").toString().contains("3 January"));
        press(Qt::Key_D, Qt::ControlModifier);
        QCOMPARE(evaluate("activeFocusItem.text").toString(), "a");
        QTRY_COMPARE(m_server.writes.size(), 1);
        m_server.refusedPath = "/api/clients/timesheet/note";
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QTRY_COMPARE(evaluate("timesheet.get().missing").toInt(), 2);
        press(Qt::Key_Up);
        QCOMPARE(evaluate("activeFocusItem.text").toString(), "a");
        m_server.refusedPath.clear();
        closeTimesheet();
        QTRY_COMPARE(m_server.writes.size(), 3);
        m_server.unwrittenDays = 0;
        m_server.notes = {};
    }

    void aRefusedTextStaysVisibleAndStopsTheExport() {
        const auto shows = [this](const char *text) {
            return evaluate(QString("(() => { const walk = item => item.visible && (item.text === '%1' || [...item.children].some(walk)); return walk(timesheet.get().contentItem) })()").arg(text)).toBool();
        };
        m_server.unwrittenDays = 60;
        openTimesheet();
        m_server.refusedPath = "/api/clients/timesheet/note";
        press(Qt::Key_Down);
        press(Qt::Key_Down);
        type("Built it");
        press(Qt::Key_Return);
        QTRY_VERIFY(shows("Not saved. Globex is locked"));
        QTRY_VERIFY(evaluate("toast.opened && toast.isRaised && toast.z > timesheet.get().z").toBool());
        QTest::qWait(200);
        const QPointF at = evaluate("toast.contentItem.mapToItem(null, toast.contentItem.width - 14, 22)").toPointF();
        QTest::mouseClick(m_window, Qt::LeftButton, {}, at.toPoint());
        QTRY_VERIFY(!evaluate("toast.visible").toBool());
        QVERIFY(evaluate("timesheet.get().opened && activeFocusItem.Accessible.name.includes('3 January')").toBool());

        evaluate("timesheet.get().contentItem.forceActiveFocus()");
        const int writes = m_server.writes.size();
        click("Save PDF");
        QTest::qWait(150);
        QVERIFY(evaluate("timesheet.get().saved === '' && timesheet.get().problems[0].startsWith('The text of 2 Jan is not saved')").toBool());
        click("Invoice…");
        QTest::qWait(60);
        QVERIFY(!evaluate("timesheet.get().invoicing").toBool());
        QCOMPARE(m_server.writes.size(), writes);

        const QString list = "(() => { const find = item => { if (item.positionViewAtEnd) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(timesheet.get().contentItem) })()";
        evaluate(list + ".positionViewAtEnd()");
        QTest::qWait(100);
        QVERIFY(!shows("Not saved. Globex is locked"));
        evaluate(list + ".positionViewAtBeginning()");
        QTRY_VERIFY(shows("Built it") && shows("Not saved. Globex is locked"));
        click("Use the saved text");
        QTRY_VERIFY(!shows("Built it") && evaluate("timesheet.get().problems.length === 0").toBool());
        QCOMPARE(m_server.writes.size(), writes);
        m_server.refusedPath.clear();
        closeTimesheet();
        m_server.unwrittenDays = 0;
    }

    void anInvoiceAnswerStaysWithTheTimesheetThatAskedForIt() {
        qputenv("HOME", m_config.path().toUtf8());
        openInvoice();
        evaluate("(() => { const sheet = timesheet.get(); sheet.createInvoice(); sheet.close(); sheet.show('Acme', undefined, '2026-01-01', '2026-01-31', 'January 2026', false) })()");
        QTRY_VERIFY(m_server.reads.contains("/api/invoices/4/page"));
        QTRY_COMPARE(evaluate("Api.writes").toInt(), 0);
        QTest::qWait(100);
        QVERIFY(evaluate("!timesheet.get().made && !timesheet.get().creating && timesheet.get().saved === ''").toBool());
        closeTimesheet();
        openInvoice();
        m_server.refusedPath = "/api/invoices";
        evaluate("(() => { const sheet = timesheet.get(); sheet.createInvoice(); sheet.close() })()");
        QTRY_COMPARE(evaluate("toast.message").toString(), "Invoice 2026-08 is not saved. Globex is locked");
        m_server.refusedPath.clear();
    }

    void aRefusedInvoiceIsNotUsedAgainAndSaysWhy() {
        m_server.refusedPath = "/api/invoices/3";
        const int history = evaluate("toast.history.length").toInt();
        evaluate("Billing.invoiceOptions({ id: 3, number: '2026-07', client: 'Globex', canceled: true, restorable: true })[1].value()");
        QTRY_COMPARE(m_server.writes.size(), 1);
        QTRY_COMPARE(evaluate("toast.message").toString(), "The invoice was not changed. Globex is locked");
        QCOMPARE(evaluate("toast.history.length").toInt(), history);
        m_server.refusedPath.clear();
    }

    void aRenamedClientStaysInItsTimesheetAndUndoIsExact() {
        openTimesheet();
        evaluate("profile.get().show('Globex')");
        QTest::qWait(60);
        fill("profile", "Name", "Initech");
        fill("profile", "Hourly rate", "95");
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QTRY_VERIFY(!evaluate("profile.visible").toBool());
        QCOMPARE(evaluate("timesheet.get().client").toString(), "Initech");
        closeTimesheet();
        evaluate("toast.undoLast()");
        QTRY_COMPARE(m_server.writes.size(), 3);
        QCOMPARE(bodyOf(m_server.writes[2])["client"].toString(), "Initech");
        QCOMPARE(bodyOf(m_server.writes[2])["rate"].toDouble(), 80.0);
        QCOMPARE(bodyOf(m_server.writes[2])["monthlyHours"].toDouble(), 60.0);
        QTRY_VERIFY(!evaluate("toast.undoing").toBool());
        evaluate("toast.undoLast()");
        QTRY_COMPARE(bodyOf(m_server.writes.last())["to"].toString(), "Globex");
        QTRY_VERIFY(!evaluate("toast.undoing").toBool());
    }

    void windowTitlesArePrintedOnlyWhenTheyAreSwitchedOn() {
        m_server.unwrittenDays = 2;
        openTimesheet();
        QVERIFY(!page().contains("secret") && page().contains(">Work<"));
        QVERIFY(!evaluate("timesheet.get().table(true)").toString().contains("secret"));
        evaluate("Settings.windowTitles = true");
        QVERIFY(page().contains("secret 1"));
        evaluate("Settings.windowTitles = false");
        closeTimesheet();
        m_server.unwrittenDays = 0;
    }

    void eachLayoutPrintsTheLinesOfTheServerAndTheSameTotal() {
        openInvoice();
        QVERIFY(page("7").contains("Cart fix"));
        const QString total = "CHF 111.12";
        QVERIFY(page("7").contains(total));
        click("Per project");
        QTRY_VERIFY(page("7").contains("CHF 77.78"));
        for (const char *shown : {"CHF 33.34", ">Work<", ">Shop<", ">Mixed<", "CHF 111.12"})
            QVERIFY2(page("7").contains(shown), shown);
        click("One line");
        QTRY_VERIFY(page("7").contains("CHF 111.13"));
        QVERIFY(page("7").contains("Work, January 2026") && page("7").contains(total) && !page("7").contains("Cart fix"));
        click("Create invoice");
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(bodyOf(m_server.writes[0])["layout"].toString(), "line");
        closeTimesheet();
    }

    void extraLinesAreSentAndTheServerAddsThemUp() {
        evaluate("Settings.taxPercent = 19");
        openInvoice();
        click("Add line");
        QTest::qWait(60);
        type("Hosting");
        QVERIFY(evaluate("timesheet.get().warnings.length === 1").toBool());
        fill("timesheet", "Price of extra line 1", "49");
        click("Add line");
        QTest::qWait(60);
        type("Discount");
        fill("timesheet", "Quantity of extra line 2", "2");
        fill("timesheet", "Price of extra line 2", "-10");
        QTRY_VERIFY(page("7").contains("−CHF 12.34"));
        for (const char *shown : {"CHF 56.78", "CHF 595.04", "CHF 500.01", "CHF 95.02", "CHF 111.12"})
            QVERIFY2(page("7").contains(shown), shown);
        const QJsonArray items = m_server.pricings.last()["items"].toArray();
        QCOMPARE(items.size(), 2);
        QCOMPARE(items[1]["price"].toDouble() * items[1]["quantity"].toDouble(), -20.0);
        m_server.storedItems = items;
        click("Create invoice");
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonObject invoice = bodyOf(m_server.writes[0]);
        QCOMPARE(invoice["items"].toArray(), items);
        QCOMPARE(invoice["net"].toDouble(), 500.01);
        QCOMPARE(invoice["tax"].toDouble(), 95.02);
        QTRY_VERIFY(evaluate("!!timesheet.get().made").toBool());
        QCOMPARE(evaluate("timesheet.get().statement.gross").toDouble(), 595.04);
        QCOMPARE(evaluate("timesheet.get().madePage").toString(), invoice["page"].toString());
        closeTimesheet();
        openTimesheet();
        QVERIFY(evaluate("timesheet.get().table(true)").toString().endsWith("\"\",\"\",\"Hosting\",\"\",\"56.78\"\n\"\",\"\",\"Discount\",\"\",\"-12.34\"\n\"Total\",\"\",\"\",\"1.57\",\"500.01\"\n"));
        closeTimesheet();
        m_server.storedItems = {};
        evaluate("Settings.taxPercent = 0");
    }

    void theTermsOfTheClientCountUnlessAnotherValueIsTyped() {
        m_server.clientTerms = {{"taxPercent", 7}, {"dueDays", 30}, {"invoiceNote", "IBAN 12"}, {"layout", "day"}};
        openInvoice();
        fill("timesheet", "Invoice date", "2026-02-01");
        QCOMPARE(evaluate("timesheet.get().page('7')").toString().count("3 March 2026"), 1);
        QVERIFY(page("7").contains("Tax 7%") && page("7").contains("IBAN 12") && !page().contains("IBAN 12"));
        fill("timesheet", "Tax percent", "0");
        QTRY_VERIFY(!page("7").contains("Tax"));
        QVERIFY(m_server.reads.last().contains("tax=0") && m_server.reads.last().contains("taxPercent="));
        fill("timesheet", "Due date", "0");
        QVERIFY(!page("7").contains("Due"));
        click("Create invoice");
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonObject invoice = bodyOf(m_server.writes[0]);
        QVERIFY(invoice["dueOn"].isNull());
        QCOMPARE(invoice["taxPercent"].toDouble(-1), 0.0);
        closeTimesheet();
        m_server.clientTerms = {{"taxPercent", QJsonValue()}, {"dueDays", 0}, {"invoiceNote", QJsonValue()}, {"layout", "day"}};
        openInvoice();
        QVERIFY(!page("7").contains("Due"));
        closeTimesheet();
        m_server.clientTerms["dueDays"] = QJsonValue();
    }

    void anInvoiceNeedsASender() {
        openInvoice();
        closeTimesheet();
        evaluate("Settings.business = ''");
        openTimesheet();
        click("Invoice…");
        fill("timesheet", "Invoice number", "77");
        click("Create invoice");
        QTest::qWait(100);
        QVERIFY(m_server.writes.isEmpty());
        fill("timesheet", "Your business", "Jane");
        QVERIFY(page("77").contains(">FROM<") && page("77").contains("Jane"));
        click("Create invoice");
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(bodyOf(m_server.writes[0])["number"].toString(), "77");
        QCOMPARE(evaluate("Settings.business").toString(), "Jane");
        closeTimesheet();
    }

    void anInvoiceIsPaidOnTheChosenDate() {
        const QString today = evaluate("Session.today").toString();
        const auto menu = [this] { return evaluate("Billing.invoiceOptions(view.invoices[0]).map(option => option.label).join()").toString(); };
        const auto pay = [this] {
            evaluate("Billing.invoiceOptions(view.invoices[0])[1].value()");
            QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
        };
        openBilling({}, {});
        QVERIFY(shownTexts().contains("Overdue"));
        pay();
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(bodyOf(m_server.writes[0])["paidOn"].toString(), today);
        QTRY_VERIFY(!evaluate("chooser.visible").toBool());
        pay();
        type("2026-01-20");
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(bodyOf(m_server.writes[1])["paidOn"].toString(), "2026-01-20");
        QTRY_VERIFY(!evaluate("chooser.visible").toBool());
        QTRY_COMPARE(evaluate("toast.history.length > 0 && toast.message").toString(), "Invoice 2026-07 is paid, 20 Jan");
        evaluate("toast.undoLast()");
        QTRY_COMPARE(m_server.writes.size(), 3);
        QVERIFY(bodyOf(m_server.writes[2])["paidOn"].isNull());

        QVERIFY(menu().contains("reopen its hours"));
        m_server.invoiceFields = {{"madePeriod", false}, {"dueOn", QJsonValue()}, {"state", "open"}};
        openBilling({}, {});
        QTRY_VERIFY(shownTexts().contains("Not paid"));
        QVERIFY(menu().contains("its hours stay billed") && !menu().contains("reopen"));
        m_server.invoiceFields = {{"canceled", true}, {"state", "canceled"}};
        openBilling({}, {});
        QTRY_VERIFY(shownTexts().contains("Canceled"));
        QCOMPARE(menu(), "Save the invoice PDF again");
        m_server.invoiceFields["restorable"] = true;
        openBilling({}, {});
        QTRY_COMPARE(menu(), "Save the invoice PDF again,Use this invoice again");
        m_server.invoiceFields = {};
        openBilling({}, {});
    }

    void aStoredInvoiceIsSavedFromItsStoredPage() {
        qputenv("HOME", m_config.path().toUtf8());
        m_server.reads.clear();
        evaluate("Billing.saveInvoicePage({ id: 4, number: 'S-1', client: 'Globex' }, path => Session.toast(path, undefined))");
        QTRY_VERIFY(evaluate("toast.message").toString().endsWith("Invoice S-1 Globex.pdf"));
        QCOMPARE(m_server.reads.filter("/statement").size(), 0);
        QCOMPARE(m_server.reads.count("/api/invoices/4/page"), 1);
    }

    void differentRatesAreMixedAndInvoiceSumsComeFromTheServer() {
        m_server.invoiceSums = {QJsonObject{{"currency", "€"}, {"open", 1200}, {"overdue", 300}, {"openCount", 2}, {"overdueCount", 1}},
            QJsonObject{{"currency", "$"}, {"open", 50}, {"overdue", 0}, {"openCount", 1}, {"overdueCount", 0}}};
        QJsonObject row = billingRow("Globex", QJsonValue(), 2, 140, "CHF");
        row["uniformRate"] = false;
        openBilling({row}, {});
        QTRY_VERIFY(shownTexts().contains("Mixed") && !shownTexts().contains("CHF 70.00"));
        QTRY_VERIFY(shownTexts().contains("€ 1,200.00, $ 50.00 not paid") && shownTexts().contains("€ 300.00 overdue"));
        m_server.invoiceSums = {};
        openBilling({}, {});
    }

    void theOpenMonthsAreOneRequest() {
        m_server.openMonths = {QJsonObject{{"month", "2025-11"}, {"from", "2025-11-01"}, {"to", "2025-11-30"}, {"clients", QJsonArray{"Globex"}},
                                   {"open", QJsonArray{QJsonObject{{"currency", "CHF"}, {"amount", 12.34}}}}, {"unassignedSeconds", 0}},
            QJsonObject{{"month", "2025-10"}, {"from", "2025-10-01"}, {"to", "2025-10-31"}, {"clients", QJsonArray()}, {"open", QJsonArray()}, {"unassignedSeconds", 900}}};
        m_server.reads.clear();
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        evaluate("Api.changed()");
        QTRY_VERIFY(shownTexts().contains("CHF 12.34") && shownTexts().contains("November 2025"));
        QVERIFY(!shownTexts().contains("October 2025"));
        QVERIFY(m_server.reads.filter("/api/clients/billing/months?count=3").size() >= 1);
        QCOMPARE(m_server.reads.filter("/api/clients/billing?").size(), 0);
        m_server.openMonths = {};
        evaluate("Api.changed()");
    }

    void theExportPerDayHasPrivateDescriptionsAndOneStatementPerInvoice() {
        m_server.unwrittenDays = 1;
        QJsonObject whole{{"client", "Globex"}, {"seconds", 14400}, {"hours", 3.34}, {"amount", 33.34}, {"currency", "CHF"}, {"lines", 4}, {"missing", 2},
            {"billed", QJsonValue()}, {"invoice", QJsonValue()}, {"perProject", false}, {"uniformRate", true}};
        const auto exported = [this] {
            QGuiApplication::clipboard()->clear();
            m_server.reads.clear();
            press(Qt::Key_Tab);
            press(Qt::Key_Tab);
            press(Qt::Key_Return);
            QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
            press(Qt::Key_Down);
            press(Qt::Key_Return);
            QTRY_VERIFY(!QGuiApplication::clipboard()->text().isEmpty());
        };
        const QJsonArray rows{billingRow("Globex", QJsonValue(), 1, 80, "CHF"), billingRow("Globex", "Shop", 1, 80, "CHF")};
        m_server.billingClients = {whole};
        openBilling(rows, {});
        exported();
        QCOMPARE(QGuiApplication::clipboard()->text(), "Date\tClient\tProject\tDescription\tRecorded seconds\tHours\tRate\tAmount\tCurrency\n2026-01-01\tGlobex\t\tWork\t3700\t1.00\t80.00\t80.00\tCHF\n");
        QCOMPARE(m_server.reads.filter("/statement").size(), 1);
        QVERIFY(!m_server.reads.filter("/statement")[0].contains("project="));
        whole["perProject"] = true;
        m_server.billingClients = {whole};
        openBilling({}, {});
        openBilling(rows, {});
        evaluate("view.forceActiveFocus()");
        exported();
        QCOMPARE(m_server.reads.filter("project=").size(), 2);
        m_server.billingClients = {};
        m_server.unwrittenDays = 0;
        openBilling({}, {});
    }

    void aProfileKeepsItsTermsAndTakesAProjectWithoutARule() {
        evaluate("profile.get().show('Globex')");
        QTRY_COMPARE(evaluate("profile.get().projects.join()").toString(), "Call,Shop");
        QTest::qWait(60);
        fill("profile", "Hourly rate of Shop", "95");
        fill("profile", "Another project", "Design");
        press(Qt::Key_Return);
        type("120");
        press(Qt::Key_Return);
        QCOMPARE(evaluate("profile.get().projects.join()").toString(), "Call,Design,Shop");
        evaluate("profile.get().part = 'invoices'");
        QTest::qWait(60);
        fill("profile", "Text on invoices", "IBAN 12");
        fill("profile", "Days to pay", "0");
        fill("profile", "Tax percent", "7");
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonObject saved = bodyOf(m_server.writes[0]);
        QCOMPARE(saved["projectRates"].toObject(), (QJsonObject{{"Design", 120}, {"Shop", 95}}));
        QCOMPARE(saved["taxPercent"].toDouble(), 7.0);
        QCOMPARE(saved["dueDays"].toInt(-1), 0);
        QCOMPARE(saved["invoiceNote"].toString(), "IBAN 12");
        QVERIFY(saved.contains("invoiceLayout") && saved["invoiceLayout"].isNull());
        QTRY_VERIFY(!evaluate("profile.visible").toBool());
        evaluate("toast.undoLast()");
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(bodyOf(m_server.writes[1])["rate"].toDouble(), 80.0);
        QVERIFY(bodyOf(m_server.writes[1])["taxPercent"].isNull());
    }
};

std::unique_ptr<QObject> billingTests() { return std::make_unique<BillingTests>(); }

#include "billing_tests.moc"
