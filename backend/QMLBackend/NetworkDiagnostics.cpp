#include "NetworkDiagnostics.h"

#include <QDebug>
#include <QSet>

NetworkDiagnostics::NetworkDiagnostics(QObject *parent)
    : QObject(parent)
{
    connect(&m_manager, &QNetworkConfigurationManager::configurationAdded,
            this, &NetworkDiagnostics::refresh);
    connect(&m_manager, &QNetworkConfigurationManager::configurationChanged,
            this, &NetworkDiagnostics::refresh);
    connect(&m_manager, &QNetworkConfigurationManager::configurationRemoved,
            this, &NetworkDiagnostics::refresh);
    connect(&m_manager, &QNetworkConfigurationManager::onlineStateChanged,
            this, &NetworkDiagnostics::refresh);
    connect(&m_manager, &QNetworkConfigurationManager::updateCompleted,
            this, &NetworkDiagnostics::refresh);

    refresh();
    // Ask the platform bearer backend for a fresh configuration snapshot.
    // This is diagnostic only: it does not open a network session.
    m_manager.updateConfigurations();
}

QString NetworkDiagnostics::connectionType() const
{
    return m_connectionType;
}

bool NetworkDiagnostics::networkAvailable() const
{
    return m_networkAvailable;
}

QString NetworkDiagnostics::summary() const
{
    return m_summary;
}

QString NetworkDiagnostics::activeBearers() const
{
    return m_activeBearers;
}

bool NetworkDiagnostics::isCellular(QNetworkConfiguration::BearerType type)
{
    switch (type) {
    case QNetworkConfiguration::Bearer2G:
    case QNetworkConfiguration::BearerCDMA2000:
    case QNetworkConfiguration::BearerWCDMA:
    case QNetworkConfiguration::BearerHSPA:
    case QNetworkConfiguration::BearerEVDO:
    case QNetworkConfiguration::BearerLTE:
    case QNetworkConfiguration::Bearer3G:
    case QNetworkConfiguration::Bearer4G:
        return true;
    default:
        return false;
    }
}

QString NetworkDiagnostics::bearerName(QNetworkConfiguration::BearerType type)
{
    switch (type) {
    case QNetworkConfiguration::BearerEthernet:
        return QStringLiteral("ethernet");
    case QNetworkConfiguration::BearerWLAN:
        return QStringLiteral("wifi");
    case QNetworkConfiguration::Bearer2G:
    case QNetworkConfiguration::BearerCDMA2000:
    case QNetworkConfiguration::BearerWCDMA:
    case QNetworkConfiguration::BearerHSPA:
    case QNetworkConfiguration::BearerEVDO:
    case QNetworkConfiguration::BearerLTE:
    case QNetworkConfiguration::Bearer3G:
    case QNetworkConfiguration::Bearer4G:
        return QStringLiteral("cellular");
    case QNetworkConfiguration::BearerBluetooth:
        return QStringLiteral("bluetooth");
    case QNetworkConfiguration::BearerWiMAX:
        return QStringLiteral("wimax");
    default:
        return QStringLiteral("unknown");
    }
}

void NetworkDiagnostics::refresh()
{
    const bool online = m_manager.isOnline();
    const QNetworkConfiguration defaultConfig = m_manager.defaultConfiguration();
    const QList<QNetworkConfiguration> active =
        m_manager.allConfigurations(QNetworkConfiguration::Active);

    QSet<QString> bearerSet;
    QStringList bearerList;
    bool activeCellular = false;
    bool activeWifi = false;
    bool activeEthernet = false;

    for (const QNetworkConfiguration &config : active) {
        if (!config.isValid())
            continue;

        // Service networks group their actual access points. Inspect the
        // children too, rather than treating the group as an unknown bearer.
        const QList<QNetworkConfiguration> candidates =
            config.type() == QNetworkConfiguration::ServiceNetwork
                ? config.children()
                : QList<QNetworkConfiguration>{config};

        for (const QNetworkConfiguration &candidate : candidates) {
            if (!candidate.isValid())
                continue;
            const QString bearer = bearerName(candidate.bearerType());
            if (!bearerSet.contains(bearer)) {
                bearerSet.insert(bearer);
                bearerList.append(bearer);
            }
            activeCellular = activeCellular || isCellular(candidate.bearerType());
            activeWifi = activeWifi ||
                candidate.bearerType() == QNetworkConfiguration::BearerWLAN;
            activeEthernet = activeEthernet ||
                candidate.bearerType() == QNetworkConfiguration::BearerEthernet;
        }
    }

    QString connection = QStringLiteral("unknown");
    QString defaultBearer = QStringLiteral("unknown");
    if (defaultConfig.isValid()) {
        const QList<QNetworkConfiguration> candidates =
            defaultConfig.type() == QNetworkConfiguration::ServiceNetwork
                ? defaultConfig.children()
                : QList<QNetworkConfiguration>{defaultConfig};

        // For a service network, the first child is the platform's highest
        // priority access point.
        for (const QNetworkConfiguration &candidate : candidates) {
            if (!candidate.isValid())
                continue;
            const QString bearer = bearerName(candidate.bearerType());
            if (bearer != QStringLiteral("unknown")) {
                defaultBearer = bearer;
                break;
            }
        }
        if (defaultConfig.state().testFlag(QNetworkConfiguration::Active))
            connection = defaultBearer;
    }

    // Some bearer plugins do not expose a default configuration. In that
    // case report the only active transport, but remain conservative when
    // multiple transports are active and the default cannot be identified.
    if (connection == QStringLiteral("unknown")) {
        const int knownCount =
            (activeCellular ? 1 : 0) +
            (activeWifi ? 1 : 0) +
            (activeEthernet ? 1 : 0);
        if (knownCount == 1) {
            if (activeCellular)
                connection = QStringLiteral("cellular");
            else if (activeWifi)
                connection = QStringLiteral("wifi");
            else if (activeEthernet)
                connection = QStringLiteral("ethernet");
        }
    }

    const QString bearers = bearerList.isEmpty()
        ? QStringLiteral("none")
        : bearerList.join(QStringLiteral(", "));
    const QString summary = QStringLiteral(
        "Qt bearer manager: bearerOnline=%1, default=%2, active=%3, configurations=%4"
    ).arg(online ? QStringLiteral("yes") : QStringLiteral("no"),
          defaultBearer, bearers, QString::number(active.size()));

    const bool changedState =
        m_networkAvailable != online ||
        m_connectionType != connection ||
        m_activeBearers != bearers ||
        m_summary != summary;

    m_networkAvailable = online;
    m_connectionType = connection;
    m_activeBearers = bearers;
    m_summary = summary;

    if (changedState) {
        qInfo().noquote() << "ASTRO_NETWORK_DIAGNOSTICS:" << m_summary;
        emit changed();
    }
}
