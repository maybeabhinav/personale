#include "app_test.h"

class RulesTests : public AppTest {
    Q_OBJECT

private slots:
    void aRuleIsSavedOnlyAfterItsFiguresAreShown() {
        openReview();
        QVERIFY(evaluate("item.detail").toString().startsWith("Q3 plan"));
        QVERIFY(!evaluate("view.bar.always").toBool());
        QTRY_VERIFY(evaluate("!!view.bar.rule").toBool());
        QCOMPARE(evaluate("view.bar.rule.keyword + ' ' + Rules.figures(view.bar.rule)").toString(), "Q3 plan 50m on 31 days");
        press(Qt::Key_A);
        QVERIFY(evaluate("view.bar.always").toBool());
        QVERIFY(m_server.writes.isEmpty());
        press(Qt::Key_1);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/rules");
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[0].body).array().first()["keyword"].toString(), "Q3 plan");
        QTest::qWait(100);
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(m_server.writes[1].path, "/api/clients/rules/2");
        m_server.rules.removeLast();
        serverChanged();
    }

    /** The server offers a rule after the third day by hand. It is never asked by an undo or by a key that gave nothing. */
    void aRuleIsOfferedAfterTheThirdDayByHand() {
        const QJsonObject rule{{"client", "Globex"}, {"project", QJsonValue()}, {"keyword", "Studio Northwind"}, {"app", QJsonValue()}, {"scope", QJsonValue()}};
        const auto give = [this] {
            openReview();
            press(Qt::Key_1);
            QTRY_COMPARE(m_server.offersAsked.size(), 1);
            QTest::qWait(60);
        };
        const auto takeBack = [this] {
            press(Qt::Key_Z, Qt::ControlModifier);
            QTRY_COMPARE(evaluate("Api.writes").toInt(), 0);
            QTest::qWait(60);
            QCOMPARE(m_server.offersAsked.size(), 1);
            m_server.offersAsked.clear();
            m_server.writes.clear();
        };
        m_server.offersAsked.clear();
        give();
        QCOMPARE(m_server.offersAsked[0]["blocks"][0]["client"].toString(), "Globex");
        QCOMPARE(m_server.offersAsked[0]["blocks"].toArray().size(), 2);
        QVERIFY(evaluate("toast.offer === null").toBool());
        takeBack();

        m_server.offer = {{"days", 3}, {"seconds", 5400}, {"why", "title Studio Northwind"}, {"rule", rule}};
        give();
        QTRY_COMPARE(evaluate("toast.offer?.text ?? ''").toString(), "Third day for Globex: title Studio Northwind");
        QVERIFY(evaluate("toast.message").toString().endsWith("counts for Globex"));
        QCOMPARE(m_server.writes.size(), 1);
        press(Qt::Key_A, Qt::ControlModifier);
        QTRY_VERIFY(evaluate("assignDialog.get().opened && Object.keys(assignDialog.get().preview).length > 0").toBool());
        QVERIFY(evaluate("toast.offer === null && !assignDialog.get().once").toBool());
        QCOMPARE(evaluate("[assignDialog.get().keyword, assignDialog.get().clientName(), assignDialog.get().effect(assignDialog.get().choice)].join()").toString(), "Studio Northwind,Globex,2h 30m on 31 days");
        QCOMPARE(m_server.writes.size(), 1);
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
        takeBack();

        give();
        QTRY_VERIFY(evaluate("!!toast.offer").toBool());
        evaluate("toast.answer(toast.offer.refuse)");
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(m_server.writes[1].path, "/api/clients/rules/offer/refused");
        QVERIFY(bodyOf(m_server.writes[1])["refused"].toBool() && bodyOf(m_server.writes[1])["keyword"] == rule["keyword"]);
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 3);
        QVERIFY(!bodyOf(m_server.writes[2])["refused"].toBool(true));
        QTRY_COMPARE(evaluate("Api.writes").toInt(), 0);
        takeBack();
        m_server.offer = {};
    }

    void aTypedTextShowsTheRuleThatWins() {
        m_server.ruleTest = {{"as", "folder"}, {"client", "Globex"}, {"project", QJsonValue()}, {"reason", QJsonObject{{"kind", "rule"}, {"keyword", "globex"}, {"ruleId", 1}}}, {"why", "It is the longest match."}, {"choices", QJsonArray()},
            {"others", QJsonArray{QJsonObject{{"client", "Acme"}, {"project", QJsonValue()}, {"keyword", "api"}, {"ruleId", 3}}}}};
        m_server.rules[0] = QJsonObject{{"id", 1}, {"client", "Globex"}, {"keyword", "globex"}, {"seconds", 0}, {"lastMatch", QJsonValue()}, {"stale", true}};
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "rules"));
        evaluate("Api.changed()");
        QTRY_VERIFY(!shownTexts().filter("No match in 90 days").isEmpty());
        fillIn("view", "Test a title, folder or address", "~/globex");
        QTRY_VERIFY(shownTexts().contains(QString::fromUtf8("It is the longest match. Also matches: “api” for Acme.")));
        QVERIFY(shownTexts().contains("Read as a folder") && shownTexts().contains("Edit rule"));
        QCOMPARE(m_server.ruleTexts, QStringList("~/globex"));
        press(Qt::Key_A, Qt::ControlModifier);
        press(Qt::Key_Backspace);
        QTRY_VERIFY(!shownTexts().contains("Read as a folder"));
        QCOMPARE(m_server.ruleTexts.size(), 1);
        m_server.rules[0] = QJsonObject{{"id", 1}, {"client", "Globex"}, {"keyword", "globex"}};
        serverChanged();
    }

    void aNumberOpensAClientWhenNoRowIsChosen() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 0 && !item").toBool());
        press(Qt::Key_1);
        QCOMPARE(evaluate("list.client").toString(), "Globex");
        press(Qt::Key_2);
        QCOMPARE(evaluate("list.client").toString(), "Globex");
        press(Qt::Key_Escape);
        QTRY_COMPARE(evaluate("list.client + list.rows[0].detail.slice(0, 7)").toString(), "Q3 plan");
        press(Qt::Key_J);
        press(Qt::Key_1);
        QTRY_VERIFY(evaluate("assignDialog.visible").toBool());
        QCOMPARE(evaluate("list.client").toString(), "");
        evaluate("assignDialog.get().close(); list.leave()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void theRuleOfALogRowIsDeletedAndComesBack() {
        m_server.rules[0] = QJsonObject{{"id", 1}, {"client", "Globex"}, {"project", "API"}, {"keyword", "globex"}, {"app", "foot"}};
        m_server.addedTime = {QJsonObject{{"time", "10:00:00"}, {"from", "2026-01-05T10:00:00Z"}, {"to", "2026-01-05T10:10:00Z"}, {"assigned", false}, {"away", false}, {"app", "foot"}, {"bundleId", "foot"}, {"domain", QJsonValue()},
            {"detail", "globex api"}, {"category", "Code"}, {"client", "Globex"}, {"seconds", 600}, {"reason", QJsonObject{{"kind", "rule"}, {"keyword", "globex"}, {"ruleId", 1}}}}};
        openLog();
        evaluate("Api.changed()");
        QTRY_VERIFY(evaluate("view.log.some(row => row.detail === 'globex api')").toBool());
        selectInLog("row.detail === 'globex api'");
        QVERIFY(rowMenu().contains(QString::fromUtf8("Edit rule “globex”")));
        pressInRowMenu("Delete rule “globex”");
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].method + m_server.writes[0].path, "DELETE/api/clients/rules/1");
        QTRY_VERIFY(evaluate("toast.message").toString().startsWith("Deleted"));
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        const QJsonValue back = QJsonDocument::fromJson(m_server.writes[1].body)[0];
        QCOMPARE(back["keyword"].toString() + "/" + back["client"].toString() + "/" + back["project"].toString() + "/" + back["app"].toString(), "globex/Globex/API/foot");
        m_server.addedTime = {};
        m_server.rules = {QJsonObject{{"id", 1}, {"client", "Globex"}, {"keyword", "globex"}}};
        evaluate("list.leave(); toast.history = []; Session.date = Session.today; Api.changed()");
        QTest::qWait(60);
    }

    void aRuleWithoutFiguresOpensTheDialog() {
        openReview();
        evaluate("view.bar.always = true; view.bar.rule = null");
        press(Qt::Key_1);
        QTRY_VERIFY(evaluate("assignDialog.get().opened && !assignDialog.get().once").toBool());
        QVERIFY(m_server.writes.isEmpty());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void severalRulesShowTheirFiguresBeforeTheyAreSaved() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 0").toBool());
        evaluate("list.select(0); list.marks.toggle(item)");
        press(Qt::Key_1);
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
        QVERIFY(m_server.writes.isEmpty());
        QCOMPARE(evaluate("chooser.get().options[0].detail").toString(), "50m on 31 days");
        evaluate("chooser.get().close(); list.marks.clear()");
        QTRY_VERIFY(!evaluate("chooser.visible").toBool());
    }

    void aRuleThatTakesTimeFromAnotherClientAsksFirst() {
        openReview();
        press(Qt::Key_S);
        QCOMPARE(evaluate("item.detail").toString(), "notes");
        QTRY_VERIFY(evaluate("!!view.bar.rule").toBool());
        press(Qt::Key_A);
        press(Qt::Key_1);
        QTRY_VERIFY(evaluate("assignDialog.visible").toBool());
        QVERIFY(m_server.writes.isEmpty());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void aCategoryChangeIsUndoneToTheEarlierCategory() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 1").toBool());
        evaluate("list.select(1)");
        QTRY_COMPARE(evaluate("item?.detail").toString(), "notes");
        evaluate("Apps.assignCategory(item, 'Other')");
        QTRY_COMPARE(m_server.writes.size(), 1);
        QTest::qWait(50);
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[1].body).array().first()["category"].toString(), "Code");
    }

    void aClientOpensToItsTimeAndEscapeCloses() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 0").toBool());
        evaluate("list.client = 'Globex'");
        QTRY_COMPARE(evaluate("list.rows[0].keyword").toString(), "globex");
        QVERIFY(evaluate("item === null").toBool());
        press(Qt::Key_J);
        QCOMPARE(evaluate("item?.keyword").toString(), "globex");
        press(Qt::Key_Escape);
        QCOMPARE(evaluate("item === null && list.client").toString(), "Globex");
        press(Qt::Key_Escape);
        QTRY_COMPARE(evaluate("list.rows[0].detail").toString().left(7), "Q3 plan");
        press(Qt::Key_Left);
        QVERIFY(evaluate("view.to < view.start(Session.today) && view.from === view.to.slice(0, 8) + '01'").toBool());
        press(Qt::Key_T);
        QCOMPARE(evaluate("view.to").toString(), evaluate("Session.today").toString());
    }

    void anAddedRuleHasAHeadingAndNoOldNumbers() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        evaluate("assignDialog.get().preview = { x: { seconds: 1 } }");
        evaluate("assignDialog.get().show({ app: '', detail: '' })");
        QTRY_VERIFY(evaluate("assignDialog.visible").toBool());
        QVERIFY(evaluate("assignDialog.get().isGeneral && Object.keys(assignDialog.get().preview).length === 0").toBool());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void aClientKeepsItsNumber() {
        evaluate("Settings.clientOrder = ['Umbrella', 'Globex', 'Acme']");
        const QString first = evaluate("Session.quickClients[0]").toString();
        QCOMPARE(first, "Globex");
        m_server.rules << QJsonObject{{"id", 12}, {"client", "Umbrella"}, {"keyword", "umbrella"}};
        serverChanged();
        QTRY_COMPARE(evaluate("Session.quickClients[0]").toString(), "Umbrella");
        m_server.rules.removeLast();
        evaluate("Settings.clientOrder = []");
        serverChanged();
        QTRY_COMPARE(evaluate("Session.quickClients[0]").toString(), "Globex");
    }

    void enterInTheClientFieldSavesTheTypedClient_data() {
        QTest::addColumn<QString>("typed");
        QTest::addColumn<QString>("saved");
        QTest::newRow("part of a name") << "glo" << "Globex";
        QTest::newRow("other case") << "gLOBEX" << "Globex";
    }

    void enterInTheClientFieldSavesTheTypedClient() {
        QFETCH(QString, typed);
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 0").toBool());
        evaluate("list.select(0)");
        QTest::qWait(60);
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        for (const QChar letter : typed)
            QTest::keyClick(m_window, letter.toLatin1());
        press(Qt::Key_Return);
        if (typed == "glo") {
            QCOMPARE(evaluate("assignDialog.get().clientName()").toString(), "Globex");
            press(Qt::Key_Return);
        }
        QTRY_COMPARE(m_server.writes.size(), 1);
        QFETCH(QString, saved);
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[0].body).array().first()["client"].toString(), saved);
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void oneBlockOfTimeIsAssignedWithoutARule() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("list?.count > 1").toBool());
        evaluate("assignDialog.get().show(Object.assign({}, view.log[1], { once: true, newClient: 'Globex' }))");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/blocks");
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[0].body).array().first()["from"].toString(), "2026-01-05T09:00:00Z");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void timeWithoutATitleCanBeAssigned() {
        QCOMPARE(evaluate("Rules.keywords({ app: 'spotify', bundleId: 'spotify', detail: '' })[0]").toString(), "spotify");
    }

    void timeThatHasAClientAsksBeforeItMoves() {
        evaluate("Rules.assignClient({ app: 'foot', detail: 'globex api', client: 'Globex', seconds: 60 }, 'Acme')");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        QVERIFY(m_server.writes.isEmpty());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void aRowAssignedByHandStaysAnExactTime() {
        evaluate("Rules.assignClient({ app: 'foot', detail: 'x', client: 'Globex', assigned: true, from: '2026-01-05T09:00:00Z', to: '2026-01-05T09:10:00Z' }, 'Acme')");
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/blocks");
        QVERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void oneKeyCorrectsAWrongClientForThatTimeOnly() {
        openLog();
        selectInLog("row.client === 'Globex'");
        press(Qt::Key_0);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/blocks");
        const QJsonArray blocks = QJsonDocument::fromJson(m_server.writes[0].body).array();
        QCOMPARE(blocks.size(), 1);
        QCOMPARE(blocks[0]["client"].toString(), "Internal");
        QCOMPARE(blocks[0]["from"].toString(), "2026-01-05T09:00:00Z");
        QCOMPARE(blocks[0]["to"].toString(), "2026-01-05T09:10:00Z");
        QTRY_VERIFY(evaluate("toast.message").toString().endsWith("is not client work"));
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        selectInLog("row.client === 'Globex'");
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("assignDialog.get().opened && assignDialog.get().once").toBool());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
        press(Qt::Key_A);
        QVERIFY(evaluate("view.bar.always").toBool());
        press(Qt::Key_Escape);
        QVERIFY(evaluate("!view.bar.always && !!item").toBool());
        evaluate("Session.date = Session.today");
        QCOMPARE(m_server.writes.size(), 2);
    }

    void aLongEffectNeverCutsTheWordsOfARule() {
        m_server.takenWord = "a rather long name of a branch in some project";
        evaluate("assignDialog.get().show({ app: 'foot', bundleId: 'foot', detail: 'a rather long name of a branch in some project', newClient: 'Globex' })");
        const QString option = "(() => { const find = item => { if (item.effect !== undefined && item.text.includes('rather long')) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(assignDialog.get().contentItem) })()";
        QTRY_VERIFY(evaluate(option + "?.effect.includes('from Acme')").toBool());
        QTest::qWait(60);
        QVERIFY(evaluate("(() => { const walk = item => (item.truncated !== true) && [...item.children].every(walk); return walk(" + option + ") })()").toBool());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
        m_server.takenWord = "notes";
    }

    void everyClientBarHasTheSameScale() {
        evaluate("Session.date = Session.today");
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        QTRY_VERIFY(evaluate("!!view?.report").toBool());
        QTest::qWait(60);
        QCOMPARE(evaluate("(() => { const found = []; const walk = item => { if (!item.visible) return; if (item.value !== undefined && item.fill !== undefined) found.push(item.value.toFixed(3)); for (const child of item.children) walk(child) }; walk(view); return found })()").toStringList().mid(0, 2), QStringList({"0.500", "0.500"}));
    }

    void aClientButtonFillsTheField() {
        evaluate("assignDialog.get().show({ app: 'foot', detail: 'notes' })");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        press(Qt::Key_Tab);
        press(Qt::Key_Space);
        QTRY_COMPARE(evaluate("assignDialog.get().clientName()").toString(), "Globex");
        QTest::qWait(300);
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void notClientWorkIsNeverShownAsAClient() {
        m_server.rules << QJsonObject{{"id", 9}, {"client", "Internal"}, {"keyword", "music"}};
        serverChanged();
        QTRY_VERIFY(evaluate("Session.clientRules.some(rule => rule.client === 'Internal')").toBool());
        QVERIFY(!evaluate("Session.clients.includes('Internal')").toBool());
        evaluate("assignDialog.get().edit(Session.clientRules.find(rule => rule.client === 'Internal'))");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        QCOMPARE(evaluate("assignDialog.get().clientName()").toString(), "Internal");
        QVERIFY(!evaluate("assignDialog.get().isNewClient").toBool());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
        m_server.rules.removeLast();
        serverChanged();
    }

    void aKeyNeverClaimsAWholeApp() {
        evaluate("Rules.assignClient({ app: 'Zotero', bundleId: 'Zotero', detail: '', seconds: 60 }, 'Globex')");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        QVERIFY(m_server.writes.isEmpty());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void aFailedSaveKeepsTheDialogOpen() {
        evaluate("assignDialog.get().show({ app: 'foot', detail: 'notes', newClient: 'Globex' })");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        QTest::qWait(100);
        m_server.broken = true;
        press(Qt::Key_Return);
        QTest::qWait(200);
        QVERIFY(evaluate("assignDialog.get().opened && !assignDialog.get().saving && assignDialog.get().clientName() === 'Globex'").toBool());
        m_server.broken = false;
        press(Qt::Key_Return);
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
        QCOMPARE(m_server.writes.size(), 1);
    }

    void aClientKeepsItsColor() {
        evaluate("Settings.clientOrder = ['Zeta', 'Globex']");
        const QString color = evaluate("String(Session.clientColor('Globex'))").toString();
        evaluate("Settings.clientOrder = ['Zeta', 'Globex', 'Beta']");
        QCOMPARE(evaluate("String(Session.clientColor('Globex'))").toString(), color);
        evaluate("Settings.clientOrder = []");
    }

    void aSelectedRowGetsAnExactTimeWithOneKey() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("list?.count > 1").toBool());
        evaluate("list.select(1)");
        press(Qt::Key_X);
        QCOMPARE(evaluate("list.marks.items.length").toInt(), 1);
        press(Qt::Key_Escape);
        QCOMPARE(evaluate("list.marks.items.length").toInt(), 0);
        press(Qt::Key_X);
        press(Qt::Key_0);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/blocks");
        QVERIFY(m_server.writes[0].body.contains("Internal"));
        QTRY_COMPARE(evaluate("list.marks.items.length").toInt(), 0);
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
    }

    void changingARowNeverPicksTheWholeApp() {
        evaluate("assignDialog.get().show({ app: 'foot', bundleId: 'foot', detail: 'globex api / routes.go', keyword: 'globex', client: 'Globex', ruleId: 1 })");
        QTRY_VERIFY(evaluate("assignDialog.get().opened && Object.keys(assignDialog.get().preview).length > 0").toBool());
        QCOMPARE(evaluate("assignDialog.get().keyword").toString(), "globex");
        QVERIFY(evaluate("assignDialog.get().choices.some(choice => choice.keyword === 'foot')").toBool());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void theReservedNameIsAlwaysNotClientWork() {
        QCOMPARE(evaluate("[' not CLIENT work', 'internal', 'glObex'].map(Session.clientNamed).join()").toString(), "Internal,Internal,Globex");
    }

    void anArchivedClientHasNoKey() {
        QVERIFY(evaluate("Session.quickClients.includes('Globex')").toBool());
        QVERIFY(evaluate("Session.activeClients.includes('Globex') && Billing.profileOf('Nobody').archived === false").toBool());
    }

    void aProjectGoesWithTheClientItCameWith() {
        const auto project = [this](const char *dialog) {
            return evaluate(QString("(() => { const find = item => { if (item.selectionStart !== undefined && item.Accessible.name === 'Project') return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(%1.get().contentItem).text })()").arg(dialog)).toString();
        };
        evaluate("assignDialog.get().show({ app: 'foot', bundleId: 'foot', detail: 'x y z', newClient: 'Globex', newProject: 'Shop' })");
        QTest::qWait(60);
        QCOMPARE(project("assignDialog"), "Shop");
        fill("assignDialog", "Client", "Acme");
        QCOMPARE(project("assignDialog"), "");
        fill("assignDialog", "Project", "Site");
        fill("assignDialog", "Client", "Acme Inc");
        QCOMPARE(project("assignDialog"), "Site");
        evaluate("assignDialog.get().close(); breakDialog.get().show({ breakId: 5, from: '2026-01-05T09:10:00Z', to: '2026-01-05T09:20:00Z', client: 'Globex', project: 'Shop' })");
        QTest::qWait(60);
        QCOMPARE(project("breakDialog"), "Shop");
        fill("breakDialog", "Client", "Acme");
        QCOMPARE(project("breakDialog"), "");
        evaluate("breakDialog.get().close()");
        QTRY_VERIFY(!evaluate("breakDialog.visible || assignDialog.visible").toBool());
    }

    void aChangedRuleWaitsForItsOwnFigures() {
        evaluate("assignDialog.get().edit({ id: 1, client: 'Globex', keyword: 'globex', app: 'slack' })");
        QTRY_VERIFY(evaluate("assignDialog.get().opened && Object.keys(assignDialog.get().preview).length === 1").toBool());
        evaluate("(() => { const find = item => { if (item.placeholderText === 'firefox or github.com') return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; find(assignDialog.get().contentItem).forceActiveFocus() })()");
        press(Qt::Key_A, Qt::ControlModifier);
        press(Qt::Key_Backspace);
        press(Qt::Key_Return);
        QTest::qWait(150);
        QVERIFY(m_server.writes.isEmpty());
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QVERIFY(QJsonDocument::fromJson(m_server.writes[0].body)["app"].isNull());
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }
};

std::unique_ptr<QObject> rulesTests() { return std::make_unique<RulesTests>(); }

#include "rules_tests.moc"
