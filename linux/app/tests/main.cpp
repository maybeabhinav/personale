#include <QGuiApplication>
#include <QtQml/qqmlextensionplugin.h>
#include <QtTest>

Q_IMPORT_QML_PLUGIN(PersonalePlugin)

std::unique_ptr<QObject> startTests();
std::unique_ptr<QObject> todayTests();
std::unique_ptr<QObject> rulesTests();
std::unique_ptr<QObject> billingTests();
std::unique_ptr<QObject> switchTests();
std::unique_ptr<QObject> activityTests();
std::unique_ptr<QObject> shellTests();
std::unique_ptr<QObject> trackingTests();

int main(int argc, char *argv[]) {
    QGuiApplication app(argc, argv);
    app.setApplicationVersion("test");
    const QByteArray only = argc > 1 && argv[1][0] != '-' ? QByteArray(argv[1]).split(':').first() + "()" : QByteArray();
    int failed = 0;
    for (const auto &create : {startTests, todayTests, rulesTests, billingTests, switchTests, activityTests, shellTests, trackingTests}) {
        const std::unique_ptr<QObject> tests = create();
        if (only.isEmpty() || tests->metaObject()->indexOfSlot(only) >= 0)
            failed += QTest::qExec(tests.get(), argc, argv);
    }
    return failed;
}
