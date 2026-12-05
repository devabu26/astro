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
    Q_PROPERTY(QString platformProbeSummary READ platformProbeSummary NOTIFY changed)
    Q_PROPERTY(QString lomiriBearerHint READ lomiriBearerHint NOTIFY changed)
    Q_PROPERTY(bool wifiEnabled READ wifiEnabled NOTIFY changed)
    Q_PROPERTY(bool wifiEnabledKnown READ wifiEnabledKnown NOTIFY changed)
    Q_PROPERTY(bool modemAvailable READ modemAvailable NOTIFY changed)
    Q_PROPERTY(bool modemAvailableKnown READ modemAvailableKnown NOTIFY changed)
    Q_PROPERTY(bool flightMode READ flightMode NOTIFY changed)
    Q_PROPERTY(bool flightModeKnown READ flightModeKnown NOTIFY changed)
    Q_PROPERTY(bool wifiActive READ wifiActive NOTIFY changed)
    Q_PROPERTY(bool cellularActive READ cellularActive NOTIFY changed)

public:
    explicit NetworkDiagnostics(QObject *parent = nullptr);

    QString connectionType() const;
    bool networkAvailable() const;
    QString summary() const;
    QString activeBearers() const;
    QString platformStatus() const;
    QString platformProbeSummary() const;
    QString lomiriBearerHint() const;
    bool wifiEnabled() const;
    bool wifiEnabledKnown() const;
    bool modemAvailable() const;
    bool modemAvailableKnown() const;
    bool flightMode() const;
    bool flightModeKnown() const;
    bool wifiActive() const;
    bool cellularActive() const;

    Q_INVOKABLE void refreshDiagnostics();

signals:
    void changed();

private slots:
    void refresh();
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    void refreshPlatformStatus();
    void refreshWhatsUtConnectivity();
    void probeAlternativeApis();
    bool readPlatformBoolean(const QString &property, bool *value) const;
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
    QString m_platformProbeSummary = QStringLiteral("Not probed");
    QString m_lomiriBearerHint = QStringLiteral("Not checked");
    QString m_connectionType = QStringLiteral("unknown");
    QString m_summary = QStringLiteral("Checking network configuration");
    QString m_activeBearers;
    bool m_networkAvailable = false;
    bool m_wifiEnabled = false;
    bool m_wifiEnabledKnown = false;
    bool m_modemAvailable = false;
    bool m_modemAvailableKnown = false;
    bool m_flightMode = false;
    bool m_flightModeKnown = false;
    bool m_wifiActive = false;
    bool m_cellularActive = false;
    bool m_lomiriOnlineKnown = false;
    bool m_lomiriOnline = false;
    bool m_limitedBandwidthKnown = false;
    bool m_limitedBandwidth = false;

    static QString bearerName(QNetworkConfiguration::BearerType type);
    static bool isCellular(QNetworkConfiguration::BearerType type);
};
