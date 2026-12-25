#include "desktop.h"

#include <QClipboard>
#include <QDataStream>
#include <QDateTime>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusPendingCall>
#include <QDesktopServices>
#include <QDir>
#include <QDirIterator>
#include <QFileInfo>
#include <QGuiApplication>
#include <QIcon>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPageSize>
#include <QPainter>
#include <QPdfWriter>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QAbstractTextDocumentLayout>
#include <QTextBlock>
#include <QTextCursor>
#include <QTextDocument>
#include <QTextTable>
#include <QUrl>

namespace {

QString categoryFor(const QStringList &desktopCategories) {
    static const QList<std::pair<QStringList, QString>> known{
        {{"WebBrowser"}, "Browsing"},
        {{"Email", "Chat", "InstantMessaging", "IRCClient", "VideoConference", "Telephony"}, "Communication"},
        {{"Game"}, "Gaming"},
        {{"Development", "IDE", "TerminalEmulator", "TextEditor"}, "Code"},
        {{"Graphics", "2DGraphics", "VectorGraphics", "3DGraphics"}, "Design"},
        {{"AudioVideo", "Audio", "Video", "Player"}, "Media"},
        {{"Viewer", "Literature"}, "Reading"},
        {{"Finance"}, "Finance"},
        {{"WordProcessor", "Office", "Publishing"}, "Writing"},
        {{"Education", "Science"}, "Learning"},
        {{"System", "Settings", "Utility", "FileManager"}, "Utilities"},
    };
    for (const auto &[names, category] : known)
        for (const QString &name : names)
            if (desktopCategories.contains(name))
                return category;
    return {};
}

QHash<QString, QString> desktopEntry(const QString &path) {
    QHash<QString, QString> entry;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return entry;
    bool inEntry = false;
    while (!file.atEnd()) {
        const QString line = QString::fromUtf8(file.readLine()).trimmed();
        if (line.startsWith('['))
            inEntry = line == "[Desktop Entry]";
        else if (const int at = line.indexOf('='); inEntry && at > 0)
            entry.insert(line.left(at).trimmed(), line.mid(at + 1).trimmed());
    }
    return entry;
}

QRegularExpressionMatch webApp(const QString &id) {
    thread_local const QRegularExpression pattern("^(?:brave|chrome|chromium|msedge)-((.+?)__.*)$");
    return pattern.match(id);
}

/** Moves a table without a heading, such as the sums, to the next page if a page would cut it. */
void keepTablesWhole(QTextDocument &document) {
    const qreal page = document.pageSize().height();
    for (QTextFrame *frame : document.rootFrame()->childFrames()) {
        auto *table = qobject_cast<QTextTable *>(frame);
        if (!table || table->format().headerRowCount() > 0)
            continue;
        const QRectF area = document.documentLayout()->frameBoundingRect(table);
        if (int(area.top() / page) == int(area.bottom() / page) || area.height() > page)
            continue;
        QTextTableFormat format = table->format();
        format.setPageBreakPolicy(QTextFormat::PageBreak_AlwaysBefore);
        table->setFormat(format);
    }
}

void print(QTextDocument &document, QPdfWriter &writer) {
    QPainter painter(&writer);
    const QSizeF page = document.pageSize();
    const int pages = document.pageCount();
    painter.scale(writer.width() / page.width(), writer.width() / page.width());
    for (int at = 0; at < pages; ++at) {
        if (at > 0)
            writer.newPage();
        QAbstractTextDocumentLayout::PaintContext context;
        context.palette.setColor(QPalette::Text, Qt::black);
        context.clip = QRectF(0, at * page.height(), page.width(), page.height());
        painter.save();
        painter.translate(0, -context.clip.top());
        painter.setClipRect(context.clip);
        document.documentLayout()->draw(&painter, context);
        painter.restore();
        if (pages == 1)
            continue;
        QFont font = document.defaultFont();
        font.setPixelSize(8);
        painter.setFont(font);
        painter.setPen(QColor("#7c7c88"));
        painter.drawText(QRectF(0, page.height() + 16, page.width() - document.documentMargin(), 14), Qt::AlignRight, QString("Page %1 of %2").arg(at + 1).arg(pages));
    }
}

void keepRowsWhole(QTextDocument &document) {
    const qreal page = document.pageSize().height();
    for (QTextFrame *frame : document.rootFrame()->childFrames()) {
        auto *table = qobject_cast<QTextTable *>(frame);
        if (!table || table->format().headerRowCount() == 0)
            continue;
        for (int row = 1; row < table->rows(); ++row) {
            const auto *layout = document.documentLayout();
            const qreal top = layout->blockBoundingRect(table->cellAt(row, 0).firstCursorPosition().block()).top();
            qreal bottom = top;
            for (int column = 0; column < table->columns(); ++column)
                bottom = std::max(bottom, layout->blockBoundingRect(table->cellAt(row, column).lastCursorPosition().block()).bottom());
            if (int(top / page) == int(bottom / page))
                continue;
            for (int column = 0; column < table->columns(); ++column) {
                QTextTableCell cell = table->cellAt(row, column);
                QTextTableCellFormat format = cell.format().toTableCellFormat();
                format.setTopPadding((int(top / page) + 1) * page - top - 2);
                format.setBottomPadding(table->format().cellPadding());
                if (!format.hasProperty(QTextFormat::TableCellLeftPadding))
                    format.setLeftPadding(table->format().cellPadding());
                if (!format.hasProperty(QTextFormat::TableCellRightPadding))
                    format.setRightPadding(table->format().cellPadding());
                cell.setFormat(format);
            }
        }
    }
}

QString readable(const QString &name) {
    static const QRegularExpression reverseDomain("^[a-z]+(\\.[\\w-]+){2,}$");
    static const QRegularExpression website("\\.(com|org|net|io|dev|app|co|ai|de|eu|uk|in)$");
    QString plain = reverseDomain.match(name).hasMatch() && !website.match(name).hasMatch() ? name.section('.', -1) : name;
    if (!plain.isEmpty() && !plain.contains('.'))
        plain[0] = plain[0].toUpper();
    return plain;
}

} // namespace

Desktop::Desktop(QObject *parent) : QObject(parent) {
    constexpr auto systemd = "org.freedesktop.systemd1";
    m_soon.setSingleShot(true);
    m_soon.setInterval(200);
    connect(&m_soon, &QTimer::timeout, this, &Desktop::refresh);
    QDBusConnection bus = QDBusConnection::sessionBus();
    bus.asyncCall(QDBusMessage::createMethodCall(systemd, "/org/freedesktop/systemd1", "org.freedesktop.systemd1.Manager", "Subscribe"));
    for (const char *unit : {"personale_2dtracker_2eservice", "personale_2dresume_2etimer"})
        bus.connect(systemd, QString("/org/freedesktop/systemd1/unit/") + unit, "org.freedesktop.DBus.Properties",
                    "PropertiesChanged", this, SLOT(refreshSoon()));
    for (const auto changed : {&QFileSystemWatcher::directoryChanged, &QFileSystemWatcher::fileChanged}) {
        connect(&m_themes, changed, this, &Desktop::readColors);
        connect(&m_themes, changed, this, &Desktop::readTextSize);
    }
    readColors();
    readTextSize();
    followRounding();
    refresh();
}

/** Hyprland says when its settings are in effect, so nothing asks in between. */
void Desktop::followRounding() {
    const QString instance = qEnvironmentVariable("HYPRLAND_INSTANCE_SIGNATURE");
    if (instance.isEmpty())
        return;
    m_hyprland = qEnvironmentVariable("XDG_RUNTIME_DIR") + "/hypr/" + instance;
    connect(&m_events, &QLocalSocket::readyRead, this, [this] {
        while (m_events.canReadLine())
            if (m_events.readLine().startsWith("configreloaded>>"))
                readRounding();
    });
    m_events.connectToServer(m_hyprland + "/.socket2.sock", QIODevice::ReadOnly);
    readRounding();
}

void Desktop::readRounding() {
    auto *socket = new QLocalSocket(this);
    connect(socket, &QLocalSocket::connected, socket, [socket] { socket->write("j/getoption decoration:rounding"); });
    connect(socket, &QLocalSocket::errorOccurred, socket, &QObject::deleteLater);
    connect(socket, &QLocalSocket::disconnected, this, [this, socket] {
        const QJsonValue value = QJsonDocument::fromJson(socket->readAll()).object().value("int");
        socket->deleteLater();
        if (!value.isDouble() || value.toInt() == m_rounding)
            return;
        m_rounding = value.toInt();
        emit roundingChanged();
    });
    socket->connectToServer(m_hyprland + "/.socket.sock");
}

void Desktop::watch(const QStringList &paths) {
    for (const QString &path : paths)
        if (QFileInfo::exists(path) && !m_themes.directories().contains(path) && !m_themes.files().contains(path))
            m_themes.addPath(path);
}

void Desktop::readTextSize() {
    const QString folder = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + "/omarchy";
    watch({folder, folder + "/shell.toml"});
    static const QRegularExpression size("^\\s*\\[font\\][^\\[]*?^\\s*base-size\\s*=\\s*(\\d+)", QRegularExpression::MultilineOption | QRegularExpression::DotMatchesEverythingOption);
    QFile file(folder + "/shell.toml");
    const auto match = size.match(file.open(QIODevice::ReadOnly) ? QString::fromUtf8(file.readAll()) : QString());
    const int wanted = match.hasMatch() ? std::clamp(match.captured(1).toInt(), 9, 20) : 12;
    if (wanted == m_textSize)
        return;
    m_textSize = wanted;
    emit textSizeChanged();
}

QString Desktop::refusedPath() {
    return QStandardPaths::writableLocation(QStandardPaths::GenericStateLocation) + "/personale/unsent.jsonl.refused";
}

static QString retryPath(const QString &refused) {
    return refused.chopped(int(qstrlen("refused"))) + "retry";
}

void Desktop::countRefused() {
    QFile file(refusedPath());
    const QFileInfo info(file);
    const qint64 at = info.exists() ? info.lastModified().toMSecsSinceEpoch() : 0;
    const bool retries = at && QFile::exists(retryPath(file.fileName()));
    if (at == m_refusedAt && retries == m_retriesRefused)
        return;
    m_refusedAt = at;
    m_retriesRefused = retries;
    m_refusedEvents = file.open(QIODevice::ReadOnly) ? int(file.readAll().count('\n')) : 0;
    emit refusedChanged();
}

void Desktop::retryRefused() {
    if (!QFile(retryPath(refusedPath())).open(QIODevice::WriteOnly))
        emit failed("The tracker could not be asked to try again.");
    countRefused();
}

void Desktop::readColors() {
    const QString folder = QStandardPaths::writableLocation(QStandardPaths::GenericStateLocation) + "/omarchy/current";
    watch({folder, folder + "/theme", folder + "/theme/colors.toml"});
    static const QRegularExpression color("^\\s*(\\w+)\\s*=\\s*\"?(#[0-9a-fA-F]{6})", QRegularExpression::MultilineOption);
    QVariantMap colors;
    QFile file(folder + "/theme/colors.toml");
    if (file.open(QIODevice::ReadOnly))
        for (const auto &match : color.globalMatch(QString::fromUtf8(file.readAll())))
            colors.insert(match.captured(1), match.captured(2));
    if (colors == m_colors)
        return;
    m_colors = colors;
    emit colorsChanged();
}

void Desktop::run(const QString &program, const QStringList &arguments, const Done &done) {
    auto *process = new QProcess(this);
    connect(process, &QProcess::finished, this, [process, done](int code, QProcess::ExitStatus status) {
        const bool ok = status == QProcess::NormalExit && code == 0;
        done(ok, ok ? process->readAllStandardOutput() : process->readAllStandardError());
        process->deleteLater();
    });
    connect(process, &QProcess::errorOccurred, this, [process, done](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart)
            return;
        done(false, process->errorString().toUtf8());
        process->deleteLater();
    });
    process->start(program, QStringList{"--user"} + arguments);
}

void Desktop::refresh() {
    readColors();
    readTextSize();
    run("systemctl", {"show", trackerUnit, resumeTimer, "-p", "LoadState,ActiveState,UnitFileState,TimersCalendar"},
        [this](bool ok, const QByteArray &output) {
            const QStringList units = ok ? QString::fromUtf8(output).split("\n\n") : QStringList{};
            State states[2];
            for (int i = 0; i < 2 && i < units.size(); ++i)
                for (const QString &line : units[i].split('\n', Qt::SkipEmptyParts))
                    states[i].insert(line.section('=', 0, 0), line.section('=', 1));
            if (m_known && states[0] == m_tracker && states[1] == m_resume)
                return;
            m_known = true;
            m_tracker = states[0];
            m_resume = states[1];
            emit servicesChanged();
        });
}

double Desktop::resumesAt() const {
    static const QRegularExpression end("OnCalendar=(\\d{4}-\\d{2}-\\d{2}) (\\d{2}:\\d{2}:\\d{2}) UTC");
    const auto parts = end.match(m_resume.value("TimersCalendar"));
    if (m_resume.value("ActiveState") != "active" || !parts.hasMatch())
        return 0;
    return QDateTime::fromString(parts.captured(1) + 'T' + parts.captured(2) + 'Z', Qt::ISODate).toMSecsSinceEpoch();
}

void Desktop::change(const QString &program, const QStringList &arguments, const QString &problem, const std::function<void()> &next) {
    ++m_busy;
    emit servicesChanged();
    run(program, arguments, [this, problem, next](bool ok, const QByteArray &output) {
        --m_busy;
        emit servicesChanged();
        if (!ok)
            emit failed(problem + QString::fromUtf8(output).trimmed());
        else if (next)
            next();
        refresh();
    });
}

bool Desktop::hasT3Code() const { return QFileInfo::exists(QDir::homePath() + "/.t3/userdata/statev2.sqlite"); }

void Desktop::setAutostart(bool enabled) {
    systemctl({enabled ? "enable" : "disable", trackerUnit, backendUnit});
}

void Desktop::stopTracker(int minutes) {
    systemctl({"stop", resumeTimers, trackerUnit}, [this, minutes] {
        if (minutes > 0)
            change("systemd-run", {"--collect", QString("--unit=%1").arg(resumeUnit),
                                   "--on-calendar=" + QDateTime::currentDateTimeUtc().addSecs(60 * minutes).toString("yyyy-MM-dd HH:mm:ss' UTC'"),
                                   "--timer-property=AccuracySec=1s", "systemctl", "--user", "start", trackerUnit}, tr("Tracking stays paused until you resume it. "));
    });
}

void Desktop::startTracker() {
    systemctl({"start", trackerUnit}, [this] { systemctl({"stop", resumeTimers}); });
}

static QDBusMessage notificationCall(const char *method) {
    return QDBusMessage::createMethodCall("org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications", method);
}

void Desktop::notify(const QString &title, const QString &body) {
    emit notified(title, body);
    m_isCardWanted = true;
    const QVariantMap hints{{"desktop-entry", "personale"}, {"urgency", QVariant::fromValue<uchar>(0)}, {"suppress-sound", true}};
    QDBusMessage message = notificationCall("Notify");
    message.setArguments({"Personale", m_card, "personale", title, body, QStringList{}, hints, -1});
    auto *answer = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(message), this);
    connect(answer, &QDBusPendingCallWatcher::finished, this, [this, answer] {
        answer->deleteLater();
        const QDBusPendingReply<uint> card = *answer;
        if (card.isError())
            return;
        if (m_isCardWanted)
            m_card = card.value();
        else
            closeCard(card.value());
    });
}

void Desktop::withdraw() {
    m_isCardWanted = false;
    if (const uint card = std::exchange(m_card, 0))
        closeCard(card);
}

void Desktop::closeCard(uint card) {
    QDBusMessage message = notificationCall("CloseNotification");
    message.setArguments({card});
    QDBusConnection::sessionBus().send(message);
}

void Desktop::openUrl(const QString &url) {
    QDesktopServices::openUrl(url.startsWith("file://") ? QUrl::fromLocalFile(url.mid(7)) : QUrl(url));
}

QString Desktop::documentPath(const QString &name) const {
    static const QRegularExpression unsafe("[/\\\\:*?\"<>|\\x00-\\x1f]");
    const QString folder = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation);
    QDir().mkpath(folder);
    const QFileInfo wanted(folder + '/' + QString(name).replace(unsafe, "-"));
    QString path = wanted.filePath();
    for (int copy = 2; QFileInfo::exists(path); ++copy)
        path = QString("%1/%2 (%3).%4").arg(folder, wanted.completeBaseName(), QString::number(copy), wanted.suffix());
    return path;
}

QString Desktop::saveText(const QString &name, const QString &text) {
    const QString path = documentPath(name);
    QSaveFile file(path);
    const QByteArray data = text.toUtf8();
    if (file.open(QIODevice::WriteOnly) && file.write(data) == data.size() && file.commit())
        return path;
    emit failed(tr("Could not save %1: %2").arg(path, file.errorString()));
    return {};
}

QString Desktop::savePdf(const QString &name, const QString &html) {
    const QString path = documentPath(name);
    QPdfWriter writer(path);
    writer.setPageSize(QPageSize(QPageSize::A4));
    writer.setPageMargins(QMarginsF(20, 20, 20, 20), QPageLayout::Millimeter);
    QTextDocument document;
    QFont font("Inter Variable", 10);
    font.setFeature("calt", 0);
    document.setDefaultFont(font);
    document.setHtml(html);
    document.setPageSize(writer.pageLayout().paintRectPoints().size());
    keepRowsWhole(document);
    keepTablesWhole(document);
    print(document, writer);
    if (QFileInfo(path).size() > 0)
        return path;
    emit failed(tr("Could not save %1").arg(path));
    return {};
}

QVariantMap Desktop::extension() const {
    const QString folder = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + "/personale/extension";
    QVariantList browsers;
    for (const auto &[name, programs] : std::initializer_list<std::pair<const char *, QStringList>>{{"Brave", {"brave", "brave-browser", "brave-origin"}}, {"Chrome", {"google-chrome-stable", "google-chrome"}}, {"Chromium", {"chromium"}}, {"Edge", {"microsoft-edge-stable"}}}) {
        const auto program = std::ranges::find_if(programs, [](const QString &name) { return !QStandardPaths::findExecutable(name).isEmpty(); });
        if (program != programs.cend())
            browsers << QVariantMap{{"name", name}, {"program", *program}};
    }
    return {{"folder", QFileInfo::exists(folder + "/dist/background.js") ? folder : QString()}, {"browsers", browsers}};
}

void Desktop::launch(const QString &program) {
    if (!QProcess::startDetached(program, {}))
        emit failed(tr("Could not start %1").arg(program));
}

void Desktop::copy(const QString &text) { QGuiApplication::clipboard()->setText(text); }

Desktop::Applications Desktop::readApplications() {
    QStringList folders = QStandardPaths::standardLocations(QStandardPaths::ApplicationsLocation);
    std::reverse(folders.begin(), folders.end());
    Applications byFile, byWindowClass, byName;
    for (const QString &folder : std::as_const(folders)) {
        QDirIterator files(folder, {"*.desktop"}, QDir::Files, QDirIterator::Subdirectories);
        while (files.hasNext()) {
            const QString path = files.next();
            const auto entry = desktopEntry(path);
            if (entry.value("Name").isEmpty())
                continue;
            const QVariantMap app{{"name", entry.value("Name")},
                                  {"icon", entry.value("Icon")},
                                  {"category", categoryFor(entry.value("Categories").split(';', Qt::SkipEmptyParts))}};
            byName.insert(entry.value("Name").toLower(), app);
            byFile.insert(QFileInfo(path).completeBaseName().toLower(), app);
            if (const QString id = entry.value("StartupWMClass").toLower(); !id.isEmpty()) {
                byWindowClass.insert(id, app);
                if (const auto web = webApp(id); web.hasMatch()) {
                    byWindowClass.insert(web.captured(1), app);
                    byWindowClass.insert(web.captured(2), app);
                }
            }
        }
    }
    byName.insert(byWindowClass);
    byName.insert(byFile);
    return byName;
}

/** The list of the last start is there at once. A thread reads the files of the desktop, and only a list that differs counts. */
void Desktop::indexApplications() {
    const QString path = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + "/applications";
    QFile saved(path);
    if (saved.open(QIODevice::ReadOnly)) {
        QDataStream stream(&saved);
        stream >> m_applications;
        if (stream.status() != QDataStream::Ok)
            m_applications.clear();
    }
    m_disk.start([this, path, known = m_applications] {
        const Applications found = readApplications();
        if (found == known)
            return;
        QDir().mkpath(QFileInfo(path).absolutePath());
        QSaveFile file(path);
        if (file.open(QIODevice::WriteOnly)) {
            QDataStream stream(&file);
            stream << found;
            file.commit();
        }
        QMetaObject::invokeMethod(this, [this, found] {
            m_applications = found;
            ++m_revision;
            emit applicationsChanged();
        });
    });
}

/** Icon themes belong to the main thread, so only the icons that are shown are looked up, here. */
QString Desktop::knownIcon(const QString &name) {
    const auto known = m_icons.constFind(name);
    if (known != m_icons.constEnd())
        return *known;
    const bool exists = QFileInfo(name).isAbsolute() ? QFileInfo::exists(name) : QIcon::hasThemeIcon(name);
    return *m_icons.insert(name, exists ? name : QString());
}

QVariantMap Desktop::app(const QString &id, const QString &name, int) {
    if (!std::exchange(m_indexed, true))
        indexApplications();
    const auto web = webApp(id.toLower());
    for (const QString &key : {id.toLower(), web.captured(1), web.captured(2), name.toLower()}) {
        const auto it = m_applications.constFind(key);
        if (key.isEmpty() || it == m_applications.constEnd())
            continue;
        QVariantMap app = *it;
        app["icon"] = knownIcon(app["icon"].toString());
        return app;
    }
    return {{"name", readable(name)}, {"icon", ""}, {"category", ""}};
}
