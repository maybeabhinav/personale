#pragma once

#include <QDateTime>
#include <QHash>
#include <QThreadPool>

class Snapshot {
public:
    struct Answer {
        QByteArray raw;
        QDateTime at;
    };
    using Answers = QHash<QString, Answer>;

    Snapshot();

    Answers load(const QString &server);
    void save(const QString &server, const Answers &answers);
    void remove();

private:
    QString m_path;
    QThreadPool m_disk;
};
