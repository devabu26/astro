#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QNetworkConfiguration>
#include <QNetworkConfigurationManager>

#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
#include <QDBusServiceWatcher>
#endif

class NetworkDiagnostics : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString connectionType READ connectionType NOTIFY changed)
    Q_PROPERTY(bool networkAvailable READ networkAvailable NOTIFY changed)
    Q_PROPERTY(QString summary READ summary NOTIFY changed)
    Q_PROPERTY(QString activeBearers READ activeBearers NOTIFY changed)
    Q_PROPERTY(QString platformStatus READ platformStatus NOTIFY changed)

public:
    explicit NetworkDiagnostics(QObject *parent = nullptr);

    QString connectionType() const;
    bool networkAvailable() const;
    QString summary() const;
    QString activeBearers() const;
    QString platformStatus() const;

signals:
    void changed();

private slots:
    void refresh();
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    void refreshPlatformStatus();
    void handlePlatformPropertiesChanged(
        const QString &interface,
        const QVariantMap &changedProperties,
        const QStringList &invalidatedProperties
    );
#endif

private:
    QNetworkConfigurationManager m_manager;
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    QDBusServiceWatcher *m_serviceWatcher = nullptr;
#endif
    QString m_platformStatus = QStringLiteral("not-applicable");
    QString m_connectionType = QStringLiteral("unknown");
    QString m_summary = QStringLiteral("Checking network configuration");
    QString m_activeBearers;
    bool m_networkAvailable = false;

    static QString bearerName(QNetworkConfiguration::BearerType type);
    static bool isCellular(QNetworkConfiguration::BearerType type);
};
