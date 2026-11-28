#pragma once

#include <QObject>
#include <QVariant>
#include <QVariantMap>
#include <QUrl>

class ThemeManager : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantMap values READ values NOTIFY themeChanged)
    Q_PROPERTY(QString themeName READ themeName NOTIFY themeChanged)

public:
    explicit ThemeManager(QObject *parent = nullptr);

    QVariantMap values() const;
    QString themeName() const;

    Q_INVOKABLE QVariant value(
        const QString &key,
        const QVariant &fallback = QVariant()
    ) const;
    Q_INVOKABLE bool loadTheme(const QUrl &url);
    Q_INVOKABLE QString lastError() const;

signals:
    void themeChanged();

private:
    QVariantMap m_values;
    QString m_themeName;
    QString m_lastError;

    void setDefaults();
};
