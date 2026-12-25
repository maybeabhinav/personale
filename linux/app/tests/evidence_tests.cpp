#include "app_test.h"

/** What can name a client: a project, a thread, two rules, one action, and a range that others share. */
class EvidenceTests : public AppTest {
    Q_OBJECT

    static QJsonObject row(const char *from, const char *to, const char *detail, int seconds, const QJsonObject &evidence) {
        QJsonObject row{{"time", QString(from) + ":00"}, {"from", QString("2026-01-05T%1:00Z").arg(from)}, {"to", QString("2026-01-05T%1:00Z").arg(to)}, {"assigned", false}, {"away", false},
            {"app", "T3 Code"}, {"bundleId", "t3code"}, {"domain", QJsonValue()}, {"detail", detail}, {"category", "Code"}, {"client", QJsonValue()}, {"seconds", seconds}};
        for (auto field = evidence.constBegin(); field != evidence.constEnd(); ++field)
            row[field.key()] = field.value();
        return row;
    }

    static QJsonObject thread(bool isShared) {
        return {{"place", QJsonObject{{"name", "website"}, {"shared", isShared}}}, {"threadId", "thread-7"}};
    }

    /** One item of 20 minutes that is in the report and in the log. */
    void addItem(const QJsonObject &evidence) {
        const QJsonObject item = row("10:00", "10:20", "website / Fix cart", 1200, evidence);
        m_server.addedTime << item;
        m_server.newItem = QJsonDocument(item).toJson(QJsonDocument::Compact) + ",";
        evaluate("Api.changed()");
        settle();
    }

    void openItem() {
        openReview();
        QTRY_VERIFY(evaluate("view.queue.some(entry => entry.app === 'T3 Code')").toBool());
        evaluate("view.shown = Rules.itemKey(view.queue.find(entry => entry.app === 'T3 Code'))");
        settle();
    }

    void show(const QJsonObject &item) {
        evaluate(QString("assignDialog.get().show(%1)").arg(QString::fromUtf8(QJsonDocument(item).toJson(QJsonDocument::Compact))));
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
    }

    void closeDialog() {
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    QStringList dialogTexts() {
        return evaluate("(() => { const found = []; const walk = item => { if (!item.visible) return; if (typeof item.text === 'string') found.push(item.text); if (typeof item.effect === 'string') found.push(item.effect); for (const child of item.children) walk(child) }; walk(assignDialog.get().contentItem); return found })()").toStringList();
    }

    QJsonValue lastBody() const { return QJsonDocument::fromJson(m_server.writes.last().body)[0]; }

    /** Three pauses in work for one client, one between two clients. The log has them as time away. */
    void addPauses() {
        const auto side = [](const char *client) { return QJsonObject{{"app", "zed"}, {"detail", "cart.ts"}, {"client", client}, {"project", QJsonValue()}}; };
        const char *after[] = {"Globex", "Globex", "Globex", "Acme"};
        for (int at = 0; at < 4; ++at) {
            const QString from = QString("2026-01-05T1%1:00:00Z").arg(at), to = QString("2026-01-05T1%1:05:00Z").arg(at);
            QJsonObject away{{"time", from.mid(11, 8)}, {"from", from}, {"to", to}, {"away", true}, {"client", QJsonValue()}, {"breakId", 70 + at}, {"seconds", 300}};
            m_server.addedTime << away;
            m_server.pauses << QJsonObject{{"id", 70 + at}, {"from", from}, {"to", to}, {"seconds", 300}, {"client", at < 3 ? QJsonValue("Globex") : QJsonValue()}, {"project", at == 1 ? QJsonValue("Shop") : QJsonValue()}, {"before", side("Globex")}, {"after", side(after[at])}};
        }
        evaluate("Api.changed()");
        settle();
    }

    QJsonArray sentAnswers(int write) const { return QJsonDocument::fromJson(m_server.writes[write].body).array(); }

private slots:
    /** The longest part is between two visits for Globex, and the other part follows one for Acme. */
    void aNeighbourNeverGetsTheTimeWithEnter() {
        const QJsonObject item = row("10:00", "10:20", "website / Fix cart", 1200, thread(false));
        const QJsonObject globex{{"client", "Globex"}}, acme{{"client", "Acme"}};
        m_server.addedTime = {row("09:50", "10:00", "api", 600, globex), item, row("10:20", "10:30", "api", 600, globex), row("10:50", "11:00", "call", 600, acme),
            row("11:00", "11:10", "website / Fix cart", 600, thread(false))};
        QJsonObject open = item;
        open["seconds"] = 1800;
        m_server.newItem = QJsonDocument(open).toJson(QJsonDocument::Compact) + ",";
        for (const char *page : {"today", "activity", "review"}) {
            const bool isReview = page == QByteArray("review");
            QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page));
            evaluate("Session.date = '2026-01-05'; Api.changed()");
            QTRY_VERIFY(evaluate("!view.isBlank && Api.writes === 0").toBool());
            settle();
            if (isReview)
                evaluate("view.shown = Rules.itemKey(view.queue.find(entry => entry.app === 'T3 Code'))");
            else if (page == QByteArray("activity"))
                evaluate("list.select(view.log.findIndex(row => row.from === '2026-01-05T10:00:00Z'))");
            else
                press(Qt::Key_J);
            QTRY_COMPARE(evaluate("item?.app ?? ''").toString(), "T3 Code");
            settle();
            QVERIFY2(evaluate("view.bar.suggested === null").toBool(), page);
            QVERIFY2(!shownTexts().filter("ext to Globex").isEmpty(), page);
            for (const bool always : {false, true}) {
                if (always) {
                    press(Qt::Key_A);
                    QTRY_VERIFY(evaluate("view.bar.always && !!view.bar.rule").toBool());
                    settle();
                    const QStringList caps = evaluate("(() => { const found = []; const walk = item => { if (!item.visible) return; if (typeof item.text === 'string' && !item.children.some(child => child.visible && child.text === item.text)) found.push(item.text); for (const child of item.children) walk(child) }; walk(view.bar); return found })()").toStringList();
                    QCOMPARE(caps.count("A"), 1);
                    QVERIFY2(caps.filter(QString::fromUtf8("Always…")).isEmpty(), page);
                }
                press(Qt::Key_Return);
                QTRY_VERIFY(evaluate("assignDialog.visible").toBool());
                settle();
                QCOMPARE(m_server.writes.size(), 0);
                closeDialog();
            }
        }
    }

    /** "Before and after" shows the same rows, so a client behind another row is not next to it. */
    void onlyTheRowDirectlyBesideAnItemIsNextToIt() {
        const auto near = [this](const char *between) {
            return evaluate(QString("Entries.nearTo({ from: '2026-01-05T10:00:00Z', to: '2026-01-05T10:20:00Z' }, [{ app: 'a', client: 'Globex', from: '2026-01-05T09:40:00Z', to: '2026-01-05T09:50:00Z', seconds: 600 }, { app: 'b', client: null, away: %1, from: '2026-01-05T09:50:00Z', to: '2026-01-05T10:00:00Z', seconds: 600 }])").arg(between)).toString();
        };
        QCOMPARE(near("false"), "");
        QCOMPARE(near("true"), "next to Globex");
    }

    void aProjectShowsItsFiguresBeforeItIsGivenToAClient() {
        m_server.projectFigures = {{"seconds", 5400}, {"days", 4}};
        addItem(thread(false));
        openItem();
        QTRY_COMPARE(evaluate("view.bar.rule?.keyword ?? ''").toString(), "website");
        press(Qt::Key_A);
        settle();
        QVERIFY(shownTexts().contains(QString::fromUtf8("Always, everything in project “website”")) && shownTexts().contains("1h 30m on 4 days"));
        press(Qt::Key_A);
        QCOMPARE(evaluate("view.bar.rule.keyword").toString(), "thread-7");
        settle();
        QVERIFY(shownTexts().contains("Always, this thread"));
        press(Qt::Key_A);
        if (evaluate("view.bar.hasWeek").toBool()) {
            QVERIFY(evaluate("view.bar.isWeek").toBool());
            press(Qt::Key_A);
        }
        QVERIFY(!evaluate("view.bar.always").toBool());
        press(Qt::Key_A);
        QVERIFY(m_server.writes.isEmpty());
        press(Qt::Key_0);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/rules?dayStartHour=4");
        QCOMPARE(lastBody()["client"].toString() + "/" + lastBody()["scope"].toString() + "/" + lastBody()["keyword"].toString(), "Internal/project/website");
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(m_server.writes[1].method + m_server.writes[1].path, "DELETE/api/clients/rules/2");
    }

    void aProjectThatTakesTimeSaysFromWhomAndAsks() {
        m_server.projectFigures = {{"movedSeconds", 1200}, {"movedFrom", QJsonArray{"Acme"}}};
        addItem(thread(false));
        openItem();
        QTRY_COMPARE(evaluate("view.bar.rules.length").toInt(), 2);
        QCOMPARE(evaluate("view.bar.rule.keyword").toString(), "thread-7");
        evaluate("view.bar.chooseRule(view.bar.rules[0])");
        press(Qt::Key_1);
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        QTRY_VERIFY(!dialogTexts().filter("20m from Acme").isEmpty());
        QCOMPARE(evaluate("assignDialog.get().choice.scope").toString(), "project");
        QVERIFY(m_server.writes.isEmpty());
    }

    void aSharedProjectCannotBeGivenAndSaysWhy() {
        m_server.projectFigures = {{"shared", QJsonObject{{"why", "clients"}, {"clients", QJsonArray{"Acme", "Globex"}}}}};
        const QString why = "Shared: Acme and Globex worked here. The thread decides.";
        addItem(thread(true));
        openItem();
        QTRY_COMPARE(evaluate("view.bar.rule?.keyword ?? ''").toString(), "thread-7");
        QCOMPARE(evaluate("view.bar.rules.length").toInt(), 1);
        settle();
        QVERIFY(!shownTexts().filter(why).isEmpty());

        QJsonObject item = row("10:00", "10:20", "website / Fix cart", 1200, thread(true));
        item["once"] = false;
        item["newClient"] = "Globex";
        show(item);
        QTRY_VERIFY(dialogTexts().contains(why));
        QCOMPARE(evaluate("assignDialog.get().choice.scope").toString(), "thread");
        evaluate("assignDialog.get().choice = assignDialog.get().choices[0]; assignDialog.get().save()");
        QVERIFY(dialogTexts().contains(why) && m_server.writes.isEmpty());
        evaluate("assignDialog.get().choice = assignDialog.get().choices[1]; assignDialog.get().save()");
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(lastBody()["scope"].toString() + "/" + lastBody()["keyword"].toString(), "thread/thread-7");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
        QCOMPARE(evaluate("toast.message").toString().section(" counts", 0, 0), "This thread");
    }

    /** The words of the project are a rule of Globex, so a rule for the whole project cannot be saved for another client. */
    void aRuleThatTheServerWouldRefuseIsNotOffered() {
        m_server.projectFigures = {{"conflict", QJsonObject{{"client", "Globex"}, {"project", QJsonValue()}, {"keyword", "website"}, {"ruleId", 1}}}};
        const QString why = QString::fromUtf8("“website” already counts for Globex");
        addItem(thread(false));
        openItem();
        QTRY_COMPARE(evaluate("view.bar.rule?.keyword ?? ''").toString(), "thread-7");
        QCOMPARE(evaluate("view.bar.rules.length").toInt(), 1);
        settle();
        QVERIFY(!shownTexts().filter(why).isEmpty());

        QJsonObject item = row("10:00", "10:20", "website / Fix cart", 1200, thread(false));
        item["once"] = false;
        item["newClient"] = "Acme";
        show(item);
        QTRY_VERIFY(dialogTexts().contains(why));
        QCOMPARE(evaluate("assignDialog.get().choice.scope").toString(), "thread");
        const QString canSave = "(() => { const find = item => { if (/ rule$/.test(item.text) && item.variant === 'primary') return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(assignDialog.get().contentItem).enabled })()";
        QVERIFY(evaluate(canSave).toBool());
        evaluate("assignDialog.get().choice = assignDialog.get().choices[0]");
        QVERIFY(!evaluate(canSave).toBool());
        evaluate("assignDialog.get().save()");
        QVERIFY(m_server.writes.isEmpty());
    }

    void timeWithoutInputIsOneItemWithTwoAnswers() {
        const auto local = [](const char *time) { return QDateTime(QDate(2026, 1, 5), QTime::fromString(time, "HH:mm"), QTimeZone::UTC).toLocalTime().toString("HH:mm"); };
        const QString times = local("10:05") + QString::fromUtf8(" – ") + local("10:45");
        const QJsonObject part{{"id", 5}, {"from", "2026-01-05T10:05:00Z"}, {"to", "2026-01-05T10:45:00Z"}};
        m_server.addedTime = {row("10:00", "11:00", "globex call", 3600, {{"client", "Globex"}, {"noInput", QJsonArray{part}}})};
        m_server.untouched = {{"id", 5}, {"date", "2026-01-05"}, {"from", part["from"]}, {"to", part["to"]}, {"seconds", 2400}, {"answer", QJsonValue()}, {"review", true}, {"app", "T3 Code"}, {"detail", "globex call"}, {"client", "Globex"}, {"project", QJsonValue()}};
        const QString hatched = "(() => { const find = item => { if (item.draggable) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(view) })().untouched.length";
        openLog();
        evaluate("Api.changed()");
        QTRY_COMPARE(evaluate(hatched).toInt(), 1);
        QVERIFY(!shownTexts().filter("no input " + times).isEmpty());

        const auto isAsked = [this] { return evaluate("view.queue.some(entry => entry.untouched)").toBool(); };
        const auto answer = [&](Qt::Key key, const QByteArray &wanted) {
            evaluate("view.shown = 'untouched5'");
            settle();
            QVERIFY(shownTexts().contains("No input " + times) && shownTexts().contains("It counts for Globex. If it was a break, 40m will not count"));
            press(Qt::Key_1);
            QVERIFY(m_server.writes.isEmpty());
            press(key);
            QVERIFY(!isAsked());
            QTRY_COMPARE(m_server.writes.size(), 1);
            QCOMPARE(m_server.writes[0].path + " " + m_server.writes[0].body, "/api/clients/no-input/5 {\"answer\":\"" + wanted + "\"}");
            QTRY_COMPARE(evaluate("Api.writes").toInt(), 0);
            settle();
            QVERIFY(!isAsked());
            press(Qt::Key_Z, Qt::ControlModifier);
            QTRY_COMPARE(m_server.writes.size(), 2);
            QCOMPARE(m_server.writes[1].body, QByteArray("{\"answer\":null}"));
            QTRY_VERIFY(isAsked());
            m_server.writes.clear();
        };
        openReview();
        QTRY_VERIFY(isAsked());
        answer(Qt::Key_Return, "there");
        answer(Qt::Key_0, "break");

        m_server.brokenWrite = "there";
        evaluate("view.shown = 'untouched5'");
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("toast.message").toString().startsWith("The time without input was not changed"));
        QTRY_VERIFY(isAsked());
        m_server.brokenWrite.clear();

        m_server.untouched["answer"] = "there";
        openLog();
        evaluate("Api.changed()");
        QTRY_COMPARE(evaluate(hatched).toInt(), 0);
        QVERIFY(shownTexts().filter("no input").isEmpty());
    }

    void shortPausesAreOneItemThatCountsOnlyByAKey() {
        addPauses();
        QTRY_VERIFY(evaluate("list.entries.some(entry => entry.pauses)").toBool());
        QCOMPARE(m_server.reads.filter("/api/clients/pauses").size(), 1);
        QVERIFY(shownTexts().contains("4 short pauses") && shownTexts().contains(QString::fromUtf8("Review 1h 00m  ·  4 items")));
        openReview();
        evaluate("view.look(view.queue.find(entry => entry.pauses))");
        settle();
        QVERIFY(shownTexts().contains(QString::fromUtf8("Count 3 pauses  ·  15m for Globex and Globex · Shop")));
        press(Qt::Key_1);
        QVERIFY(m_server.writes.isEmpty());

        press(Qt::Key_Return);
        QCOMPARE(evaluate("view.entry.parts.map(pause => pause.id).join()").toString(), "73");
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].method + m_server.writes[0].path, "PUT/api/clients/pauses");
        QCOMPARE(sentAnswers(0).size(), 3);
        QCOMPARE(sentAnswers(0).at(1).toObject(), (QJsonObject{{"id", 71}, {"answer", "work"}, {"client", "Globex"}, {"project", "Shop"}}));
        QCOMPARE(evaluate("toast.message").toString(), QString::fromUtf8("15m in 3 short pauses counts for Globex and Globex · Shop"));
        settle();
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(sentAnswers(1).size(), 3);
        QVERIFY(sentAnswers(1).at(0)["answer"].isNull() && sentAnswers(1).at(0)["blocks"].isArray());
        QTRY_COMPARE(evaluate("view.queue.find(entry => entry.pauses)?.parts.length ?? 0").toInt(), 4);

        evaluate("view.look(view.queue.find(entry => entry.pauses))");
        press(Qt::Key_0);
        QVERIFY(!evaluate("view.queue.some(entry => entry.pauses)").toBool());
        QTRY_COMPARE(m_server.writes.size(), 3);
        QCOMPARE(sentAnswers(2).size(), 4);
        QCOMPARE(sentAnswers(2).at(3).toObject(), (QJsonObject{{"id", 73}, {"answer", "break"}}));
        QCOMPARE(evaluate("toast.message").toString(), "4 short pauses stay breaks");
        settle();
        QVERIFY(!evaluate("view.queue.some(entry => entry.pauses)").toBool());
    }

    void eachShortPauseCanHaveItsOwnAnswerWithOneUndo() {
        m_server.rules << QJsonObject{{"id", 12}, {"client", "Acme"}, {"keyword", "acme"}};
        addPauses();
        evaluate("Settings.clientOrder = ['Globex', 'Acme']; list.select(list.entries.findIndex(entry => entry.pauses))");
        press(Qt::Key_P);
        QCOMPARE(evaluate("page + ' ' + view.parts.length + ' ' + view.partIndex").toString(), "review 4 0");
        settle();
        QVERIFY(shownTexts().contains("Globex before, Acme after") && shownTexts().contains("It was a break"));
        press(Qt::Key_Return);
        settle();
        press(Qt::Key_2);
        settle();
        QCOMPARE(shownTexts().count("Globex before and after"), 1);
        press(Qt::Key_K);
        press(Qt::Key_1);
        press(Qt::Key_0);
        QCOMPARE(evaluate("view.partIndex").toInt(), 3);
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool() && !evaluate("assignDialog.visible").toBool());
        closeMenu();
        press(Qt::Key_2);
        QTRY_VERIFY(evaluate("view.opened === null && !view.queue.some(entry => entry.pauses)").toBool());
        QCOMPARE(evaluate("toast.message").toString(), QString::fromUtf8("15m in 3 short pauses counts for Globex and Acme  ·  1 short pause stays a break"));
        QTRY_COMPARE(evaluate("Api.writes").toInt(), 0);
        const auto answers = [this] {
            QStringList found;
            for (const QJsonObject &answer : std::as_const(m_server.pauseAnswers))
                found << answer["answer"].toString() + answer["client"].toString();
            return found.join(' ');
        };
        QCOMPARE(answers(), "workGlobex workGlobex break workAcme");
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(answers(), "");
        QTRY_COMPARE(evaluate("view.queue.find(entry => entry.pauses)?.parts.length ?? 0").toInt(), 4);
        QCOMPARE(m_server.writes.size(), 10);
    }

    void theShortPausesOpenFromTodayAlsoAfterTheyWereSkipped() {
        addPauses();
        openReview();
        evaluate("view.look(view.queue.find(entry => entry.pauses))");
        press(Qt::Key_S);
        QVERIFY(!evaluate("view.entry?.pauses").toBool());
        press(Qt::Key_Escape);
        evaluate("list.select(list.entries.findIndex(entry => entry.pauses))");
        press(Qt::Key_P);
        settle();
        QCOMPARE(evaluate("page + ' ' + !!view.entry?.pauses + ' ' + view.parts.length").toString(), "review true 4");
    }

    void anAnswerThatWasNotSavedLeavesNoUndo() {
        addPauses();
        evaluate("list.select(list.entries.findIndex(entry => entry.pauses))");
        press(Qt::Key_P);
        settle();
        m_server.brokenWrite = "\"id\":70";
        press(Qt::Key_Return);
        QTRY_COMPARE(evaluate("Api.writes").toInt(), 0);
        QCOMPARE(evaluate("toast.history.length").toInt(), 0);
        m_server.brokenWrite = "\"id\":72";
        press(Qt::Key_Return);
        settle();
        press(Qt::Key_Return);
        settle();
        QCOMPARE(evaluate("toast.history.length").toInt(), 1);
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(evaluate("view.queue.find(entry => entry.pauses)?.parts.length ?? 0").toInt(), 4);
        QVERIFY(m_server.pauseAnswers.isEmpty());
    }

    void workThatComesBackEveryDayOffersARuleAndNeverChoosesIt() {
        addItem({{"folder", "website"}, {"openDays", 6}});
        openItem();
        QTRY_VERIFY(evaluate("view.bar.rules.length > 0").toBool());
        settle();
        QVERIFY(shownTexts().contains("Unassigned on 6 of the last 14 days"));
        QVERIFY(shownTexts().contains("50m on 31 days") && !evaluate("view.bar.always").toBool());
        press(Qt::Key_1);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/blocks");
    }

    void aPlaceIsMarkedAsSharedWithUndo() {
        m_server.places = {QJsonObject{{"name", "website"}, {"state", "open"}, {"why", QJsonValue()}, {"client", QJsonValue()}, {"project", QJsonValue()}, {"ruleId", QJsonValue()}, {"seconds", 5400}, {"openSeconds", 5400}, {"clients", QJsonArray()}}};
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "rules"));
        evaluate("Api.changed()");
        QTRY_VERIFY(shownTexts().contains("1h 30m unassigned"));
        evaluate("Rules.markPlace('website', true)");
        QTRY_VERIFY(evaluate("toast.message").toString().endsWith("never names a client by itself"));
        QCOMPARE(m_server.writes.last().body, QByteArray(R"({"name":"website","shared":true})"));
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(m_server.writes.last().body, QByteArray(R"({"name":"website","shared":null})"));
    }

    void aNearMissIsASuggestionWithoutDays() {
        addItem({{"suggestion", QJsonObject{{"client", "Globex"}, {"project", QJsonValue()}, {"why", QString::fromUtf8("almost “globex”")}, {"days", 0}, {"seconds", 0}}}});
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(!shownTexts().filter(QString::fromUtf8("Globex, almost “globex”")).isEmpty());
        QVERIFY(m_server.writes.isEmpty());
        evaluate("list.select(list.rows.findIndex(row => row.app === 'T3 Code'))");
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/blocks");
    }

    void twoRulesGiveNothingUntilTheOwnerChooses() {
        addItem({{"choices", QJsonArray{QJsonObject{{"client", "Acme"}, {"project", QJsonValue()}, {"keyword", "cart"}, {"ruleId", 4}}, QJsonObject{{"client", "Globex"}, {"project", "Shop"}, {"keyword", "shop"}, {"ruleId", 5}}}}});
        openLog();
        selectInLog("row.app === 'T3 Code'");
        settle();
        QTRY_VERIFY(shownTexts().contains("Two rules match. Assign 20m on 5 Jan to"));
        QVERIFY(shownTexts().contains(QString::fromUtf8("Acme  “cart”")) && shownTexts().contains(QString::fromUtf8("Globex · Shop  “shop”")));
        QCOMPARE(evaluate("Rules.suggested(item)").toString(), "");
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        QVERIFY(m_server.writes.isEmpty());
        closeDialog();
        press(Qt::Key_2);
        QVERIFY(evaluate("item.client === 'Globex' && Rules.conflictOf(item).length === 0").toBool());
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(lastBody()["client"].toString() + "/" + lastBody()["project"].toString(), "Globex/Shop");
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_VERIFY(evaluate("Rules.conflictOf(item).length === 2").toBool());
    }

    void aPointIsInNoSumAndBecomesARangeOnlyByAKey() {
        const QString legend = "(() => { const find = item => { if (item.draggable) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(view) })()";
        openLog();
        const QString before = evaluate("JSON.stringify(" + legend + ".owners)").toString();
        const int blocks = evaluate(legend + ".blocks.length").toInt();
        m_server.addedTime = {row("12:00", "12:00", "website / Reply", 0, {{"point", true}, {"threadId", "thread-9"}}), row("12:04", "12:30", "website / Fix cart", 1560, thread(false))};
        evaluate("Api.changed()");
        QTRY_COMPARE(evaluate(legend + ".points.length").toInt(), 1);
        QCOMPARE(evaluate(legend + ".blocks.length").toInt(), blocks + 1);
        QVERIFY(before != evaluate("JSON.stringify(" + legend + ".owners)").toString());
        QCOMPARE(evaluate(legend + ".owners.reduce((sum, entry) => sum + entry.seconds, 0)").toInt(), 4200 + 1560);

        selectInLog("row.point");
        settle();
        QVERIFY(!shownTexts().filter("activity, time not measured").isEmpty());
        press(Qt::Key_1);
        press(Qt::Key_X);
        settle();
        QVERIFY(m_server.writes.isEmpty() && evaluate("list.marks.items.length === 0").toBool());
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("breakDialog.get().opened").toBool());
        QCOMPARE(evaluate("breakDialog.get().entry.from + breakDialog.get().entry.to").toString(), "2026-01-05T12:00:00Z2026-01-05T12:04:00.000Z");
        QCOMPARE(evaluate("breakDialog.get().heading").toString(), "Add time");
        QVERIFY(m_server.writes.isEmpty());
        type("3m");
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonObject added = bodyOf(m_server.writes[0]);
        QCOMPARE(m_server.writes[0].path, "/api/clients/entries");
        QCOMPARE(added["from"].toString() + added["to"].toString() + added["title"].toString(), "2026-01-05T12:00:00Z2026-01-05T12:03:00.000Zwebsite / Reply");
        QTRY_VERIFY(!evaluate("breakDialog.visible").toBool());
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(m_server.writes[1].path, "/api/clients/entries/undo");
    }

    void aPointInTheReviewHasNoTimeAndCanStaySo() {
        openReview();
        m_server.addedTime = {row("12:00", "12:00", "website / Reply", 0, {{"point", true}})};
        evaluate("Api.changed()");
        QTRY_VERIFY(evaluate("view.queue.some(entry => entry.point)").toBool());
        evaluate("view.shown = 'point2026-01-05T12:00:00Z'");
        settle();
        QVERIFY(!shownTexts().filter("time not measured").isEmpty());
        QCOMPARE(evaluate("view.bar.dayWork.totals.find(row => row.name === 'Recorded').seconds + view.bar.dayWork.totals.find(row => row.name === 'Unassigned').seconds").toInt(), 7200 + 3600);
        press(Qt::Key_1);
        QVERIFY(m_server.writes.isEmpty());
        press(Qt::Key_0);
        QTRY_VERIFY(!evaluate("view.queue.some(entry => entry.point)").toBool());
        QVERIFY(m_server.writes.isEmpty());
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_VERIFY(evaluate("view.queue.some(entry => entry.point)").toBool());
    }

    /** The second action gives the first one its time. The chosen row stays the same one, and nothing of the dot is left. */
    void aPointThatGetsItsTimeIsOneRow() {
        const QJsonObject point = row("12:00", "12:00", "website / Reply", 0, {{"point", true}, {"threadId", "thread-9"}});
        for (const char *page : {"today", "review"}) {
            m_server.newItem.clear();
            m_server.addedTime = {point};
            QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page));
            evaluate("Session.date = '2026-01-05'; Api.changed()");
            const bool isReview = page == QByteArray("review");
            if (isReview) {
                QTRY_VERIFY(evaluate("view.queue.some(entry => entry.point)").toBool());
                evaluate("view.moveOn(); view.shown = 'point2026-01-05T12:00:00Z'");
            } else {
                QTRY_VERIFY(evaluate("list.entries.some(entry => entry.point)").toBool());
                evaluate("list.select(list.entries.findIndex(entry => entry.point))");
            }
            const QJsonObject item = row("12:00", "12:09", "website / Reply", 540, {{"threadId", "thread-9"}});
            m_server.addedTime = {item};
            m_server.newItem = QJsonDocument(item).toJson(QJsonDocument::Compact) + ",";
            evaluate("Api.changed()");
            QTRY_COMPARE(evaluate(isReview ? "view.queue.filter(entry => entry.detail === 'website / Reply').length" : "list.entries.filter(entry => entry.detail === 'website / Reply').length").toInt(), 1);
            QTRY_COMPARE(evaluate("view.bar.dayWork.points.length").toInt(), 0);
            if (!isReview)
                QTRY_COMPARE(evaluate("item?.detail ?? ''").toString(), "website / Reply");
        }
    }

    /** The log knows the time of the action before the report does. The review waits and shows no other item. */
    void theReviewStaysAtAPointThatBecomesTime() {
        m_server.addedTime = {row("12:00", "12:00", "website / Reply", 0, {{"point", true}, {"threadId", "thread-9"}})};
        openReview();
        evaluate("Session.date = '2026-01-05'; Api.changed()");
        QTRY_VERIFY(evaluate("view.queue.some(entry => entry.point) && view.isConfirmed").toBool());
        evaluate("view.moveOn(); view.shown = 'point2026-01-05T12:00:00Z'");
        const QJsonObject item = row("12:00", "12:09", "website / Reply", 540, {{"threadId", "thread-9"}});
        m_server.addedTime = {item};
        m_server.newItem = QJsonDocument(item).toJson(QJsonDocument::Compact) + ",";
        m_server.heldPath = evaluate("Session.range('/api/clients/report', Session.date, Session.date, { unmatchedLimit: 100 })").toString();
        evaluate("Api.changed()");
        QTRY_COMPARE(m_server.held.size(), 1);
        QTRY_COMPARE(evaluate("view.bar.dayWork.points.length").toInt(), 0);
        settle();
        QCOMPARE(evaluate("view.entry?.detail ?? ''").toString(), "website / Reply");
        m_server.heldPath.clear();
        m_server.release();
        QTRY_COMPARE(evaluate("view.entry.times?.length ?? 0").toInt(), 1);
        QCOMPARE(evaluate("view.entry.detail").toString(), "website / Reply");
    }

    void aDayWithOnlyAQuestionAboutInputIsReviewedToo() {
        const QString day = evaluate("Format.addDays(Session.today, -3)").toString();
        m_server.isAssigned = true;
        m_server.untouched = {{"id", 5}, {"date", day}, {"from", day + "T10:05:00Z"}, {"to", day + "T10:45:00Z"}, {"seconds", 2400}, {"answer", QJsonValue()}, {"review", true}, {"app", "zoom"}, {"detail", "globex call"}, {"client", "Globex"}, {"project", QJsonValue()}};
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        evaluate("reviewOpenDays()");
        QTRY_COMPARE(evaluate("page + ' ' + Session.date").toString(), "review " + day);
        evaluate("Session.date = Session.today; Api.changed()");
        QTRY_VERIFY(evaluate("view.queue.length > 0").toBool());
        while (!evaluate("view.isDone").toBool())
            press(Qt::Key_S);
        QTRY_VERIFY(evaluate("view.nextText").toString().endsWith(", 40m without input"));
    }

    void aRangeKeepsTheTimeOfOthersApart() {
        const QJsonObject range{{"heading", "07:00 – 08:00"}, {"app", ""}, {"detail", ""}, {"from", "2026-01-05T07:00:00Z"}, {"to", "2026-01-05T08:00:00Z"}, {"once", true}, {"newClient", "Globex"}};
        const QJsonArray apart{QJsonObject{{"client", "Globex"}, {"from", "2026-01-05T07:00:00Z"}, {"project", QJsonValue()}, {"to", "2026-01-05T07:40:00Z"}}};
        const QJsonObject conflict{{"from", "2026-01-05T07:40:00Z"}, {"to", "2026-01-05T08:00:00Z"}, {"client", "Acme"}, {"project", QJsonValue()}, {"app", "foot"}, {"detail", "acme cart"}, {"seconds", 1200}, {"reason", QJsonObject{{"kind", "rule"}}}};
        const QJsonObject free = m_server.rangePreview;
        show(range);
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());

        m_server.rangePreview = {{"seconds", 3600}, {"conflicts", QJsonArray{conflict}}, {"apart", apart}};
        show(range);
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("!!assignDialog.get().split").toBool());
        settle();
        QVERIFY(dialogTexts().contains(QString::fromUtf8("Acme  ·  acme cart")) && dialogTexts().contains("20m") && dialogTexts().contains("Keep them apart") && dialogTexts().contains("Assign all of it"));
        QCOMPARE(m_server.writes.size(), 1);
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[1].body).array(), apart);
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());

        show(range);
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("!!assignDialog.get().split").toBool());
        evaluate("assignDialog.get().giveRange()");
        QTRY_COMPARE(m_server.writes.size(), 3);
        QCOMPARE(lastBody()["to"].toString(), "2026-01-05T08:00:00Z");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());

        QJsonObject own = range;
        own["client"] = "Acme";
        show(own);
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 4);
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void theExtensionIsLoadedFromItsFolder() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "settings"));
        evaluate("view.section = 'System'");
        QTRY_VERIFY(shownTexts().contains("Browser extension not connected") && shownTexts().contains("How to"));
        const QString folder = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + "/personale/extension";
        QVERIFY(folder.startsWith(m_config.path()) && QDir().mkpath(folder + "/dist"));
        QVERIFY(QFile(folder + "/dist/background.js").open(QIODevice::WriteOnly) && QFile::copy(m_config.filePath("xdg-open"), m_config.filePath("brave")));
        evaluate("Session.tick()");
        QTRY_VERIFY(shownTexts().contains("Open extensions page") && shownTexts().contains("Copy folder"));
        evaluate("Apps.extensionStep().actions[1].run()");
        QCOMPARE(QGuiApplication::clipboard()->text(), folder);
        takeCommands();
        evaluate("Apps.extensionStep().actions[0].run()");
        if (evaluate("chooser.visible").toBool())
            choose("Brave");
        QTRY_VERIFY(takeCommands().contains("brave "));
        QCOMPARE(QGuiApplication::clipboard()->text(), "chrome://extensions");
        QVERIFY(QDir(folder).removeRecursively() && QFile::remove(m_config.filePath("brave")));
        evaluate("Session.tick()");
    }
};

std::unique_ptr<QObject> evidenceTests() { return std::make_unique<EvidenceTests>(); }

#include "evidence_tests.moc"
