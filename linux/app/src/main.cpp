#include <QDBusConnection>
#include <QDBusInterface>
#include <QElapsedTimer>
#include <QFile>
#include <QFontDatabase>
#include <QFontMetricsF>
#include <QGuiApplication>
#include <QIcon>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QStandardPaths>
#include <QTextStream>
#include <QTimer>

#include <algorithm>
#include <memory>
#include <thread>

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
    explicit Instance(QObject *window) : m_window(window) {}

public slots:
    void open(const QString &page) { QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page)); }

private:
    QObject *m_window;
};

/** The engine reads the first page in its thread while the window around it is made. */
QUrl pageUrl(const QString &page) {
    const QString name = page.isEmpty() ? "today" : page.section(':', 0, 0);
    const QString file = "/Personale/" + name.left(1).toUpper() + name.mid(1) + "Page.qml";
    return QUrl("qrc:" + (QFile::exists(":" + file) ? file : "/Personale/TodayPage.qml"));
}

void logTimes(QQuickWindow *window, const QElapsedTimer &clock) {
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

/** "click@x,y", "scroll@x,y,distance" and "drag@x,y,x2,y2". The last two take 60 frames and log how long these took. */
class Gesture : public QObject {
public:
    Gesture(QQuickWindow *window, const QString &step) : QObject(window), m_window(window), m_step(step), m_kind(step.section('@', 0, 0)) {
        const QStringList numbers = step.section('@', 1).split(',');
        m_from = {numbers.value(0).toDouble(), numbers.value(1).toDouble()};
        m_to = m_kind == "drag" ? QPointF(numbers.value(2).toDouble(), numbers.value(3).toDouble()) : m_from;
        m_distance = numbers.value(2).toInt();
        mouse(QEvent::MouseMove, m_from, Qt::NoButton);
        if (m_kind != "scroll")
            mouse(QEvent::MouseButtonPress, m_from, Qt::LeftButton);
        if (m_kind == "click") {
            mouse(QEvent::MouseButtonRelease, m_from, Qt::LeftButton);
            deleteLater();
            return;
        }
        connect(window, &QQuickWindow::frameSwapped, this, &Gesture::next);
        next();
    }

private:
    static constexpr int frames = 60;

    void mouse(QEvent::Type type, const QPointF &at, Qt::MouseButton button) {
        const bool isHeld = type != QEvent::MouseButtonRelease && (button || m_kind == "drag" && type == QEvent::MouseMove && !m_times.isEmpty());
        QMouseEvent event(type, at, m_window->mapToGlobal(at), button, isHeld ? Qt::LeftButton : Qt::NoButton, Qt::NoModifier);
        QCoreApplication::sendEvent(m_window, &event);
    }

    void next() {
        if (m_clock.isValid())
            m_times << m_clock.nsecsElapsed() / 1000000.0;
        else
            m_times << 0;
        if (m_times.size() > frames) {
            finish();
            return;
        }
        m_clock.start();
        if (m_kind == "drag") {
            mouse(QEvent::MouseMove, m_from + (m_to - m_from) * m_times.size() / frames, Qt::NoButton);
        } else {
            QWheelEvent event(m_from, m_window->mapToGlobal(m_from), {}, {0, m_distance / frames}, Qt::NoButton, Qt::NoModifier, Qt::NoScrollPhase, false);
            QCoreApplication::sendEvent(m_window, &event);
        }
        m_window->update();
    }

    void finish() {
        disconnect(m_window, nullptr, this, nullptr);
        if (m_kind == "drag")
            mouse(QEvent::MouseButtonRelease, m_to, Qt::LeftButton);
        m_times.removeFirst();
        std::ranges::sort(m_times);
        qInfo("timing: frames %s median %.1f ms, 95%% %.1f ms, worst %.1f ms", qPrintable(m_step), m_times[frames / 2], m_times[frames * 95 / 100], m_times.last());
        deleteLater();
    }

    QQuickWindow *m_window;
    QString m_step, m_kind;
    QPointF m_from, m_to;
    int m_distance = 0;
    QElapsedTimer m_clock;
    QList<double> m_times;
};

void saveScreenshot(QQuickWindow *window, const QString &path) {
    const QStringList size = qEnvironmentVariable("OMARCHY_LOOK_SIZE", "1280x860").split('x');
    window->resize(size.value(0).toInt(), size.value(1).toInt());
    const QStringList steps = qEnvironmentVariable("OMARCHY_LOOK_KEYS").split(' ', Qt::SkipEmptyParts);
    int at = 700;
    for (const QString &step : steps) {
        if (step.contains('@')) {
            QTimer::singleShot(at, window, [window, step] { new Gesture(window, step); });
            at += step.startsWith("click") ? 350 : 2500;
            continue;
        }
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
    app.setWindowIcon(QIcon(":/Personale/share/personale.svg"));

    const QString page = app.arguments().value(1);
    if (page == "-h" || page == "--help") {
        QTextStream(stdout) << "Usage: personale-app [today|activity|clients|rules|billing|focus|insights|settings|categories|review|review:YYYY-MM-DD|break:START]\n";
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
    std::thread warmUp([font] {
        QFontMetricsF(font).horizontalAdvance("Personale");
        QIcon::hasThemeIcon("personale");
    });
    QQuickStyle::setStyle("Basic");
    QQuickWindow::setTextRenderType(QQuickWindow::NativeTextRendering);

    Api::instance()->setBaseUrl(Settings().serverUrl());
    QQmlEngine engine;
    QObject::connect(&engine, &QQmlEngine::quit, &app, &QCoreApplication::quit, Qt::QueuedConnection);
    engine.addImageProvider("icon", new Icons);
    QQmlComponent main(&engine, QUrl("qrc:/Personale/Main.qml"));
    warmUp.join();
    const QQmlComponent firstPage(&engine, pageUrl(page), QQmlComponent::Asynchronous);
    const std::unique_ptr<QObject> root(main.createWithInitialProperties(page.isEmpty() ? QVariantMap() : QVariantMap{{"page", page}}));
    auto *window = qobject_cast<QQuickWindow *>(root.get());
    if (!window) {
        qCritical("%s", qPrintable(main.errorString()));
        return 1;
    }
    Instance instance(window);
    bus.registerObject(busPath, &instance, QDBusConnection::ExportAllSlots);
    if (!screenshot.isEmpty()) {
        logTimes(window, clock);
        saveScreenshot(window, screenshot);
    }
    return app.exec();
}

#include "main.moc"
