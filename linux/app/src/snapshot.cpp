#include "snapshot.h"

#include <QCoreApplication>
#include <QDataStream>
#include <QDir>
#include <QSaveFile>
#include <QStandardPaths>

static constexpr auto snapshotFormat = QDataStream::Qt_6_8;

static QDataStream &operator<<(QDataStream &stream, const Snapshot::Answer &answer) {
    return stream << answer.raw << answer.at;
}

static QDataStream &operator>>(QDataStream &stream, Snapshot::Answer &answer) {
    return stream >> answer.raw >> answer.at;
}

static void writeSnapshot(const QString &path, const QString &version, const QString &server,
                          const Snapshot::Answers &answers) {
    QDir().mkpath(QFileInfo(path).absolutePath());
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly) || !file.setPermissions(QFile::ReadOwner | QFile::WriteOwner)) {
        qWarning("could not save %s: %s", qPrintable(path), qPrintable(file.errorString()));
        return;
    }
    QDataStream stream(&file);
    stream.setVersion(snapshotFormat);
    stream << version << server << answers;
    if (stream.status() != QDataStream::Ok || !file.commit())
        qWarning("could not save %s: %s", qPrintable(path), qPrintable(file.errorString()));
}

Snapshot::Snapshot() : m_path(QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + "/snapshot") {
    m_disk.setMaxThreadCount(1);
}

Snapshot::Answers Snapshot::load(const QString &server) {
    m_disk.waitForDone();
    QFile file(m_path);
    if (!file.open(QIODevice::ReadOnly))
        return {};
    QDataStream stream(&file);
    stream.setVersion(snapshotFormat);
    QString savedVersion, savedServer;
    stream >> savedVersion >> savedServer;
    Answers answers;
    if (savedVersion == QCoreApplication::applicationVersion() && savedServer == server)
        stream >> answers;
    if (stream.status() == QDataStream::Ok && !answers.isEmpty())
        return answers;
    file.remove();
    return {};
}

void Snapshot::save(const QString &server, const Answers &answers) {
    m_disk.start([path = m_path, version = QCoreApplication::applicationVersion(), server, answers] {
        writeSnapshot(path, version, server, answers);
    });
}

void Snapshot::remove() {
    m_disk.start([path = m_path] { QFile::remove(path); });
}
