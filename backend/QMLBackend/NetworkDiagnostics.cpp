#include "NetworkDiagnostics.h"

#include <QDebug>
#include <QSet>

#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
#include <QDBusConnection>
#include <QDBusArgument>
#include <QDBusObjectPath>
#include <QDBusMessage>
#include <QDBusServiceWatcher>
#include <QDBusVariant>
#endif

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

#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    // Lomiri exposes authoritative system connectivity on the session bus.
    // Qt's bearer backend is retained for transport details and as a fallback.
    m_serviceWatcher = new QDBusServiceWatcher(
        QStringLiteral("com.lomiri.connectivity1"),
        QDBusConnection::sessionBus(),
        QDBusServiceWatcher::WatchForOwnerChange,
        this
    );
    connect(m_serviceWatcher, &QDBusServiceWatcher::serviceOwnerChanged,
            this, &NetworkDiagnostics::refreshPlatformStatus);

    QDBusConnection::sessionBus().connect(
        QStringLiteral("com.lomiri.connectivity1"),
        QStringLiteral("/com/lomiri/connectivity1/NetworkingStatus"),
        QStringLiteral("org.freedesktop.DBus.Properties"),
        QStringLiteral("PropertiesChanged"),
        this,
        SLOT(handlePlatformPropertiesChanged(QString,QVariantMap,QStringList))
    );
    refreshPlatformStatus();
    refreshWhatsUtConnectivity();
    probeAlternativeApis();
#endif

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

QString NetworkDiagnostics::platformStatus() const
{
    return m_platformStatus;
}

QString NetworkDiagnostics::platformProbeSummary() const
{
    return m_platformProbeSummary;
}

QString NetworkDiagnostics::lomiriBearerHint() const
{
    return m_lomiriBearerHint;
}

bool NetworkDiagnostics::wifiEnabled() const { return m_wifiEnabled; }
bool NetworkDiagnostics::wifiEnabledKnown() const { return m_wifiEnabledKnown; }
bool NetworkDiagnostics::modemAvailable() const { return m_modemAvailable; }
bool NetworkDiagnostics::modemAvailableKnown() const { return m_modemAvailableKnown; }
bool NetworkDiagnostics::flightMode() const { return m_flightMode; }
bool NetworkDiagnostics::flightModeKnown() const { return m_flightModeKnown; }
bool NetworkDiagnostics::wifiActive() const { return m_wifiActive; }
bool NetworkDiagnostics::cellularActive() const { return m_cellularActive; }

void NetworkDiagnostics::refreshDiagnostics()
{
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    refreshPlatformStatus();
    refreshWhatsUtConnectivity();
    probeAlternativeApis();
#endif
    m_manager.updateConfigurations();
    refresh();
}

#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
bool NetworkDiagnostics::readPlatformBoolean(
    const QString &property, bool *value) const
{
    QDBusMessage message = QDBusMessage::createMethodCall(
        QStringLiteral("com.lomiri.connectivity1"),
        QStringLiteral("/com/lomiri/connectivity1/NetworkingStatus"),
        QStringLiteral("org.freedesktop.DBus.Properties"),
        QStringLiteral("Get")
    );
    message << QStringLiteral("com.lomiri.connectivity1.NetworkingStatus")
            << property;

    const QDBusMessage reply =
        QDBusConnection::sessionBus().call(message, QDBus::Block, 1000);
    if (reply.type() != QDBusMessage::ReplyMessage
        || reply.arguments().isEmpty()) {
        qWarning().noquote()
            << "ASTRO_NETWORK_DIAGNOSTICS: Could not read"
            << property << ":" << reply.errorMessage();
        return false;
    }

    const QVariant unwrapped = qvariant_cast<QDBusVariant>(
        reply.arguments().constFirst()
    ).variant();
    if (!unwrapped.isValid() || unwrapped.type() != QVariant::Bool) {
        qWarning().noquote()
            << "ASTRO_NETWORK_DIAGNOSTICS: Unexpected type for"
            << property << ":" << unwrapped.typeName();
        return false;
    }

    *value = unwrapped.toBool();
    return true;
}

void NetworkDiagnostics::refreshPlatformStatus()
{
    bool value = false;
    const bool wifiKnown = readPlatformBoolean(QStringLiteral("WifiEnabled"), &value);
    const bool wifiEnabled = wifiKnown && value;
    value = false;
    const bool modemKnown = readPlatformBoolean(QStringLiteral("ModemAvailable"), &value);
    const bool modemAvailable = modemKnown && value;
    value = false;
    const bool flightKnown = readPlatformBoolean(QStringLiteral("FlightMode"), &value);
    const bool flightMode = flightKnown && value;

    const bool radioStateChanged =
        m_wifiEnabledKnown != wifiKnown ||
        (wifiKnown && m_wifiEnabled != wifiEnabled) ||
        m_modemAvailableKnown != modemKnown ||
        (modemKnown && m_modemAvailable != modemAvailable) ||
        m_flightModeKnown != flightKnown ||
        (flightKnown && m_flightMode != flightMode);

    m_wifiEnabledKnown = wifiKnown;
    m_wifiEnabled = wifiEnabled;
    m_modemAvailableKnown = modemKnown;
    m_modemAvailable = modemAvailable;
    m_flightModeKnown = flightKnown;
    m_flightMode = flightMode;

    QDBusMessage message = QDBusMessage::createMethodCall(
        QStringLiteral("com.lomiri.connectivity1"),
        QStringLiteral("/com/lomiri/connectivity1/NetworkingStatus"),
        QStringLiteral("org.freedesktop.DBus.Properties"),
        QStringLiteral("Get")
    );
    message << QStringLiteral("com.lomiri.connectivity1.NetworkingStatus")
            << QStringLiteral("Status");

    const QDBusMessage reply =
        QDBusConnection::sessionBus().call(message, QDBus::Block, 1000);

    QString status = QStringLiteral("unavailable");
    if (reply.type() == QDBusMessage::ReplyMessage
        && !reply.arguments().isEmpty()) {
        status = qvariant_cast<QDBusVariant>(
            reply.arguments().constFirst()
        ).variant().toString().toLower();
    } else {
        qWarning().noquote()
            << "ASTRO_NETWORK_DIAGNOSTICS: Could not read Lomiri connectivity status:"
            << reply.errorMessage();
    }

    if (status != QStringLiteral("online")
        && status != QStringLiteral("connecting")
        && status != QStringLiteral("offline")) {
        status = QStringLiteral("unavailable");
    }

    if (m_platformStatus != status) {
        m_platformStatus = status;
        refresh();
    } else if (radioStateChanged) {
        refresh();
    }
}

void NetworkDiagnostics::refreshWhatsUtConnectivity()
{
    bool online = false;
    bool limitedBandwidth = false;
    const bool onlineKnown = readPlatformBoolean(QStringLiteral("Online"), &online);
    const bool limitedBandwidthKnown =
        readPlatformBoolean(QStringLiteral("LimitedBandwidth"), &limitedBandwidth);

    const bool bearerInputsChanged =
        m_lomiriOnlineKnown != onlineKnown
        || (onlineKnown && m_lomiriOnline != online)
        || m_limitedBandwidthKnown != limitedBandwidthKnown
        || (limitedBandwidthKnown && m_limitedBandwidth != limitedBandwidth);

    m_lomiriOnlineKnown = onlineKnown;
    m_lomiriOnline = online;
    m_limitedBandwidthKnown = limitedBandwidthKnown;
    m_limitedBandwidth = limitedBandwidth;

    QString hint = QStringLiteral("Unknown (property unavailable)");
    if (onlineKnown) {
        if (!online) {
            hint = QStringLiteral("Offline");
        } else if (limitedBandwidthKnown) {
            hint = limitedBandwidth
                ? QStringLiteral("Mobile-like (WhatsUT heuristic)")
                : QStringLiteral("Wi-Fi-like (WhatsUT heuristic)");
        } else {
            hint = QStringLiteral("Online; bearer type unknown");
        }
    }

    const QString summary = QStringLiteral("Online=%1; LimitedBandwidth=%2; hint=%3")
        .arg(onlineKnown ? (online ? QStringLiteral("true") : QStringLiteral("false")) : QStringLiteral("unavailable"))
        .arg(limitedBandwidthKnown ? (limitedBandwidth ? QStringLiteral("true") : QStringLiteral("false")) : QStringLiteral("unavailable"))
        .arg(hint);

    if (m_lomiriBearerHint != summary) {
        m_lomiriBearerHint = summary;
        qInfo().noquote() << "ASTRO_NETWORK_DIAGNOSTICS: Lomiri bearer hint:" << summary;
        emit changed();
    }

    if (bearerInputsChanged)
        refresh();
}

void NetworkDiagnostics::probeAlternativeApis()
{
    QStringList results;

    const auto readBooleanProperty = [](const QDBusConnection &bus,
                                        const QString &service,
                                        const QString &path,
                                        const QString &interface,
                                        const QString &property,
                                        bool *value,
                                        QString *error) -> bool {
        QDBusMessage message = QDBusMessage::createMethodCall(
            service, path,
            QStringLiteral("org.freedesktop.DBus.Properties"),
            QStringLiteral("Get")
        );
        message << interface << property;
        const QDBusMessage reply = bus.call(message, QDBus::Block, 900);
        if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
            if (error)
                *error = reply.errorMessage().isEmpty()
                    ? QStringLiteral("no reply") : reply.errorMessage();
            return false;
        }
        const QVariant wrapped = reply.arguments().constFirst();
        const QVariant unwrapped = qvariant_cast<QDBusVariant>(wrapped).variant();
        if (unwrapped.isValid() && unwrapped.canConvert<bool>()) {
            *value = unwrapped.toBool();
            return true;
        }
        if (error)
            *error = QStringLiteral("unexpected reply type: %1").arg(QString::fromLatin1(unwrapped.typeName()));
        return false;
    };

    results << QStringLiteral("Lomiri bearer hint: %1").arg(m_lomiriBearerHint);

    bool value = false;
    QString error;
    if (readBooleanProperty(
            QDBusConnection::sessionBus(),
            QStringLiteral("com.lomiri.connectivity1"),
            QStringLiteral("/com/lomiri/connectivity1/Private"),
            QStringLiteral("com.lomiri.connectivity1.Private"),
            QStringLiteral("MobileDataEnabled"), &value, &error)) {
        results << QStringLiteral("Lomiri Private.MobileDataEnabled=%1")
                       .arg(value ? QStringLiteral("true") : QStringLiteral("false"));
    } else {
        results << QStringLiteral("Lomiri Private.MobileDataEnabled=unavailable (%1)").arg(error);
    }

    bool wwanEnabled = false;
    bool wwanHardwareEnabled = false;
    QString wwanError;
    QString hardwareError;
    const bool wwanKnown = readBooleanProperty(
        QDBusConnection::systemBus(),
        QStringLiteral("org.freedesktop.NetworkManager"),
        QStringLiteral("/org/freedesktop/NetworkManager"),
        QStringLiteral("org.freedesktop.NetworkManager"),
        QStringLiteral("WwanEnabled"), &wwanEnabled, &wwanError);
    const bool hardwareKnown = readBooleanProperty(
        QDBusConnection::systemBus(),
        QStringLiteral("org.freedesktop.NetworkManager"),
        QStringLiteral("/org/freedesktop/NetworkManager"),
        QStringLiteral("org.freedesktop.NetworkManager"),
        QStringLiteral("WwanHardwareEnabled"), &wwanHardwareEnabled, &hardwareError);
    if (wwanKnown) {
        results << QStringLiteral("NetworkManager.WwanEnabled=%1")
                       .arg(wwanEnabled ? QStringLiteral("true") : QStringLiteral("false"));
    } else {
        results << QStringLiteral("NetworkManager.WwanEnabled=unavailable (%1)").arg(wwanError);
    }
    if (hardwareKnown) {
        results << QStringLiteral("NetworkManager.WwanHardwareEnabled=%1")
                       .arg(wwanHardwareEnabled ? QStringLiteral("true") : QStringLiteral("false"));
    } else {
        results << QStringLiteral("NetworkManager.WwanHardwareEnabled=unavailable (%1)").arg(hardwareError);
    }

    QString ofonoResult = QStringLiteral("oFono unavailable");
    QDBusMessage getModems = QDBusMessage::createMethodCall(
        QStringLiteral("org.ofono"), QStringLiteral("/"),
        QStringLiteral("org.ofono.Manager"), QStringLiteral("GetModems")
    );
    const QDBusMessage modemsReply =
        QDBusConnection::systemBus().call(getModems, QDBus::Block, 900);
    if (modemsReply.type() == QDBusMessage::ReplyMessage
        && !modemsReply.arguments().isEmpty()) {
        const QDBusArgument array =
            modemsReply.arguments().constFirst().value<QDBusArgument>();
        QStringList modemStates;
        array.beginArray();
        while (!array.atEnd()) {
            QDBusObjectPath modemPath;
            QVariantMap modemProperties;
            array.beginStructure();
            array >> modemPath >> modemProperties;
            array.endStructure();

            QDBusMessage getProperties = QDBusMessage::createMethodCall(
                QStringLiteral("org.ofono"), modemPath.path(),
                QStringLiteral("org.ofono.ConnectionManager"),
                QStringLiteral("GetProperties")
            );
            const QDBusMessage propertiesReply =
                QDBusConnection::systemBus().call(getProperties, QDBus::Block, 900);
            if (propertiesReply.type() == QDBusMessage::ReplyMessage
                && !propertiesReply.arguments().isEmpty()) {
                const QVariantMap properties =
                    qdbus_cast<QVariantMap>(propertiesReply.arguments().constFirst());
                const QString powered = properties.contains(QStringLiteral("Powered"))
                    ? (properties.value(QStringLiteral("Powered")).toBool()
                        ? QStringLiteral("true") : QStringLiteral("false"))
                    : QStringLiteral("unknown");
                const QString attached = properties.contains(QStringLiteral("Attached"))
                    ? (properties.value(QStringLiteral("Attached")).toBool()
                        ? QStringLiteral("true") : QStringLiteral("false"))
                    : QStringLiteral("unknown");
                modemStates << QStringLiteral("%1 Powered=%2 Attached=%3")
                                   .arg(modemPath.path(), powered, attached);
            } else {
                modemStates << QStringLiteral("%1 ConnectionManager denied/unavailable (%2)")
                                   .arg(modemPath.path(), propertiesReply.errorMessage());
            }
        }
        ofonoResult = modemStates.isEmpty()
            ? QStringLiteral("oFono returned no modems")
            : QStringLiteral("oFono: ") + modemStates.join(QStringLiteral("; "));
    } else {
        ofonoResult = QStringLiteral("oFono Manager.GetModems unavailable (%1)")
                          .arg(modemsReply.errorMessage());
    }
    results << ofonoResult;

    m_platformProbeSummary = results.join(QStringLiteral("\n"));
    qInfo().noquote() << "ASTRO_NETWORK_DIAGNOSTICS: API probes:\n"
                      << m_platformProbeSummary;
    emit changed();
}

void NetworkDiagnostics::handlePlatformPropertiesChanged(
    const QString &interface,
    const QVariantMap &changedProperties,
    const QStringList &invalidatedProperties)
{
    if (interface == QStringLiteral("com.lomiri.connectivity1.NetworkingStatus")) {
        const bool whatsUtPropertiesChanged =
            changedProperties.contains(QStringLiteral("Online"))
            || changedProperties.contains(QStringLiteral("LimitedBandwidth"))
            || invalidatedProperties.contains(QStringLiteral("Online"))
            || invalidatedProperties.contains(QStringLiteral("LimitedBandwidth"));

        if (changedProperties.contains(QStringLiteral("Status"))
            || changedProperties.contains(QStringLiteral("WifiEnabled"))
            || changedProperties.contains(QStringLiteral("ModemAvailable"))
            || changedProperties.contains(QStringLiteral("FlightMode"))
            || whatsUtPropertiesChanged
            || !invalidatedProperties.isEmpty()) {
            refreshPlatformStatus();
        }

        if (whatsUtPropertiesChanged)
            refreshWhatsUtConnectivity();
    }
}
#endif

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
    const bool bearerOnline = m_manager.isOnline();
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    const bool online = m_platformStatus == QStringLiteral("online")
        ? true
        : (m_platformStatus == QStringLiteral("offline")
            || m_platformStatus == QStringLiteral("connecting")
            ? false
            : (m_lomiriOnlineKnown ? m_lomiriOnline : bearerOnline));
#else
    const bool online = bearerOnline;
#endif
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

    // If Qt's bearer plugin exposes no usable transport, fall back to the
    // public Lomiri properties used by WhatsUT. LimitedBandwidth is only a
    // heuristic: an unrestricted Ethernet/VPN connection may look Wi-Fi-like.
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    bool hasQtTransport = false;
    for (const QString &bearer : bearerSet) {
        if (bearer != QStringLiteral("unknown")) {
            hasQtTransport = true;
            break;
        }
    }
    if (!hasQtTransport && m_platformStatus == QStringLiteral("online")
        && m_lomiriOnlineKnown && m_lomiriOnline && m_limitedBandwidthKnown) {
        if (m_limitedBandwidth) {
            activeCellular = true;
            bearerSet.insert(QStringLiteral("cellular"));
            bearerList.append(QStringLiteral("cellular (Lomiri heuristic)"));
        } else {
            activeWifi = true;
            bearerSet.insert(QStringLiteral("wifi"));
            bearerList.append(QStringLiteral("wifi (Lomiri heuristic)"));
        }
    }
#endif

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

    const bool wifiActive = activeWifi;
    const bool cellularActive = activeCellular;

    const QString bearers = bearerList.isEmpty()
        ? QStringLiteral("none")
        : bearerList.join(QStringLiteral(", "));
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    const QString summary = QStringLiteral(
        "Lomiri connectivity: status=%1; Qt bearer manager: bearerOnline=%2, default=%3, active=%4, configurations=%5"
    ).arg(m_platformStatus,
          bearerOnline ? QStringLiteral("yes") : QStringLiteral("no"),
          defaultBearer, bearers, QString::number(active.size()));
#else
    const QString summary = QStringLiteral(
        "Qt bearer manager: bearerOnline=%1, default=%2, active=%3, configurations=%4"
    ).arg(bearerOnline ? QStringLiteral("yes") : QStringLiteral("no"),
          defaultBearer, bearers, QString::number(active.size()));
#endif

    const bool changedState =
        m_networkAvailable != online ||
        m_connectionType != connection ||
        m_activeBearers != bearers ||
        m_summary != summary ||
        m_wifiActive != wifiActive ||
        m_cellularActive != cellularActive;

    m_networkAvailable = online;
    m_connectionType = connection;
    m_activeBearers = bearers;
    m_summary = summary;
    m_wifiActive = wifiActive;
    m_cellularActive = cellularActive;

    if (changedState) {
        qInfo().noquote() << "ASTRO_NETWORK_DIAGNOSTICS:" << m_summary;
        emit changed();
    }
}
