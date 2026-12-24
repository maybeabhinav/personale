#pragma once

#include <QAbstractListModel>
#include <QVariantList>
#include <qqmlregistration.h>

class Rows : public QAbstractListModel {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QVariantList items READ items WRITE setItems NOTIFY itemsChanged)
    Q_PROPERTY(QStringList keys MEMBER m_keys)

public:
    using QAbstractListModel::QAbstractListModel;

    int rowCount(const QModelIndex &parent = {}) const override { return parent.isValid() ? 0 : int(m_items.size()); }
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override { return {{Qt::UserRole, "modelData"}}; }

    QVariantList items() const { return m_items; }
    void setItems(const QVariantList &items);

signals:
    void itemsChanged();

private:
    QString keyOf(const QVariant &item) const;
    void removeMissing(const QStringList &keys);
    void insert(int row, const QVariantList &items, const QStringList &keys);
    void move(int from, int to);

    QStringList m_keys;
    QVariantList m_items;
    QStringList m_itemKeys;
    QStringList m_keyed;
};
