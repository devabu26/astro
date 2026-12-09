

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

QString rtcCameraSettingsFilePath()
{
    const QString configPath =
        QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation);
    if (configPath.isEmpty())
        return QString();

    QDir directory(configPath);
    if (!directory.mkpath(QStringLiteral(".")))
        return QString();

    return directory.filePath(QStringLiteral("camera.ini"));
}

bool validRtcCameraResolution(int width, int height)
{
    return width >= 2 && height >= 2 &&
        width <= 1920 && height <= 1920 &&
        (width & 1) == 0 && (height & 1) == 0 &&
        qint64(width) * height <= 1920LL * 1920LL;
}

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

QString rtcAudioSettingsFilePath()
{
    const QString configPath =
        QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation);
    if (configPath.isEmpty())
        return QString();

    QDir directory(configPath);
    if (!directory.mkpath(QStringLiteral(".")))
        return QString();

    return directory.filePath(QStringLiteral("audio.ini"));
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
                   << width << "x" << height;
        return;
    }

    const QString settingsPath = rtcCameraSettingsFilePath();
    if (settingsPath.isEmpty()) {
        qWarning() << "ASTRO_RTC_CAMERA: could not resolve persistent settings path";
        return;
    }

    QSettings settings(settingsPath, QSettings::IniFormat);
    settings.setValue(QStringLiteral("camera/resolutionWidth"), width);
    settings.setValue(QStringLiteral("camera/resolutionHeight"), height);
    settings.sync();
    if (settings.status() != QSettings::NoError) {
        qWarning() << "ASTRO_RTC_CAMERA: failed to persist resolution"
                   << width << "x" << height
                   << "settingsStatus:" << static_cast<int>(settings.status());
        return;
    }

    qInfo() << "ASTRO_RTC_CAMERA: persisted outgoing resolution"
            << width << "x" << height
            << "path:" << settingsPath;
}

qreal Backend::rtcMicrophoneGain() const
{
    QSettings settings(rtcAudioSettingsFilePath(), QSettings::IniFormat);
    const qreal gain = settings.value(QStringLiteral("microphone/gain"), 1.0).toReal();
    return qBound<qreal>(0.0, gain, 1.5);
}

void Backend::setRtcMicrophoneGain(qreal gain)
{
    if (!std::isfinite(gain))
        return;
    gain = qBound<qreal>(0.0, gain, 1.5);
    const QString settingsPath = rtcAudioSettingsFilePath();
    if (settingsPath.isEmpty()) {
        qWarning() << "ASTRO_MICROPHONE_GAIN: could not locate audio settings";
        return;
    }
    QSettings settings(settingsPath, QSettings::IniFormat);
    settings.setValue(QStringLiteral("microphone/gain"), gain);
    settings.sync();
    if (settings.status() != QSettings::NoError) {
        qWarning() << "ASTRO_MICROPHONE_GAIN: failed to persist gain" << gain;
        return;
    }
    emit requestSetRtcMicrophoneGain(gain);
    qInfo() << "ASTRO_MICROPHONE_GAIN: saved outgoing gain" << gain;
}

QStringList Backend::rtcMicrophoneDevices() const
{
    QStringList devices;
    devices.append(QStringLiteral("Default (system microphone)"));
    const QList<QAudioDeviceInfo> inputs = QAudioDeviceInfo::availableDevices(QAudio::AudioInput);
    for (const QAudioDeviceInfo &device : inputs) {
        const QString name = device.deviceName().trimmed();
        if (!name.isEmpty() && !devices.contains(name))
            devices.append(name);
    }
    return devices;
}

QString Backend::rtcMicrophoneDevice() const
{
    QSettings settings(rtcAudioSettingsFilePath(), QSettings::IniFormat);
    const QString savedName = settings.value(QStringLiteral("microphone/deviceName")).toString();
    if (savedName.isEmpty() || !rtcMicrophoneDevices().contains(savedName))
        return QString();
    return savedName;
}

void Backend::setRtcMicrophoneDevice(const QString &deviceName)
{
    const QString name = deviceName.trimmed();
    if (!name.isEmpty() && !rtcMicrophoneDevices().contains(name)) {
        qWarning() << "ASTRO_MICROPHONE_DEVICE: refusing unavailable input device" << name;
        return;
    }
    const QString settingsPath = rtcAudioSettingsFilePath();
    if (settingsPath.isEmpty()) return;
    QSettings settings(settingsPath, QSettings::IniFormat);
    settings.setValue(QStringLiteral("microphone/deviceName"), name);
    settings.sync();
    if (settings.status() != QSettings::NoError) {
        qWarning() << "ASTRO_MICROPHONE_DEVICE: failed to persist input device" << name;
        return;
    }
    emit requestSetRtcMicrophoneDevice(name);
    qInfo() << "ASTRO_MICROPHONE_DEVICE: saved input device" << (name.isEmpty() ? QStringLiteral("system default") : name);
}



QString Backend::rtcRingbackToneUrl() const
{
    const QString cachePath =
        QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    if (cachePath.isEmpty()) {
        qWarning() << "ASTRO_CALL_RINGBACK: CacheLocation is empty"
                   << "applicationName:" << QCoreApplication::applicationName()
                   << "applicationDirPath:" << QCoreApplication::applicationDirPath();
        return QString();
    }

    QDir directory(cachePath);
    if (!directory.mkpath(QStringLiteral("."))) {
        qWarning() << "ASTRO_CALL_RINGBACK: could not create cache directory"
                   << cachePath
                   << "exists:" << QFileInfo::exists(cachePath)
                   << "parentWritable:" << QFileInfo(QFileInfo(cachePath).absolutePath()).isWritable();
        return QString();
    }

    const QFileInfo directoryInfo(cachePath);
    if (!directoryInfo.isDir() || !directoryInfo.isWritable()) {
        qWarning() << "ASTRO_CALL_RINGBACK: cache directory is not writable"
                   << cachePath
                   << "isDir:" << directoryInfo.isDir()
                   << "isWritable:" << directoryInfo.isWritable();
        return QString();
    }

    const QString filePath =
        directory.filePath(QStringLiteral("rtc-ringback.wav"));
    constexpr quint32 sampleRate = 48000;
    constexpr quint32 sampleCount = sampleRate * 3;
    constexpr quint32 pcmBytes = sampleCount * 2;
    constexpr qint64 expectedFileSize = 44 + pcmBytes;

    QFile existing(filePath);
    if (existing.open(QIODevice::ReadOnly)) {
        const bool correctSize = existing.size() == expectedFileSize;
        const QByteArray header = existing.read(12);
        const bool validHeader =
            header.size() == 12 &&
            header.mid(0, 4) == QByteArrayLiteral("RIFF") &&
            header.mid(8, 4) == QByteArrayLiteral("WAVE");
        if (correctSize && validHeader) {
            existing.close();
            qDebug() << "ASTRO_CALL_RINGBACK: using cached WAV"
                     << filePath << "bytes:" << expectedFileSize;
            return QUrl::fromLocalFile(filePath).toString();
        }

        qWarning() << "ASTRO_CALL_RINGBACK: cached WAV is invalid; regenerating"
                   << filePath
                   << "bytes:" << existing.size()
                   << "expectedBytes:" << expectedFileSize
                   << "validHeader:" << validHeader;
        existing.close();
    } else if (QFileInfo::exists(filePath)) {
        qWarning() << "ASTRO_CALL_RINGBACK: existing WAV cannot be opened"
                   << filePath << existing.errorString()
                   << "error:" << existing.error();
    }

    QByteArray pcm;
    pcm.resize(static_cast<int>(pcmBytes));
    auto *samples = reinterpret_cast<qint16 *>(pcm.data());

    // Australian-style ringback cadence: 400 ms on, 200 ms off,
    // 400 ms on, then 2 seconds of silence.
    constexpr quint32 firstEnd = sampleRate * 2 / 5;
    constexpr quint32 secondStart = sampleRate * 3 / 5;
    constexpr quint32 secondEnd = sampleRate;
    constexpr quint32 fadeSamples = sampleRate / 200;

    for (quint32 i = 0; i < sampleCount; ++i) {
        const bool toneOn = i < firstEnd ||
            (i >= secondStart && i < secondEnd);
        if (!toneOn) {
            samples[i] = 0;
            continue;
        }

        const quint32 pulsePosition =
            i < firstEnd ? i : i - secondStart;
        const quint32 pulseLength = firstEnd;
        const quint32 edgeDistance =
            std::min(pulsePosition, pulseLength - 1 - pulsePosition);
        const double envelope = std::min(
            1.0,
            static_cast<double>(edgeDistance) /
                static_cast<double>(fadeSamples)
        );
        const double phase =
            2.0 * 3.14159265358979323846 * 400.0 *
            static_cast<double>(i) / static_cast<double>(sampleRate);
        samples[i] = static_cast<qint16>(
            std::sin(phase) * 6000.0 * envelope
        );
    }

    QFile file(filePath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        qWarning() << "ASTRO_CALL_RINGBACK: cannot open WAV for writing"
                   << filePath << file.errorString()
                   << "error:" << file.error();
        return QString();
    }

    auto writeExact = [&file, &filePath](const char *data, qint64 length,
                                         const char *section) -> bool {
        const qint64 written = file.write(data, length);
        if (written != length) {
            qWarning() << "ASTRO_CALL_RINGBACK: WAV write failed"
                       << "section:" << section
                       << "path:" << filePath
                       << "expectedBytes:" << length
                       << "writtenBytes:" << written
                       << "error:" << file.errorString()
                       << "errorCode:" << file.error();
            return false;
        }
        return true;
    };

    bool writeOk = writeExact("RIFF", 4, "RIFF header");
    QDataStream stream(&file);
    stream.setByteOrder(QDataStream::LittleEndian);

    if (writeOk) {
        stream << static_cast<quint32>(36 + pcmBytes);
        writeOk = stream.status() == QDataStream::Ok;
    }
    if (writeOk)
        writeOk = writeExact("WAVEfmt ", 8, "WAVE/fmt header");
    if (writeOk) {
        stream << static_cast<quint32>(16)
               << static_cast<quint16>(1)
               << static_cast<quint16>(1)
               << sampleRate
               << static_cast<quint32>(sampleRate * 2)
               << static_cast<quint16>(2)
               << static_cast<quint16>(16);
        writeOk = stream.status() == QDataStream::Ok;
    }
    if (writeOk)
        writeOk = writeExact("data", 4, "data header");
    if (writeOk) {
        stream << pcmBytes;
        writeOk = stream.status() == QDataStream::Ok;
    }
    if (writeOk)
        writeOk = writeExact(pcm.constData(), pcm.size(), "PCM payload");

    if (!writeOk) {
        if (stream.status() != QDataStream::Ok) {
            qWarning() << "ASTRO_CALL_RINGBACK: WAV header stream failed"
                       << filePath << "streamStatus:" << stream.status()
                       << "fileError:" << file.errorString()
                       << "fileErrorCode:" << file.error();
        }
        file.close();
        if (!file.remove()) {
            qWarning() << "ASTRO_CALL_RINGBACK: could not remove incomplete WAV"
                       << filePath << file.errorString();
        }
        return QString();
    }

    if (!file.flush()) {
        qWarning() << "ASTRO_CALL_RINGBACK: flushing WAV failed"
                   << filePath << file.errorString()
                   << "error:" << file.error();
        file.close();
        file.remove();
        return QString();
    }

    const qint64 writtenSize = file.size();
    file.close();
    if (writtenSize != expectedFileSize) {
        qWarning() << "ASTRO_CALL_RINGBACK: generated WAV has unexpected size"
                   << filePath
                   << "bytes:" << writtenSize
                   << "expectedBytes:" << expectedFileSize;
        QFile::remove(filePath);
        return QString();
    }

    QFile verification(filePath);
    if (!verification.open(QIODevice::ReadOnly)) {
        qWarning() << "ASTRO_CALL_RINGBACK: generated WAV cannot be reopened"
                   << filePath << verification.errorString()
                   << "error:" << verification.error();
        QFile::remove(filePath);
        return QString();
    }
    const QByteArray finalHeader = verification.read(44);
    const bool validFinalHeader =
        finalHeader.size() == 44 &&
        finalHeader.mid(0, 4) == QByteArrayLiteral("RIFF") &&
        finalHeader.mid(8, 4) == QByteArrayLiteral("WAVE") &&
        finalHeader.mid(36, 4) == QByteArrayLiteral("data");
    verification.close();

    if (!validFinalHeader) {
        qWarning() << "ASTRO_CALL_RINGBACK: generated WAV header failed verification"
                   << filePath
                   << "headerBytes:" << finalHeader.size();
        QFile::remove(filePath);
        return QString();
    }

    qDebug() << "ASTRO_CALL_RINGBACK: generated WAV successfully"
             << filePath
             << "bytes:" << writtenSize
             << "sampleRate:" << sampleRate
             << "durationMs:" << 3000;

    return QUrl::fromLocalFile(filePath).toString();
}

QString Backend::status() const
{
    const char *rustStatus = astro_get_status();

    if (!rustStatus) {
        return QStringLiteral(
            "Astro Rust backend returned no status!"
        );
    }

    return QString::fromUtf8(rustStatus);
}

// =============================================================
// RTC connection tone
// =============================================================

QString Backend::rtcConnectionToneUrl() const
{
    const QString cachePath =
        QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    if (cachePath.isEmpty())
        return QString();

    QDir directory(cachePath);
    if (!directory.mkpath(QStringLiteral(".")))
        return QString();

    const QString filePath =
        directory.filePath(QStringLiteral("rtc-connected-v2.wav"));
    constexpr quint32 sampleRate = 48000;
    constexpr quint32 sampleCount = sampleRate / 2;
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

    QByteArray pcm(static_cast<int>(pcmBytes), '\0');
    auto *samples = reinterpret_cast<qint16 *>(pcm.data());
    constexpr quint32 fadeSamples = sampleRate / 100;
    for (quint32 i = 0; i < sampleCount; ++i) {
        const double frequency = i < sampleRate * 15 / 100 ? 622.0 : 784.0;
        const quint32 edge = std::min(i, sampleCount - 1 - i);
        const double envelope = std::min(
            1.0, static_cast<double>(edge) / fadeSamples
        );
        const double phase = 2.0 * 3.14159265358979323846 *
            frequency * static_cast<double>(i) / sampleRate;
        samples[i] = static_cast<qint16>(
            std::sin(phase) * 5000.0 * envelope
        );
    }

    QFile file(filePath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return QString();

    QDataStream stream(&file);
    stream.setByteOrder(QDataStream::LittleEndian);
    file.write("RIFF", 4);
    stream << static_cast<quint32>(36 + pcmBytes);
    file.write("WAVEfmt ", 8);
    stream << static_cast<quint32>(16)
           << static_cast<quint16>(1)
           << static_cast<quint16>(1)
           << sampleRate
           << static_cast<quint32>(sampleRate * 2)
           << static_cast<quint16>(2)
           << static_cast<quint16>(16);
    file.write("data", 4);
    stream << pcmBytes;
    if (stream.status() != QDataStream::Ok ||
        file.write(pcm.constData(), pcm.size()) != pcm.size() ||
        !file.flush()) {
        file.close();
        QFile::remove(filePath);
        return QString();
    }

    file.close();
    if (QFileInfo(filePath).size() != expectedFileSize) {
        QFile::remove(filePath);
        return QString();
    }
    return QUrl::fromLocalFile(filePath).toString();
}

// =============================================================
// Application data directory
// =============================================================

QString Backend::prepareDataDirectory() const
{
    const QString path =
        QStandardPaths::writableLocation(
            QStandardPaths::AppDataLocation
        );

    if (path.isEmpty()) {
        return QString();
    }

    QDir directory;

    if (!directory.mkpath(path)) {
        return QString();
    }

    const QFileInfo info(path);

    if (!info.isDir() || !info.isWritable()) {
        return QString();
    }

    return path;
}

// =============================================================
// Existing encrypted storage detection
// =============================================================


bool Backend::hasExistingStorage() const
{
    const QString path =
        QStandardPaths::writableLocation(
            QStandardPaths::AppDataLocation
        );

    if (path.isEmpty()) {
        return false;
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

    QByteArray pcm(static_cast<int>(pcmBytes), '\0');
    auto *samples = reinterpret_cast<qint16 *>(pcm.data());
    constexpr quint32 fadeSamples = sampleRate / 100;
    for (quint32 i = 0; i < sampleCount; ++i) {
        const double frequency =
            i < sampleRate * 17 / 100 ? 392.0 : 330.0;
        const quint32 edge = std::min(i, sampleCount - 1 - i);
        const double envelope = std::min(
            1.0, static_cast<double>(edge) / fadeSamples
        );
        const double phase = 2.0 * 3.14159265358979323846 *
            frequency * static_cast<double>(i) / sampleRate;
        samples[i] = static_cast<qint16>(
            std::sin(phase) * 4200.0 * envelope
        );
    }

    QFile file(filePath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return QString();

    QDataStream stream(&file);
    stream.setByteOrder(QDataStream::LittleEndian);
    file.write("RIFF", 4);
    stream << static_cast<quint32>(36 + pcmBytes);
    file.write("WAVEfmt ", 8);
    stream << static_cast<quint32>(16)
           << static_cast<quint16>(1)
           << static_cast<quint16>(1)
           << sampleRate
           << static_cast<quint32>(sampleRate * 2)
           << static_cast<quint16>(2)
           << static_cast<quint16>(16);
    file.write("data", 4);
    stream << pcmBytes;
    if (stream.status() != QDataStream::Ok ||
        file.write(pcm.constData(), pcm.size()) != pcm.size() ||
        !file.flush()) {
        file.close();
        QFile::remove(filePath);
        return QString();
    }

    file.close();
    if (QFileInfo(filePath).size() != expectedFileSize) {
        QFile::remove(filePath);
        return QString();
    }
    return QUrl::fromLocalFile(filePath).toString();
}

QObject *Backend::networkDiagnostics() const
{
    return m_networkDiagnostics;
}
