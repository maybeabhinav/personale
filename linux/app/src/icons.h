#pragma once

#include <QCache>
#include <QMutex>
#include <QQuickImageProvider>

class Icons : public QQuickImageProvider {
public:
    Icons() : QQuickImageProvider(QQuickImageProvider::Image) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &requested) override;

private:
    static constexpr int cacheBytes = 4 * 1024 * 1024;
    QMutex m_mutex;
    QCache<QString, QImage> m_images{cacheBytes};
};
