#include <QDBusConnection>
#include <QDBusInterface>
#include <QElapsedTimer>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QStandardPaths>
#include <QTextStream>
#include <QTimer>

#include <QtQml/qqmlextensionplugin.h>

#include "api.h"
#include "icons.h"
#include "settings.h"

Q_IMPORT_QML_PLUGIN(PersonalePlugin)

namespace {

constexpr auto busName = "dev.personale.App";
constexpr auto busPath = "/App";

class Instance : public QObject {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "dev.personale.App")

public:
    explicit Instance(QQmlApplicationEngine *engine) : m_engine(engine) {}

public slots:
    void open(const QString &page) {
        QObject *window = m_engine->rootObjects().value(0);
        if (window)
            QMetaObject::invokeMethod(window, "open", Q_ARG(QVariant, page));
    }

private:
    QQmlApplicationEngine *m_engine;
};

void logTimes(QQmlApplicationEngine &engine, const QElapsedTimer &clock) {
    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
    QObject::connect(window, &QQuickWindow::frameSwapped, window, [window, clock, frames = 0, hasData = false]() mutable {
        if (++frames == 1)
            qInfo("timing: frame %lld ms", clock.elapsed());
        const QObject *view = window->property("view").value<QObject *>();
        if (hasData || !view || view->property("isBlank").toBool())
            return;
        hasData = true;
        qInfo("timing: data %lld ms", clock.elapsed());
    });
}

void saveScreenshot(QQmlApplicationEngine &engine, const QString &path) {
    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
    const QStringList size = qEnvironmentVariable("OMARCHY_LOOK_SIZE", "1280x860").split('x');
    window->resize(size.value(0).toInt(), size.value(1).toInt());
    const QStringList steps = qEnvironmentVariable("OMARCHY_LOOK_KEYS").split(' ', Qt::SkipEmptyParts);
    int at = 700;
    for (const QString &step : steps) {
        QTimer::singleShot(at, window, [window, step] {
            auto *clock = new QElapsedTimer;
            clock->start();
            QObject::connect(window, &QQuickWindow::frameSwapped, window, [clock, step] {
                qInfo("timing: key %s %lld ms", qPrintable(step), clock->elapsed());
                delete clock;
            }, Qt::SingleShotConnection);
            const QKeyCombination key = QKeySequence(step)[0];
            const QString text = step.size() == 1 ? step.toLower() : QString();
            QKeyEvent press(QEvent::KeyPress, key.key(), key.keyboardModifiers(), text);
            QKeyEvent release(QEvent::KeyRelease, key.key(), key.keyboardModifiers(), text);
            QCoreApplication::sendEvent(window, &press);
            QCoreApplication::sendEvent(window, &release);
        });
        at += 350;
    }
    QTimer::singleShot(at + qEnvironmentVariable("OMARCHY_LOOK_DELAY_MS", "900").toInt(), window, [window, path] {
        window->grabWindow().save(path);
        QCoreApplication::exit();
    });
}

} // namespace

int main(int argc, char *argv[]) {
    QElapsedTimer clock;
    clock.start();
    const QString screenshot = qEnvironmentVariable("OMARCHY_LOOK_SCREENSHOT");
    if (!screenshot.isEmpty())
        qputenv("DBUS_SESSION_BUS_ADDRESS", "disabled:");
    QGuiApplication app(argc, argv);
    app.setApplicationName("personale-app");
    app.setApplicationDisplayName("Personale");
    app.setApplicationVersion(APP_VERSION);
    app.setDesktopFileName("personale");
    QIcon::setThemeSearchPaths(QIcon::themeSearchPaths() + QStandardPaths::locateAll(
        QStandardPaths::GenericDataLocation, "icons", QStandardPaths::LocateDirectory));
    QIcon::setFallbackThemeName("hicolor");
    if (QIcon::themeName().isEmpty())
        QIcon::setThemeName("hicolor");
    app.setWindowIcon(QIcon::fromTheme("personale", QIcon(":/Personale/share/personale.svg")));

    const QString page = app.arguments().value(1);
    if (page == "-h" || page == "--help") {
        QTextStream(stdout) << "Usage: personale-app [today|activity|clients|billing|focus|insights|settings|categories|review|review:YYYY-MM-DD]\n";
        return 0;
    }

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (screenshot.isEmpty() && bus.isConnected() && !bus.registerService(busName)) {
        QDBusInterface(busName, busPath, busName, bus).call("open", page);
        return 0;
    }

    QFontDatabase::addApplicationFont(":/Personale/assets/InterVariable.ttf");
    QFont font("Inter Variable");
    font.setPixelSize(12);
    app.setFont(font);
    QQuickStyle::setStyle("Basic");
    QQuickWindow::setTextRenderType(QQuickWindow::NativeTextRendering);

    Api::instance()->setBaseUrl(Settings().serverUrl());
    QQmlApplicationEngine engine;
    engine.addImageProvider("icon", new Icons);
    Instance instance(&engine);
    bus.registerObject(busPath, &instance, QDBusConnection::ExportAllSlots);
    if (!page.isEmpty())
        engine.setInitialProperties({{"page", page}});
    engine.load(QUrl("qrc:/Personale/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;
    if (!screenshot.isEmpty()) {
        logTimes(engine, clock);
        saveScreenshot(engine, screenshot);
    }
    return app.exec();
}

#include "main.moc"
