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
        QCOMPARE(m_server.writes[0].path, "/api/clients/rules?dayStartHour=4");
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[0].body).array().first()["keyword"].toString(), "Q3 plan");
        settle();
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(m_server.writes[1].path, "/api/clients/rules/2");
    }

    /** The server offers a rule after the third day by hand. It is never asked by an undo or by a key that gave nothing. */
    void aRuleIsOfferedAfterTheThirdDayByHand() {
        const QJsonObject rule{{"client", "Globex"}, {"project", QJsonValue()}, {"keyword", "Studio Northwind"}, {"app", QJsonValue()}, {"scope", QJsonValue()}};
        const auto give = [this] {
            openReview();
            press(Qt::Key_1);
            QTRY_COMPARE(m_server.offersAsked.size(), 1);
            settle();
        };
        const auto takeBack = [this] {
            press(Qt::Key_Z, Qt::ControlModifier);
            QTRY_COMPARE(evaluate("Api.writes").toInt(), 0);
            settle();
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
    }

    void aTypedTextShowsTheRuleThatWins() {
        m_server.ruleTest = {{"as", "folder"}, {"client", "Globex"}, {"project", QJsonValue()}, {"reason", QJsonObject{{"kind", "rule"}, {"keyword", "globex"}, {"ruleId", 1}}}, {"why", "It is the longest match."}, {"choices", QJsonArray()},
            {"others", QJsonArray{QJsonObject{{"client", "Acme"}, {"project", QJsonValue()}, {"keyword", "api"}, {"ruleId", 3}}}}};
        m_server.rules[0] = QJsonObject{{"id", 1}, {"client", "Globex"}, {"keyword", "globex"}, {"seconds", 0}, {"lastMatch", QJsonValue()}, {"stale", true},
            {"tie", QJsonObject{{"seconds", 600}, {"rules", QJsonArray{QJsonObject{{"client", "Acme"}, {"project", QJsonValue()}, {"keyword", "api"}, {"scope", QJsonValue()}}}}}}};
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "rules"));
        evaluate("Api.changed()");
        QTRY_VERIFY(!shownTexts().filter("No match in 90 days").isEmpty());
        QVERIFY(shownTexts().contains(QString::fromUtf8("10m stays unassigned, “api” for Acme matches too")));
        fillIn("view", "Test a title, folder or address", "~/globex");
        QTRY_VERIFY(shownTexts().contains(QString::fromUtf8("It is the longest match. Also matches: “api” for Acme.")));
        QVERIFY(shownTexts().contains("Read as a folder") && shownTexts().contains("Edit rule"));
        QCOMPARE(m_server.ruleTexts, QStringList("~/globex"));
        press(Qt::Key_A, Qt::ControlModifier);
        press(Qt::Key_Backspace);
        QTRY_VERIFY(!shownTexts().contains("Read as a folder"));
        QCOMPARE(m_server.ruleTexts.size(), 1);
        m_server.rules[0] = QJsonObject{{"id", 1}, {"client", "Globex"}, {"keyword", "globex"}};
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
    }

    void aRuleWithoutFiguresOpensTheDialog() {
        openReview();
        evaluate("view.bar.always = true; view.bar.rule = null");
        press(Qt::Key_1);
        QTRY_VERIFY(evaluate("assignDialog.get().opened && !assignDialog.get().once").toBool());
        QVERIFY(m_server.writes.isEmpty());
    }

    void severalRulesShowTheirFiguresBeforeTheyAreSaved() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 0").toBool());
        evaluate("list.select(0); list.marks.toggle(item)");
        press(Qt::Key_1);
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
        QVERIFY(m_server.writes.isEmpty());
        QCOMPARE(evaluate("chooser.get().options[0].detail").toString(), "50m on 31 days");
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
    }

    /** The time stays with its client, but its project would change. */
    void aRuleThatChangesTheProjectOfAClientAsksFirst() {
        m_server.rules << QJsonObject{{"id", 12}, {"client", "Globex"}, {"project", "Shop"}, {"keyword", "shop"}};
        m_server.takenWord = "Q3 plan";
        m_server.takenFrom = "Globex";
        serverChanged();
        openReview();
        QTRY_COMPARE(evaluate("view.bar.rule?.movedFrom.join() ?? ''").toString(), "Globex");
        press(Qt::Key_A);
        press(Qt::Key_1);
        QTRY_VERIFY(evaluate("assignDialog.visible").toBool());
        QVERIFY(m_server.writes.isEmpty());
        QCOMPARE(evaluate("['Globex', 'Acme'].map(client => Rules.canMoveProjects(client, '', { movedFrom: ['Globex'] })).join()").toString(), "true,false");
        QTRY_VERIFY(evaluate("Object.keys(assignDialog.get().preview).length > 0").toBool());
        QCOMPARE(evaluate("(dialog => dialog.changesProject(dialog.choice, { seconds: 2400, movedSeconds: 0 }))(assignDialog.get())").toString(), "20m changes its project");
    }

    void aConflictShowsEachClientOnce() {
        for (const char *client : {"Acme", "Hooli", "Umbrella"})
            m_server.rules << QJsonObject{{"id", m_server.rules.size() + 1}, {"client", client}, {"keyword", client}};
        m_server.newItem = R"({"app":"zed","bundleId":"zed","domain":null,"detail":"hooli umbrella","category":"Code","seconds":9000,"choices":[{"client":"Hooli","project":null,"keyword":"hooli"},{"client":"Umbrella","project":null,"keyword":"umbrella"}]},)";
        serverChanged();
        openReview();
        QTRY_COMPARE(evaluate("view.bar.choices.length").toInt(), 2);
        settle();
        const QStringList names = evaluate("(() => { const found = []; const walk = item => { if (!item.visible) return; if (item.iconSpace !== undefined) found.push(item.text.split(' ')[0]); for (const child of item.children) walk(child) }; walk(view.bar); return found })()").toStringList();
        QCOMPARE(names.count("Hooli") + names.count("Umbrella"), 2);
    }

    void aMovedClientKeepsItsColor() {
        for (const char *client : {"Acme", "Hooli"})
            m_server.rules << QJsonObject{{"id", m_server.rules.size() + 1}, {"client", client}, {"keyword", client}};
        serverChanged();
        evaluate("Settings.clientOrder = ['Globex', 'Acme', 'Hooli']");
        const auto state = [this] { return evaluate("Session.quickClients.join() + ' ' + ['Globex', 'Acme', 'Hooli'].map(name => Theme.clients.findIndex(color => String(color) === String(Session.clientColor(name)))).join()").toString(); };
        QTRY_COMPARE(state(), "Globex,Acme,Hooli 0,1,2");
        evaluate("Session.giveKey('Hooli', 1)");
        QCOMPARE(state(), "Hooli,Globex,Acme 0,1,2");
        evaluate("Session.giveKey('Globex', 3)");
        QCOMPARE(state(), "Hooli,Acme,Globex 0,1,2");
        QCOMPARE(evaluate("Session.inOrder(['Globex', '', 'Internal', 'Hooli', 'Acme']).join()").toString(), "Hooli,Acme,Globex,Internal,");
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(state(), "Hooli,Globex,Acme 0,1,2");
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(state(), "Globex,Acme,Hooli 0,1,2");
        QCOMPARE(evaluate("Settings.keyOrder.length").toInt(), 0);
    }

    void theReasonSaysWhereTheWordsAre() {
        QCOMPARE(evaluate("[{ detail: 'design - Acme' }, { detail: 'acmeshop', folder: 'acme-shop' }, { detail: 'Checkout', domain: 'acme.example' }, { detail: 'Checkout', domain: 'pages.example' }].map(item => Rules.placeOfWords(item, 'acme')).join('|')").toString(), " in the title| in the folder| in the address|");
        QCOMPARE(evaluate("Rules.placeOfWords({ detail: 'Release (v1.2)' }, '(v1.2)')").toString(), " in the title");
    }

    void aCategoryChangeIsUndoneToTheEarlierCategory() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 1").toBool());
        evaluate("list.select(1)");
        QTRY_COMPARE(evaluate("item?.detail").toString(), "notes");
        evaluate("Apps.assignCategory(item, 'Other')");
        QTRY_COMPARE(m_server.writes.size(), 1);
        settle();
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
        settle();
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
        settle();
        QVERIFY(evaluate("(() => { const walk = item => (item.truncated !== true) && [...item.children].every(walk); return walk(" + option + ") })()").toBool());
    }

    void everyClientBarHasTheSameScale() {
        evaluate("Session.date = Session.today");
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        QTRY_VERIFY(evaluate("!!view?.report").toBool());
        settle();
        QCOMPARE(evaluate("(() => { const found = []; const walk = item => { if (!item.visible) return; if (item.value !== undefined && item.fill !== undefined) found.push(item.value.toFixed(3)); for (const child of item.children) walk(child) }; walk(view); return found })()").toStringList().mid(0, 2), QStringList({"0.500", "0.500"}));
    }

    void aClientButtonFillsTheField() {
        evaluate("assignDialog.get().show({ app: 'foot', detail: 'notes' })");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        press(Qt::Key_Tab);
        press(Qt::Key_Space);
        QTRY_COMPARE(evaluate("assignDialog.get().clientName()").toString(), "Globex");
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
    }

    void aKeyNeverClaimsAWholeApp() {
        evaluate("Rules.assignClient({ app: 'Zotero', bundleId: 'Zotero', detail: '', seconds: 60 }, 'Globex')");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        QVERIFY(m_server.writes.isEmpty());
    }

    void neverClientWorkIsOneRuleAfterItsEffect() {
        m_server.takenWord = "foot";
        openReview();
        press(Qt::Key_S);
        QCOMPARE(evaluate("item.detail").toString(), "notes");
        const QString never = evaluate("Rules.neverText(item)").toString() + QString::fromUtf8("…");
        QVERIFY(rowMenu().contains(never));
        pressInRowMenu(never.toUtf8());
        QTRY_VERIFY(evaluate("assignDialog.get().opened && Object.keys(assignDialog.get().preview).length > 0").toBool());
        QCOMPARE(evaluate("assignDialog.get().effect(assignDialog.get().choice)").toString(), "50m on 31 days, 30m from Acme");
        QVERIFY(m_server.writes.isEmpty());
        settle();
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonArray sent = QJsonDocument::fromJson(m_server.writes[0].body).array();
        QCOMPARE(m_server.writes[0].path, "/api/clients/rules?dayStartHour=4");
        QCOMPARE(sent, (QJsonArray{QJsonObject{{"client", "Internal"}, {"project", QJsonValue()}, {"keyword", "foot"}, {"app", "foot"}, {"scope", "never"}}}));
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
        QVERIFY(evaluate("toast.message").toString().startsWith(QString::fromUtf8("“foot” is never client work")));
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(m_server.writes[1].method + m_server.writes[1].path, "DELETE/api/clients/rules/2");
    }

    void aWebsiteIsNeverClientWorkByItsAddress() {
        evaluate("Rules.askNever({ app: 'Brave', bundleId: 'brave-browser', domain: 'youtube.com', detail: 'Talk', seconds: 60 })");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        QCOMPARE(evaluate("(rule => [rule.client, rule.keyword, rule.app, rule.scope].join())(assignDialog.get().rule(assignDialog.get().choice))").toString(), "Internal,youtube.com,youtube.com,never");
    }

    void theWholeAppWithNotClientWorkIsNoNeverRule() {
        evaluate("assignDialog.get().show({ app: 'Chat', bundleId: 'com.example.Chat', detail: 'notes', newClient: 'Internal', choice: { keyword: 'Chat', scope: null } })");
        QTRY_VERIFY(evaluate("assignDialog.get().opened && Object.keys(assignDialog.get().preview).length > 0").toBool());
        const QStringList options = evaluate("(() => { const found = []; const walk = item => { if (item.effect !== undefined && item.visible) found.push(item.text); for (const child of item.children) walk(child) }; walk(assignDialog.get().contentItem); return found })()").toStringList();
        QCOMPARE(options.filter("Chat"), (QStringList{"Time in Chat without a more exact rule", "Chat is never client work"}));
        settle();
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonObject wholeApp{{"client", "Internal"}, {"project", QJsonValue()}, {"keyword", "Chat"}, {"app", "com.example.Chat"}, {"scope", QJsonValue()}};
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[0].body).array(), QJsonArray{wholeApp});
    }

    void aNeverRuleOverAWholeAppRuleIsUndoneExactly() {
        const QJsonObject wholeApp{{"client", "Internal"}, {"project", QJsonValue()}, {"keyword", "foot"}, {"app", "foot"}};
        QJsonObject saved = wholeApp;
        saved["id"] = 9;
        m_server.rules << saved;
        serverChanged();
        QTRY_VERIFY(evaluate("Session.clientRules.some(rule => rule.id === 9)").toBool());
        evaluate("Rules.askNever({ app: 'foot', bundleId: 'foot', detail: 'notes', seconds: 60 })");
        QTRY_VERIFY(evaluate("assignDialog.get().opened && Object.keys(assignDialog.get().preview).length > 0").toBool());
        settle();
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QJsonObject back = wholeApp;
        back["scope"] = QJsonValue();
        QCOMPARE(m_server.writes[1].method, "POST");
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[1].body).array(), QJsonArray{back});
    }

    void aNeverRuleForAnotherClientIsAWholeAppRule() {
        m_server.rules << QJsonObject{{"id", 9}, {"client", "Internal"}, {"project", QJsonValue()}, {"keyword", "foot"}, {"app", "foot"}, {"scope", "never"}};
        serverChanged();
        QTRY_VERIFY(evaluate("Session.clientRules.some(rule => rule.id === 9)").toBool());
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "rules"));
        QTRY_VERIFY(shownTexts().contains(QString::fromUtf8("“foot is never client work”")));
        evaluate("Session.ruleOpened(Session.clientRules.find(rule => rule.id === 9))");
        QTRY_VERIFY(evaluate("assignDialog.get().opened && Object.keys(assignDialog.get().preview).length > 0").toBool());
        QCOMPARE(evaluate("assignDialog.get().choice.scope").toString(), "never");
        evaluate("(() => { const find = item => { if (item.pick && item.fill) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; find(assignDialog.get().contentItem).pick('Globex') })()");
        QTRY_COMPARE(evaluate("(rule => [rule.client, rule.keyword, rule.app, rule.scope].join())(assignDialog.get().rule(assignDialog.get().choice))").toString(), "Globex,foot,foot,");
    }

    void openDaysOfAWeekGetExactTimeWithOneUndo() {
        const auto row = [](const char *day, const char *from, const char *to, const char *detail, const QJsonObject &fields = {}) {
            QJsonObject row{{"time", from}, {"from", QString("%1T%2:00Z").arg(day, from)}, {"to", QString("%1T%2:00Z").arg(day, to)}, {"away", false}, {"app", "foot"}, {"bundleId", "foot"}, {"domain", QJsonValue()}, {"detail", detail},
                {"category", "Code"}, {"client", QJsonValue()}, {"assigned", false}, {"seconds", 600}};
            for (auto field = fields.constBegin(); field != fields.constEnd(); ++field)
                row[field.key()] = field.value();
            return row;
        };
        m_server.logs = {{"2026-01-05", {row("2026-01-05", "07:40", "07:50", "notes")}},
            {"2026-01-06", {row("2026-01-06", "08:00", "08:10", "notes"), row("2026-01-06", "09:00", "09:10", "notes", {{"client", "Globex"}}), row("2026-01-06", "10:00", "10:10", "other"), row("2026-01-06", "11:00", "11:10", "notes", {{"category", "Other"}})}},
            {"2026-01-07", {row("2026-01-07", "08:00", "08:10", "notes", {{"folder", "acme-shop"}}), row("2026-01-07", "09:00", "09:00", "notes", {{"point", true}, {"seconds", 0}})}},
            {"2026-01-08", {row("2026-01-08", "08:00", "08:10", "notes", {{"threadId", "thread-7"}})}},
            {"2026-01-09", {row("2026-01-09", "08:00", "08:10", "notes")}}, {"2026-01-10", {}}, {"2026-01-11", {}}};
        openReview();
        evaluate("Session.date = '2026-01-05'");
        settle();
        QTRY_VERIFY(evaluate("view.queue.some(entry => entry.detail === 'notes')").toBool());
        evaluate("view.shown = Rules.itemKey(view.queue.find(entry => entry.detail === 'notes'))");
        settle();
        m_server.reads.clear();
        press(Qt::Key_A);
        settle();
        QVERIFY(m_server.reads.filter("/api/clients/log").isEmpty());
        press(Qt::Key_A);
        QVERIFY(evaluate("view.bar.isWeek").toBool());
        press(Qt::Key_1);
        QVERIFY(m_server.writes.isEmpty());
        settle();
        QTRY_COMPARE(evaluate("view.bar.weekText").toString(), QString::fromUtf8("Mon, Tue, Fri  ·  40m"));
        QCOMPARE(m_server.reads.filter("/api/clients/log").size(), 7);
        press(Qt::Key_1);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QStringList sent;
        for (const QJsonValue &block : QJsonDocument::fromJson(m_server.writes[0].body).array())
            sent << block["client"].toString() + ' ' + block["from"].toString() + ' ' + block["to"].toString();
        QCOMPARE(m_server.writes[0].path, "/api/clients/blocks");
        QCOMPARE(sent, (QStringList{"Globex 2026-01-05T07:40:00Z 2026-01-05T07:50:00Z", "Globex 2026-01-06T08:00:00Z 2026-01-06T08:10:00Z", "Globex 2026-01-06T11:00:00Z 2026-01-06T11:10:00Z", "Globex 2026-01-09T08:00:00Z 2026-01-09T08:10:00Z"}));
        QVERIFY(evaluate("toast.message").toString().endsWith(QString::fromUtf8("on Mon, Tue, Fri counts for Globex")));
        QCOMPARE(evaluate("Given.onReport({ clients: [], unmatched: [{ app: 'foot', bundleId: 'foot', domain: null, detail: 'notes', category: 'Code', seconds: 600 }], unmatchedSeconds: 600 }, '2026-01-05', -1).unmatchedSeconds").toInt(), 0);
        settle();
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        verifyCleared(4);
    }

    void aFailedSaveKeepsTheDialogOpen() {
        evaluate("assignDialog.get().show({ app: 'foot', detail: 'notes', newClient: 'Globex' })");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        settle();
        m_server.broken = true;
        press(Qt::Key_Return);
        settle();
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
        settle();
        QCOMPARE(project("assignDialog"), "Shop");
        fill("assignDialog", "Client", "Acme");
        QCOMPARE(project("assignDialog"), "");
        fill("assignDialog", "Project", "Site");
        fill("assignDialog", "Client", "Acme Inc");
        QCOMPARE(project("assignDialog"), "Site");
        evaluate("assignDialog.get().close(); breakDialog.get().show({ breakId: 5, from: '2026-01-05T09:10:00Z', to: '2026-01-05T09:20:00Z', client: 'Globex', project: 'Shop' })");
        settle();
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
        settle();
        QVERIFY(m_server.writes.isEmpty());
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QVERIFY(QJsonDocument::fromJson(m_server.writes[0].body)["app"].isNull());
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }
};

std::unique_ptr<QObject> rulesTests() { return std::make_unique<RulesTests>(); }

#include "rules_tests.moc"
