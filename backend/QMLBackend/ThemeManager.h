#pragma once

#include <QObject>
#include <QVariant>
#include <QVariantMap>
#include <QUrl>
#include <QStringList>

class ThemeManager : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantMap values READ values NOTIFY themeChanged)
    Q_PROPERTY(QString themeName READ themeName NOTIFY themeChanged)
    Q_PROPERTY(QString themeId READ themeId NOTIFY themeChanged)
    Q_PROPERTY(bool randomThemeEnabled READ randomThemeEnabled NOTIFY themeChanged)
    Q_PROPERTY(QStringList availableThemeNames READ availableThemeNames NOTIFY themesChanged)
    Q_PROPERTY(QStringList availableThemeIds READ availableThemeIds NOTIFY themesChanged)
    Q_PROPERTY(int selectedThemeIndex READ selectedThemeIndex NOTIFY themeChanged)

public:
    explicit ThemeManager(QObject *parent = nullptr);

    QVariantMap values() const;
    QString themeName() const;
    QString themeId() const;
    bool randomThemeEnabled() const;
    QStringList availableThemeNames() const;
    QStringList availableThemeIds() const;
    int selectedThemeIndex() const;

    Q_INVOKABLE QVariant value(
        const QString &key,
        const QVariant &fallback = QVariant()
    ) const;
    Q_INVOKABLE void setThemeDirectory(const QUrl &url);
    Q_INVOKABLE bool selectTheme(const QString &id);
    Q_INVOKABLE bool loadTheme(const QUrl &url);
    Q_INVOKABLE QString lastError() const;

signals:
    void themeChanged();
    void themesChanged();

private:
    QVariantMap m_values;
    QString m_themeName;
    QString m_themeId;
    QString m_lastError;
    QString m_themeDirectory;
    QStringList m_themeIds;
    QStringList m_themeNames;
    bool m_randomThemeEnabled = false;

    void setDefaults();
    void discoverThemes();
    void updateLauncherIcon();
};
