#include "rows.h"

#include <QHash>

QVariant Rows::data(const QModelIndex &index, int role) const {
    return index.isValid() && role == Qt::UserRole ? m_items.value(index.row()) : QVariant();
}

QString Rows::keyOf(const QVariant &item) const {
    const QVariantMap fields = item.toMap();
    QString key;
    for (const QString &name : m_keys)
        key += fields.value(name).toString() + QChar(0x1f);
    return key;
}

void Rows::setItems(const QVariantList &items) {
    if (m_keyed != m_keys) {
        m_keyed = m_keys;
        for (int row = 0; row < m_items.size(); ++row)
            m_itemKeys[row] = keyOf(m_items[row]);
    }
    QStringList keys;
    keys.reserve(items.size());
    for (const QVariant &item : items)
        keys << keyOf(item);
    removeMissing(keys);

    QHash<QString, int> left;
    for (const QString &key : std::as_const(m_itemKeys))
        ++left[key];
    for (int row = 0; row < items.size(); ++row) {
        if (left.value(keys[row]) == 0) {
            int end = row + 1;
            while (end < items.size() && left.value(keys[end]) == 0)
                ++end;
            insert(row, items.mid(row, end - row), keys.mid(row, end - row));
            row = end - 1;
            continue;
        }
        --left[keys[row]];
        if (m_itemKeys[row] != keys[row])
            move(int(m_itemKeys.indexOf(keys[row], row)), row);
        if (m_items[row] != items[row]) {
            m_items[row] = items[row];
            emit dataChanged(index(row), index(row));
        }
    }
    emit itemsChanged();
}

void Rows::removeMissing(const QStringList &keys) {
    QHash<QString, int> wanted;
    for (const QString &key : keys)
        ++wanted[key];
    QList<bool> stays;
    stays.reserve(m_itemKeys.size());
    for (const QString &key : std::as_const(m_itemKeys))
        stays << (wanted[key]-- > 0);
    for (int last = int(stays.size()) - 1; last >= 0; --last) {
        if (stays[last])
            continue;
        int first = last;
        while (first > 0 && !stays[first - 1])
            --first;
        beginRemoveRows({}, first, last);
        m_items.remove(first, last - first + 1);
        m_itemKeys.remove(first, last - first + 1);
        endRemoveRows();
        last = first;
    }
}

void Rows::insert(int row, const QVariantList &items, const QStringList &keys) {
    beginInsertRows({}, row, row + int(items.size()) - 1);
    m_items = m_items.mid(0, row) + items + m_items.mid(row);
    m_itemKeys = m_itemKeys.mid(0, row) + keys + m_itemKeys.mid(row);
    endInsertRows();
}

void Rows::move(int from, int to) {
    beginMoveRows({}, from, from, {}, to);
    m_items.move(from, to);
    m_itemKeys.move(from, to);
    endMoveRows();
}
