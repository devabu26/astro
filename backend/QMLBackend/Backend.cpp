

#include "Backend.h"
#include "NativeAalCamera.h"
#include "StorageWorker/StorageWorker.h"
#include "notifications/NotificationManager.h"

#include <QCoreApplication>
#include <QGuiApplication>
#include <QClipboard>
#include <QStandardPaths>
#include <QSettings>
#include <QDir>
#include <QFileInfo>
#include <QFile>
#include <QDebug>
#include <QDataStream>
#include <QUrl>
#include <cmath>
#include <algorithm>
#include <QUuid>
#include <QMap>
#include <QVariantMap>
#include <QList>
#include <QThread>
#include <QMetaObject>
#include <functional>
#include <QStringList>
#include <QAudioDeviceInfo>

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusReply>
#include <QDBusObjectPath>
#include <QDBusVariant>
#include <QDBusArgument>
#include <QDBusMetaType>

bool Backend::copyTextToClipboard(const QString &text)
{
    if (text.isEmpty() || !QGuiApplication::clipboard())
        return false;
    QGuiApplication::clipboard()->setText(text);
    return true;
}

#ifndef ASTRO_PLATFORM_UBUNTU_TOUCH
namespace {
const QString kDesktopPortalService =
    QStringLiteral("org.freedesktop.portal.Desktop");
const QString kDesktopPortalPath =
    QStringLiteral("/org/freedesktop/portal/desktop");
const QString kDesktopFileChooserInterface =
    QStringLiteral("org.freedesktop.portal.FileChooser");
const QString kDesktopRequestInterface =
    QStringLiteral("org.freedesktop.portal.Request");
}
#endif

void Backend::openDesktopFileDialog(
    const QString &requestId,
    const QString &title,
    bool multiple
)
{
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    emit desktopFileDialogFinished(
        requestId, false, QStringList(),
        QStringLiteral("Desktop file selection is unavailable on Ubuntu Touch")
    );
#else
    if (requestId.isEmpty()) {
        emit desktopFileDialogFinished(
            requestId, false, QStringList(),
            QStringLiteral("Invalid file chooser request")
        );
        return;
    }

    if (!m_desktopFileDialogRequestId.isEmpty()) {
        emit desktopFileDialogFinished(
            requestId, false, QStringList(),
            QStringLiteral("Another file chooser is already open")
        );
        return;
    }

    QVariantMap options;
    options.insert(QStringLiteral("multiple"), multiple);
    options.insert(QStringLiteral("modal"), true);
    options.insert(QStringLiteral("handle_token"),
                   QStringLiteral("astro_%1").arg(QUuid::createUuid().toString(QUuid::Id128)));

    QDBusMessage message = QDBusMessage::createMethodCall(
        kDesktopPortalService,
        kDesktopPortalPath,
        kDesktopFileChooserInterface,
        QStringLiteral("OpenFile")
    );
    message << QString() << title << options;

    m_desktopFileDialogRequestId = requestId;
    auto *watcher = new QDBusPendingCallWatcher(
        QDBusConnection::sessionBus().asyncCall(message), this
    );
    connect(watcher, &QDBusPendingCallWatcher::finished, this,
            [this, watcher, requestId]() {
        QDBusPendingReply<QDBusObjectPath> reply = *watcher;
        watcher->deleteLater();
        if (reply.isError()) {
            m_desktopFileDialogRequestId.clear();
            emit desktopFileDialogFinished(
                requestId, false, QStringList(), reply.error().message()
            );
            return;
        }

        const QString path = reply.value().path();
        if (path.isEmpty()) {
            m_desktopFileDialogRequestId.clear();
            emit desktopFileDialogFinished(
                requestId, false, QStringList(),
                QStringLiteral("The desktop portal returned an empty request path")
            );
            return;
        }

        m_desktopFileDialogRequestPath = path;
        const bool connected = QDBusConnection::sessionBus().connect(
            kDesktopPortalService, path, kDesktopRequestInterface,
            QStringLiteral("Response"), this,
            SLOT(onDesktopFileDialogResponse(uint,QVariantMap))
        );
        if (!connected) {
            m_desktopFileDialogRequestId.clear();
            m_desktopFileDialogRequestPath.clear();
            emit desktopFileDialogFinished(
                requestId, false, QStringList(),
                QStringLiteral("Could not listen for the desktop file chooser response")
            );
        }
    });
#endif
}

void Backend::saveDesktopFileDialog(
    const QString &requestId,
    const QString &title,
    const QString &suggestedName
)
{
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    emit desktopFileDialogFinished(
        requestId, false, QStringList(),
        QStringLiteral("Desktop file selection is unavailable on Ubuntu Touch")
    );
#else
    if (requestId.isEmpty() || !m_desktopFileDialogRequestId.isEmpty()) {
        emit desktopFileDialogFinished(
            requestId, false, QStringList(),
            QStringLiteral("Another file chooser is already open or the request is invalid")
        );
        return;
    }

    QVariantMap options;
    options.insert(QStringLiteral("modal"), true);
    options.insert(QStringLiteral("current_name"),
                   suggestedName.isEmpty()
                       ? QStringLiteral("Astro-encryption-keys.txt")
                       : suggestedName);
    options.insert(QStringLiteral("handle_token"),
                   QStringLiteral("astro_%1").arg(QUuid::createUuid().toString(QUuid::Id128)));

    QDBusMessage message = QDBusMessage::createMethodCall(
        kDesktopPortalService,
        kDesktopPortalPath,
        kDesktopFileChooserInterface,
        QStringLiteral("SaveFile")
    );
    message << QString() << title << options;

    m_desktopFileDialogRequestId = requestId;
    auto *watcher = new QDBusPendingCallWatcher(
        QDBusConnection::sessionBus().asyncCall(message), this
    );
    connect(watcher, &QDBusPendingCallWatcher::finished, this,
            [this, watcher, requestId]() {
        QDBusPendingReply<QDBusObjectPath> reply = *watcher;
        watcher->deleteLater();
        if (reply.isError()) {
            m_desktopFileDialogRequestId.clear();
            emit desktopFileDialogFinished(
                requestId, false, QStringList(), reply.error().message()
            );
            return;
        }

        const QString path = reply.value().path();
        if (path.isEmpty()) {
            m_desktopFileDialogRequestId.clear();
            emit desktopFileDialogFinished(
                requestId, false, QStringList(),
                QStringLiteral("The desktop portal returned an empty request path")
            );
            return;
        }

        m_desktopFileDialogRequestPath = path;
        const bool connected = QDBusConnection::sessionBus().connect(
            kDesktopPortalService, path, kDesktopRequestInterface,
            QStringLiteral("Response"), this,
            SLOT(onDesktopFileDialogResponse(uint,QVariantMap))
        );
        if (!connected) {
            m_desktopFileDialogRequestId.clear();
            m_desktopFileDialogRequestPath.clear();
            emit desktopFileDialogFinished(
                requestId, false, QStringList(),
                QStringLiteral("Could not listen for the desktop file chooser response")
            );
        }
    });
#endif
}

void Backend::onDesktopFileDialogResponse(
    uint response,
    const QVariantMap &results
)
{
#ifndef ASTRO_PLATFORM_UBUNTU_TOUCH
    QDBusConnection::sessionBus().disconnect(
        kDesktopPortalService, m_desktopFileDialogRequestPath,
        kDesktopRequestInterface, QStringLiteral("Response"), this,
        SLOT(onDesktopFileDialogResponse(uint,QVariantMap))
    );

    const QString requestId = m_desktopFileDialogRequestId;
    m_desktopFileDialogRequestId.clear();
    m_desktopFileDialogRequestPath.clear();

    QStringList urls;
    if (response == 0) {
        const QVariant uriList = results.value(QStringLiteral("uris"));
        if (uriList.isValid())
            urls = uriList.toStringList();

        if (urls.isEmpty()) {
            const QString uri = results.value(QStringLiteral("uri")).toString();
            if (!uri.isEmpty())
                urls.append(uri);
        }
    }

    emit desktopFileDialogFinished(
        requestId, response == 0, urls, QString()
    );
#else
    Q_UNUSED(response)
    Q_UNUSED(results)
#endif
}

namespace {

QString privacySettingsFilePath()
{
    const QString configPath =
        QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation);
    if (configPath.isEmpty())
        return QString();

    QDir directory(configPath);
    if (!directory.mkpath(QStringLiteral(".")))
        return QString();

    return directory.filePath(QStringLiteral("privacy.ini"));
}

} // namespace


bool Backend::onlySendToVerifiedUsers() const
{
    return m_onlySendToVerifiedUsers;
}

bool Backend::allowUnverifiedRtcDevices() const
{
    return m_allowUnverifiedRtcDevices;
}

void Backend::setAllowUnverifiedRtcDevices(bool enabled)
{
    if (m_allowUnverifiedRtcDevices == enabled)
        return;

    const QString path = privacySettingsFilePath();
    if (path.isEmpty()) {
        emit storageStatusChanged(
            QStringLiteral("Could not locate Astro privacy settings")
        );
        return;
    }

    QSettings settings(path, QSettings::IniFormat);
    settings.setValue(QStringLiteral("rtc/allowUnverifiedDevices"), enabled);
    settings.sync();
    if (settings.status() != QSettings::NoError) {
        emit storageStatusChanged(
            QStringLiteral("Could not save RTC device-trust preference")
        );
        return;
    }

    m_allowUnverifiedRtcDevices = enabled;
    emit allowUnverifiedRtcDevicesChanged();
    emit requestSetRtcAllowUnverifiedDevices(enabled);
    emit storageStatusChanged(
        enabled
            ? QStringLiteral("Compatibility enabled. Encrypted calls may exchange media keys with devices that are not owner-cross-signed.")
            : QStringLiteral("Strict device trust restored for encrypted calls.")
    );
    qWarning() << "ASTRO_RTC_E2EE: allow unverified devices set to" << enabled;
}

void Backend::setOnlySendToVerifiedUsers(bool enabled)
{
    if (m_onlySendToVerifiedUsers == enabled)
        return;

    const QString path = privacySettingsFilePath();
    if (path.isEmpty()) {
        emit storageStatusChanged(
            QStringLiteral("Could not locate Astro privacy settings")
        );
        return;
    }

    QSettings settings(path, QSettings::IniFormat);
    settings.setValue(QStringLiteral("encryption/onlySendToVerifiedUsers"), enabled);
    settings.sync();
    if (settings.status() != QSettings::NoError) {
        emit storageStatusChanged(
            QStringLiteral("Could not save encryption privacy preference")
        );
        return;
    }

    m_onlySendToVerifiedUsers = enabled;
    emit onlySendToVerifiedUsersChanged();
    emit storageStatusChanged(
        QStringLiteral("Encryption preference saved. Reconnect to Matrix for this change to take effect.")
    );
    qInfo() << "ASTRO_E2EE: only send to verified users set to" << enabled;
}

bool Backend::roomSendsReadReceipts(const QString &roomId) const
{
    const QString id = roomId.trimmed();
    if (id.isEmpty()) return true;
    const QString path = privacySettingsFilePath();
    if (path.isEmpty()) return true;
    QSettings settings(path, QSettings::IniFormat);
    return settings.value(QStringLiteral("readReceipts/") + id, true).toBool();
}

bool Backend::setRoomSendReadReceipts(const QString &roomId, bool enabled)
{
    const QString id = roomId.trimmed();
    if (id.isEmpty()) return false;
    const QString path = privacySettingsFilePath();
    if (path.isEmpty()) return false;
    QSettings settings(path, QSettings::IniFormat);
    settings.setValue(QStringLiteral("readReceipts/") + id, enabled);
    settings.sync();
    if (settings.status() != QSettings::NoError) {
        qWarning() << "ASTRO_READ_RECEIPTS: failed to save preference for" << id;
        return false;
    }
    qInfo() << "ASTRO_READ_RECEIPTS: public receipts" << (enabled ? "enabled" : "disabled") << "for" << id;
    return true;
}

Backend::~Backend()
{
    // Stop native libhybris capture before the Matrix worker is shut down.
    if (m_nativeRtcCamera)
        m_nativeRtcCamera->stop();

    if (m_storageThread && m_storageThread->isRunning()) {

        // Close Rust-side resources on the worker thread.
        // BlockingQueuedConnection ensures this finishes before
        // the worker thread is stopped.

        if (m_storageWorker) {
            QMetaObject::invokeMethod(
                m_storageWorker,
                "closeStorage",
                Qt::BlockingQueuedConnection
            );
        }

        m_storageThread->quit();
        m_storageThread->wait();
    }
}

// =============================================================
// General application status
// =============================================================


int Backend::rtcCameraResolutionWidth() const
{
    QSettings settings(rtcCameraSettingsFilePath(), QSettings::IniFormat);
    const int width = settings.value(QStringLiteral("camera/resolutionWidth"), 480).toInt();
    const int height = settings.value(QStringLiteral("camera/resolutionHeight"), 640).toInt();
    return validRtcCameraResolution(width, height) ? width : 480;
}

int Backend::rtcCameraResolutionHeight() const
{
    QSettings settings(rtcCameraSettingsFilePath(), QSettings::IniFormat);
    const int width = settings.value(QStringLiteral("camera/resolutionWidth"), 480).toInt();
    const int height = settings.value(QStringLiteral("camera/resolutionHeight"), 640).toInt();
    return validRtcCameraResolution(width, height) ? height : 640;
}

void Backend::setRtcCameraResolution(int width, int height)
{
    if (!validRtcCameraResolution(width, height)) {
        qWarning() << "ASTRO_RTC_CAMERA: refusing invalid saved resolution"
                   << width << "xtC<uoDwLpectedFileSize = 44 + pcmBytes;

    QFile existing(filePath);
    if (existing.open(QIODevice::ReadOnly)) {
        const bool valid = existing.size() == expectedFileSize &&
            existing.read(12).mid(0, 4) == QByteArrayLiteral("RIFF");
        existing.close();
        if (valid)
            return QUrl::fromLocalFile(filePath).toString();
    }

    QByteArray pcm(static_cast<int>(pcmBytes), '\0'return false;
    }

    const QDir directory(path);

    if (!directory.exists()) {
        return false;
    }

    // Current Matrix SDK sessions keep their session envelope and
    // encrypted room snapshot in the application data root. Version-3
    // SDK stores live below matrix-stores/<store_id>, so checking only the
    // legacy root-level SQLite files misses current installations.
    return
        QFileInfo::exists(directory.filePath(QStringLiteral("astro-session.bin")))
        || QFileInfo::exists(directory.filePath(QStringLiteral("astro-room-cache.bin")))
        || QFileInfo::exists(directory.filePath(QStringLiteral("matrix-sdk-state.sqlite3")))
        || QFileInfo::exists(directory.filePath(QStringLiteral("matrix-sdk-event-cache.sqlite3")))
        || QFileInfo::exists(directory.filePath(QStringLiteral("matrix-sdk-media.sqlite3")))
        || QFileInfo::exists(directory.filePath(QStringLiteral("matrix-sdk-crypto.sqlite3")));
}

// =============================================================
// Secret Service status diagnostic
// =============================================================


bool Backend::storageReady() const
{
    return m_storageReady;
}


int Backend::applicationState() const
{
    return m_applicationState;
}


void Backend::setStorageReady(bool ready)
{
    if (m_storageReady == ready) {
        return;
    }

    m_storageReady = ready;
    if (!ready) {
        m_matrixSessionActive = false;
    }

    emit storageReadyChanged();
}

QString Backend::rtcHangupToneUrl() const
{
    const QString cachePath =
        QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    if (cachePath.isEmpty())
        return QString();

    QDir directory(cachePath);
    if (!directory.mkpath(QStringLiteral(".")))
        return QString();

    const QString filePath =
        directory.filePath(QStringLiteral("rtc-hangup-v1.wav"));
    constexpr quint32 sampleRate = 48000;
    constexpr quint32 sampleCount = sampleRate * 35 / 100;
    constexpr quint32 pcmBytes = sampleCount * 2;
    constexpr qint64 expectedFileSize = 44 + pcmBytes;

    QFile existing(filePath);
    if (existing.open(QIODevice::ReadOnly)) {
        const bool valid = existing.size() == expectedFileSize &&
            existing.read(12).mid(0, 4) == QByteArrayLiteral("RIFF");
        existing.close();
        if (valid)
            return QUrl::fromLocalFile(filePath).toString();
    }

    QByteArray pcm(static_cast<int>(pcmBytes), '\0'