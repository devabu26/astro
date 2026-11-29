

#include "Backend.h"
#include "NativeAalCamera.h"
#include "StorageWorker/StorageWorker.h"
#include "notifications/NotificationManager.h"

#include <QCoreApplication>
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

// =============================================================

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

QString networkSettingsFilePath()
{
    const QString configPath =
        QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation);
    if (configPath.isEmpty())
        return QString();

    QDir directory(configPath);
    if (!directory.mkpath(QStringLiteral(".")))
        return QString();

    return directory.filePath(QStringLiteral("network.ini"));
}

} // namespace


QString Backend::networkConnectionType() const
{
    return m_networkConnectionType;
}

QString Backend::mobileDataPolicy() const
{
    return m_mobileDataPolicy;
}

bool Backend::onlySendToVerifiedUsers() const
{
    return m_onlySendToVerifiedUsers;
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

void Backend::setMobileDataPolicy(const QString &policy)
{
    if (policy != QStringLiteral("allow_all") &&
        policy != QStringLiteral("restrict_background") &&
        policy != QStringLiteral("block_all")) {
        qWarning() << "ASTRO_NETWORK: rejected invalid mobile-data policy" << policy;
        return;
    }

    if (m_mobileDataPolicy == policy)
        return;

    const QString path = networkSettingsFilePath();
    if (path.isEmpty()) {
        emit storageStatusChanged(
            QStringLiteral("Could not locate Astro's network settings file")
        );
        return;
    }

    QSettings settings(path, QSettings::IniFormat);
    settings.setValue(QStringLiteral("network/mobileDataPolicy"), policy);
    settings.sync();
    if (settings.status() != QSettings::NoError) {
        emit storageStatusChanged(
            QStringLiteral("Could not save mobile-data preferences")
        );
        return;
    }

    m_mobileDataPolicy = policy;
    emit mobileDataPolicyChanged();
    qInfo() << "ASTRO_NETWORK: mobile-data policy changed to" << policy;
    applyMobileDataPolicy();
}

bool Backend::networkAccessAllowed() const
{
    const bool cellular =
        m_networkConnectionType == QStringLiteral("cellular");

    if (cellular)
        return m_mobileDataPolicy != QStringLiteral("block_all");

    if (m_networkConnectionType == QStringLiteral("wifi") ||
        m_networkConnectionType == QStringLiteral("ethernet"))
        return true;

    // Do not silently assume an unknown connection is Wi-Fi.
    return m_mobileDataPolicy == QStringLiteral("allow_all");
}

bool Backend::backgroundNetworkAccessAllowed() const
{
    const bool knownNonCellular =
        m_networkConnectionType == QStringLiteral("wifi") ||
        m_networkConnectionType == QStringLiteral("ethernet");

    if (knownNonCellular)
        return true;

    return m_mobileDataPolicy == QStringLiteral("allow_all");
}

bool Backend::continuousSyncAllowed() const
{
    const bool knownNonCellular =
        m_networkConnectionType == QStringLiteral("wifi") ||
        m_networkConnectionType == QStringLiteral("ethernet");

    if (knownNonCellular)
        return true;

    if (m_networkConnectionType == QStringLiteral("cellular")) {
        return m_mobileDataPolicy == QStringLiteral("allow_all") ||
            (m_mobileDataPolicy == QStringLiteral("restrict_background") &&
             m_applicationActive);
    }

    return m_mobileDataPolicy == QStringLiteral("allow_all");
}

void Backend::applyMobileDataPolicy()
{
    if (!m_storageReady || !m_matrixSessionActive)
        return;

    if (continuousSyncAllowed()) {
        if (!m_matrixResumeInProgress) {
            m_matrixResumeInProgress = true;
            emit requestResumeMatrixSync();
        }
    } else {
        m_matrixResumeInProgress = false;
        emit requestPauseMatrixSync(!networkAccessAllowed());
        if (!networkAccessAllowed())
            emit requestEnforceMobileDataBlock();
    }
}

void Backend::setNetworkConnectionType(const QString &type)
{
    QString nextType = type.trimmed().toLower();
    if (nextType != QStringLiteral("cellular") &&
        nextType != QStringLiteral("wifi") &&
        nextType != QStringLiteral("ethernet")) {
        nextType = QStringLiteral("unknown");
    }

    if (m_networkConnectionType == nextType)
        return;

    m_networkConnectionType = nextType;
    qInfo() << "ASTRO_NETWORK: connection type updated to" << nextType;
    emit networkConnectionTypeChanged();
    applyMobileDataPolicy();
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
// Application data directory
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

    return
        QFileInfo::exists(
            directory.filePath("matrix-sdk-state.sqlite3")
        )
        ||
        QFileInfo::exists(
            directory.filePath("matrix-sdk-event-cache.sqlite3")
        )
        ||
        QFileInfo::exists(
            directory.filePath("matrix-sdk-media.sqlite3")
        )
        ||
        QFileInfo::exists(
            directory.filePath("matrix-sdk-crypto.sqlite3")
        );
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
        m_matrixResumeInProgress = false;
    }

    emit storageReadyChanged();
    if (ready)
        applyMobileDataPolicy();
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
