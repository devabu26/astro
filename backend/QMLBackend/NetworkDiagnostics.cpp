#include "NetworkDiagnostics.h"

#include <QDebug>
#include <QNetworkInterface>
#include <QSet>
#include <QTimer>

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
    connect(&m_refreshTimer, &QTimer::timeout,
            this, &NetworkDiagnostics::refresh);
#ifndef ASTRO_PLATFORM_UBUNTU_TOUCH
    // Desktop builds have no Lomiri connectivity signal to notify us of link changes.
    m_refreshTimer.start(5000);
#endif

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

void NetworkDiagnostics::refresh()
{
    const QList<QNetworkInterface> interfaces = QNetworkInterface::allInterfaces();

    QSet<QString> bearerSet;
    QStringList bearerList;
    QStringList activeInterfaceNames;
    bool activeCellular = false;
    bool activeWifi = false;
    bool activeEthernet = false;
    int activeInterfaceCount = 0;

    for (const QNetworkInterface &interface : interfaces) {
        const QNetworkInterface::InterfaceFlags flags = interface.flags();
        if (!flags.testFlag(QNetworkInterface::IsUp)
            || !flags.testFlag(QNetworkInterface::IsRunning)
            || flags.testFlag(QNetworkInterface::IsLoopBack)
            || interface.addressEntries().isEmpty()) {
            continue;
        }

        ++activeInterfaceCount;
        const QString name = interface.name().toLower();
        activeInterfaceNames.append(interface.name());

        QString bearer = QStringLiteral("unknown");
        if (interface.type() == QNetworkInterface::Wifi
            || name.startsWith(QStringLiteral("wlan"))
            || name.startsWith(QStringLiteral("wl"))) {
            bearer = QStringLiteral("wifi");
            activeWifi = true;
        } else if (name.startsWith(QStringLiteral("rmnet"))
                   || name.startsWith(QStringLiteral("wwan"))
                   || name.startsWith(QStringLiteral("ccmni"))
                   || name.startsWith(QStringLiteral("pdp"))
                   || name.startsWith(QStringLiteral("ppp"))) {
            // Linux cellular data interfaces commonly use one of these prefixes.
            bearer = QStringLiteral("cellular");
            activeCellular = true;
        } else if (interface.type() == QNetworkInterface::Ethernet
                   || name.startsWith(QStringLiteral("eth"))
                   || name.startsWith(QStringLiteral("en"))) {
            bearer = QStringLiteral("ethernet");
            activeEthernet = true;
        }

        if (bearer == QStringLiteral("unknown")) {
            bearerList.append(QStringLiteral("unknown (%1)").arg(interface.name()));
        } else if (!bearerSet.contains(bearer)) {
            bearerSet.insert(bearer);
            bearerList.append(bearer);
        }
    }

    const bool interfaceOnline = activeInterfaceCount > 0;

#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    // Lomiri provides the system connectivity state. Interface enumeration is
    // used for transport details, not as a substitute for internet reachability.
    const bool online = m_platformStatus == QStringLiteral("online")
        ? true
        : (m_platformStatus == QStringLiteral("offline")
            || m_platformStatus == QStringLiteral("connecting")
            ? false
            : (m_lomiriOnlineKnown ? m_lomiriOnline : interfaceOnline));

    // LimitedBandwidth is only a fallback hint when no physical transport
    // could be identified; it does not prove that the link is Wi-Fi or cellular.
    if (bearerSet.isEmpty() && online && m_lomiriOnlineKnown
        && m_lomiriOnline && m_limitedBandwidthKnown) {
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
#else
    // Without a platform connectivity service, this is link availability,
    // not a guarantee that the interface can reach the public internet.
    const bool online = interfaceOnline;
#endif

    QString connection = QStringLiteral("unknown");
    const int knownTransportCount =
        (activeCellular ? 1 : 0) +
        (activeWifi ? 1 : 0) +
        (activeEthernet ? 1 : 0);
    if (knownTransportCount == 1) {
        if (activeCellular)
            connection = QStringLiteral("cellular");
        else if (activeWifi)
            connection = QStringLiteral("wifi");
        else
            connection = QStringLiteral("ethernet");
    }

    const bool wifiActive = activeWifi;
    const bool cellularActive = activeCellular;
    const QString bearers = bearerList.isEmpty()
        ? QStringLiteral("none")
        : bearerList.join(QStringLiteral(", "));
    const QString interfaceSummary = activeInterfaceNames.isEmpty()
        ? QStringLiteral("none")
        : activeInterfaceNames.join(QStringLiteral(", "));

#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    const QString summary = QStringLiteral(
        "Lomiri connectivity: status=%1; active interfaces=%2; interfaces=%3; detected bearers=%4"
    ).arg(m_platformStatus,
          QString::number(activeInterfaceCount),
          interfaceSummary,
          bearers);
#else
    const QString summary = QStringLiteral(
        "Active network interfaces=%1; interfaces=%2; detected bearers=%3"
    ).arg(QString::number(activeInterfaceCount),
          interfaceSummary,
          bearers);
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
