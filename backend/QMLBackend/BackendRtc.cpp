#include "Backend.h"
#include "NativeAalCamera.h"
#include "StorageWorker/StorageWorker.h"

#include <QCameraInfo>
#include <QDebug>
#include <QImage>
#include <QList>
#include <QMetaObject>
#include <QVideoFrame>
#include <QCoreApplication>
#include <QStandardPaths>
#include <QSettings>
#include <QDir>
#include <QFileInfo>
#include <QFile>
#include <QDataStream>
#include <QIODevice>
#include <QUrl>
#include <QAudioDeviceInfo>
#include <cmath>
#include <algorithm>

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

// MatrixRTC call, audio, video, camera and screen-share controls.




void Backend::declineRtcCall(const QString &roomId, const QString &eventId)
{
    
    if (!m_storageReady || roomId.isEmpty() || eventId.isEmpty()) {
        emit matrixRtcActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID or call event ID is empty")
        );
        return;
    }
    emit requestDeclineRtcCall(roomId, eventId);
}



void Backend::acceptRtcCall(const QString &roomId)
{
    
    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }
    emit requestAcceptRtcCall(roomId);
}



void Backend::joinRtcRoom(const QString &roomId)
{
    
    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }
    emit requestJoinRtcRoom(roomId);
}


void Backend::leaveRtcRoom(const QString &roomId)
{
    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }
    emit requestLeaveRtcRoom(roomId);
}



void Backend::startRtcAudio(
    const QString &roomId,
    bool echoCancellationEnabled,
    bool noiseSuppressionEnabled,
    bool highPassFilterEnabled,
    bool automaticMicrophoneGainEnabled
)
{
    
    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcAudioActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }
    // Queue the persisted microphone gain before starting capture so the
    // worker applies it even when the Calls settings page has never been opened.
    emit requestSetRtcMicrophoneGain(rtcMicrophoneGain());
    emit requestSetRtcMicrophoneDevice(rtcMicrophoneDevice());
    emit requestStartRtcAudio(
        roomId,
        echoCancellationEnabled,
        noiseSuppressionEnabled,
        highPassFilterEnabled,
        automaticMicrophoneGainEnabled
    );
}


void Backend::setRtcAudioProcessingOptions(
    const QString &roomId,
    bool echoCancellationEnabled,
    bool noiseSuppressionEnabled,
    bool highPassFilterEnabled,
    bool automaticMicrophoneGainEnabled
)
{
    if (!m_storageReady || roomId.isEmpty())
        return;

    emit requestSetRtcAudioProcessingOptions(
        roomId,
        echoCancellationEnabled,
        noiseSuppressionEnabled,
        highPassFilterEnabled,
        automaticMicrophoneGainEnabled
    );
}


void Backend::stopRtcAudio(const QString &roomId)
{
    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcAudioActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }
    emit requestStopRtcAudio(roomId);
}


void Backend::setRtcAudioMuted(const QString &roomId, bool muted)
{
    
    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcAudioActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }
    emit requestSetRtcAudioMuted(roomId, muted);
}


void Backend::startRtcVideo(
    const QString &roomId,
    int width,
    int height
)
{
    
    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcVideoActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }

    if (width < 2 || height < 2) {
        emit matrixRtcVideoActionFinished(
            roomId,
            QStringLiteral("Invalid video dimensions")
        );
        return;
    }

    m_rtcCameraOutputWidth = width;
    m_rtcCameraOutputHeight = height;
    emit requestStartRtcVideo(roomId, width, height);
}


void Backend::startRtcScreenShare(
    const QString &roomId,
    int width,
    int height,
    bool includeDeviceAudio
)
{
    
    qInfo() << "ASTRO_SCREEN_SHARE: backend request received"
            << "storageReady:" << m_storageReady
            << "roomIdEmpty:" << roomId.isEmpty()
            << "size:" << width << "x" << height;
    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcScreenShareActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }

    if (width < 2 || height < 2) {
        emit matrixRtcScreenShareActionFinished(
            roomId, QStringLiteral("Invalid screen-share dimensions")
        );
        return;
    }

    // Queue the saved gain before playback-monitor capture starts.
    emit requestSetRtcScreenShareAudioGain(rtcScreenShareAudioGain());
    emit requestStartRtcScreenShare(roomId, width, height, includeDeviceAudio);
}


void Backend::stopRtcScreenShare(const QString &roomId)
{
    qInfo() << "ASTRO_SCREEN_SHARE_DIAG: backend stop received"
            << "room:" << roomId;
    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcScreenShareActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }

    emit requestStopRtcScreenShare(roomId);
}



QObject *Backend::rtcCamera() const
{
    return m_nativeRtcCamera && m_nativeRtcCamera->isRunning()
        ? static_cast<QObject *>(m_nativeRtcCamera) : nullptr;
}


void Backend::switchRtcCamera(const QString &roomId)
{
    
    if (!m_storageReady || roomId.isEmpty() ||
        !m_nativeRtcCamera || !m_nativeRtcCamera->isRunning() ||
        m_rtcCameraRoomId != roomId) {
        emit matrixRtcVideoActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Camera is not running for this room")
        );
        return;
    }

    const QList<QCameraInfo> cameras = QCameraInfo::availableCameras();
    if (cameras.size() < 2) {
        emit matrixRtcVideoActionFinished(
            roomId, QStringLiteral("Only one camera is available")
        );
        return;
    }

    QCameraInfo selected;
    for (int i = 0; i < cameras.size(); ++i) {
        if (cameras.at(i).deviceName() == m_nativeRtcCameraDeviceId) {
            selected = cameras.at((i + 1) % cameras.size());
            break;
        }
    }
    if (selected.deviceName().isEmpty() ||
        selected.deviceName() == m_nativeRtcCameraDeviceId) {
        emit matrixRtcVideoActionFinished(
            roomId, QStringLiteral("Could not find another camera device")
        );
        return;
    }

    m_rtcCameraSwitchPending = true;
    startRtcBackgroundCamera(roomId, selected.deviceName());
}


void Backend::startRtcBackgroundCamera(
    const QString &roomId,
    const QString &deviceId
)
{
    
    if (!m_storageReady || roomId.isEmpty() || !m_nativeRtcCamera) {
        emit matrixRtcBackgroundCameraActionFinished(
            roomId, false, QString(),
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : roomId.isEmpty()
                    ? QStringLiteral("Room ID is empty")
                    : QStringLiteral("Native camera service is unavailable")
        );
        return;
    }

    if (m_nativeRtcCamera->isRunning() &&
        m_rtcCameraRoomId == roomId &&
        (deviceId.isEmpty() || deviceId == m_nativeRtcCameraDeviceId)) {
        emit matrixRtcBackgroundCameraActionFinished(
            roomId, true, m_nativeRtcCameraDeviceId, QString()
        );
        return;
    }

    if (m_nativeRtcCamera->isRunning()) {
        m_nativeRtcCamera->stop();
        m_rtcCameraRoomId.clear();
        m_nativeRtcCameraDeviceId.clear();
        emit rtcCameraChanged();
    }

    const QList<QCameraInfo> cameras = QCameraInfo::availableCameras();
    QCameraInfo selected;
    if (!deviceId.isEmpty()) {
        for (const QCameraInfo &candidate : cameras) {
            if (candidate.deviceName() == deviceId) {
                selected = candidate;
                break;
            }
        }
    } else {
        selected = QCameraInfo::defaultCamera();
    }

    if (selected.deviceName().isEmpty()) {
        const QString error = deviceId.isEmpty()
            ? QStringLiteral("No native camera device is available")
            : QStringLiteral("The requested camera device is unavailable");
        emit matrixRtcBackgroundCameraActionFinished(
            roomId, false, QString(), error
        );
        if (m_rtcCameraSwitchPending) {
            m_rtcCameraSwitchPending = false;
            emit matrixRtcVideoActionFinished(roomId, error);
        }
        return;
    }

    bool cameraIdOk = false;
    const int cameraId = selected.deviceName().toInt(&cameraIdOk);
    if (!cameraIdOk) {
        const QString error = QStringLiteral(
            "AAL camera device ID is not numeric: %1"
        ).arg(selected.deviceName());
        emit matrixRtcBackgroundCameraActionFinished(
            roomId, false, QString(), error
        );
        if (m_rtcCameraSwitchPending) {
            m_rtcCameraSwitchPending = false;
            emit matrixRtcVideoActionFinished(roomId, error);
        }
        return;
    }

    QString error;
    if (!m_nativeRtcCamera->start(
            cameraId,
            selected.orientation(),
            m_rtcCameraOutputWidth,
            m_rtcCameraOutputHeight,
            roomId,
            &error)) {
        qWarning() << "ASTRO_RTC_AAL: native camera start failed:" << error;
        emit matrixRtcBackgroundCameraActionFinished(
            roomId, false, QString(), error
        );
        if (m_rtcCameraSwitchPending) {
            m_rtcCameraSwitchPending = false;
            emit matrixRtcVideoActionFinished(roomId, error);
        }
        return;
    }

    m_rtcCameraRoomId = roomId;
    m_nativeRtcCameraDeviceId = selected.deviceName();
    emit rtcCameraChanged();
    emit matrixRtcBackgroundCameraActionFinished(
        roomId, true, m_nativeRtcCameraDeviceId, QString()
    );
    if (m_rtcCameraSwitchPending) {
        m_rtcCameraSwitchPending = false;
        emit matrixRtcVideoActionFinished(roomId, QString());
    }
}


void Backend::stopRtcBackgroundCamera(const QString &roomId)
{
    if (!m_rtcCameraRoomId.isEmpty() && !roomId.isEmpty() &&
        roomId != m_rtcCameraRoomId)
        return;

    if (m_nativeRtcCamera)
        m_nativeRtcCamera->stop();
    m_rtcCameraRoomId.clear();
    m_nativeRtcCameraDeviceId.clear();
    m_rtcCameraSwitchPending = false;
    emit rtcCameraChanged();
}


void Backend::stopRtcVideo(const QString &roomId)
{
    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcVideoActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }

    emit requestStopRtcVideo(roomId);
}


void Backend::processRtcCameraFrame(
    const QString &roomId,
    const QVideoFrame &frame
)
{
    if (!m_storageWorker || roomId.isEmpty() || !frame.isValid())
        return;

    // This is intentionally a direct call: the video filter runs with the
    // Qt Quick GL context current, and the worker's surface reads the texture
    // before queueing the converted I420 bytes back to the worker thread.
    m_storageWorker->processRtcCameraFrame(frame);
}



void Backend::processRtcCameraImage(
    const QString &roomId,
    const QImage &image
)
{
    if (!m_storageWorker || roomId.isEmpty() || image.isNull() ||
        roomId != m_rtcCameraRoomId)
        return;

    StorageWorker *worker = m_storageWorker;
    QMetaObject::invokeMethod(
        worker,
        [worker, roomId, image]() {
            worker->processRtcCameraImage(roomId, image);
        },
        Qt::QueuedConnection
    );
}

// RTC settings helpers.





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

qreal Backend::rtcScreenShareAudioGain() const
{
    QSettings settings(rtcAudioSettingsFilePath(), QSettings::IniFormat);
    const qreal gain = settings.value(QStringLiteral("screenShare/audioGain"), 1.0).toReal();
    return std::isfinite(gain) ? qBound<qreal>(1.0, gain, 3.0) : 1.0;
}


void Backend::setRtcScreenShareAudioGain(qreal gain)
{
    if (!std::isfinite(gain))
        return;
    gain = qBound<qreal>(1.0, gain, 3.0);
    const QString settingsPath = rtcAudioSettingsFilePath();
    if (settingsPath.isEmpty()) {
        qWarning() << "ASTRO_SCREEN_SHARE_AUDIO: could not locate audio settings";
        return;
    }

    QSettings settings(settingsPath, QSettings::IniFormat);
    settings.setValue(QStringLiteral("screenShare/audioGain"), gain);
    settings.sync();
    if (settings.status() != QSettings::NoError) {
        qWarning() << "ASTRO_SCREEN_SHARE_AUDIO: failed to persist gain" << gain;
        return;
    }

    emit requestSetRtcScreenShareAudioGain(gain);
    qInfo() << "ASTRO_SCREEN_SHARE_AUDIO: saved outgoing gain" << gain;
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


QString Backend::rtcIncomingCallToneUrl() const
{
    const QString cachePath =
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    if (cachePath.isEmpty()) {
        qWarning() << "ASTRO_INCOMING_CALL_TONE: CacheLocation is empty"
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
        directory.filePath(QStringLiteral("rtc-incoming-call-10s.wav"));
    constexpr quint32 sampleRate = 48000;
    constexpr quint32 sampleCount = sampleRate * 10;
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

    // Reuse the app's Australian-style call tone: 400 ms on, 200 ms off,
    // 400 ms on, then 2 seconds of silence, repeated for ten seconds.
    constexpr quint32 firstEnd = sampleRate * 2 / 5;
    constexpr quint32 secondStart = sampleRate * 3 / 5;
    constexpr quint32 secondEnd = sampleRate;
    constexpr quint32 fadeSamples = sampleRate / 200;

    for (quint32 i = 0; i < sampleCount; ++i) {
        const quint32 cyclePosition = i % (sampleRate * 3);
        const bool toneOn = cyclePosition < firstEnd ||
            (cyclePosition >= secondStart && cyclePosition < secondEnd);
        if (!toneOn) {
            samples[i] = 0;
            continue;
        }

        const quint32 pulsePosition =
            cyclePosition < firstEnd ? cyclePosition : cyclePosition - secondStart;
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
             << "durationMs:" << 10000;

    return QUrl::fromLocalFile(filePath).toString();
}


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


















QStringList Backend::rtcCameraResolutions()
{
    if (!m_nativeRtcCamera)
        return {};

    int cameraId = -1;
    if (m_nativeRtcCamera->isRunning()) {
        // The running camera's cached list belongs to the actual selected
        // device, including after the user flips between front and rear.
        return m_nativeRtcCamera->supportedPreviewResolutions(-1);
    }

    QCameraInfo selected = QCameraInfo::defaultCamera();
    if (selected.deviceName().isEmpty()) {
        const QList<QCameraInfo> cameras = QCameraInfo::availableCameras();
        if (!cameras.isEmpty())
            selected = cameras.first();
    }
    if (selected.deviceName().isEmpty())
        return {};

    bool ok = false;
    cameraId = selected.deviceName().toInt(&ok);
    if (!ok)
        return {};

    return m_nativeRtcCamera->supportedPreviewResolutions(cameraId);
}
