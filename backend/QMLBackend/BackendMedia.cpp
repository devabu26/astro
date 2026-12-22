

#include "Backend.h"
#include "GifNsfwClassifier.h"
#include "StorageWorker/StorageWorker.h"
#include "notifications/NotificationManager.h"

#include <QCoreApplication>
#include <QStandardPaths>
#include <QDir>
#include <QFileInfo>
#include <QFile>
#include <QTemporaryFile>
#include <QUrl>
#include <QNetworkAccessManager>
#include <QNetworkRequest>
#include <QNetworkReply>
#include <QSharedPointer>
#include <QCryptographicHash>
#include <QRegularExpression>
#include <QDebug>
#include <QVideoFrame>
#include <QAudioInput>
#include <QAudioOutput>
#include <QAudioDecoder>
#include <QAudioBuffer>
#include <QtEndian>
#include <QVector>
#include <QAudioDeviceInfo>
#include <QAudioFormat>
#include <QAudio>
#include <QImage>
#include <QBuffer>
#include <QByteArray>
#include <cmath>
#include <cstring>
#include <memory>
#include <poppler-qt5.h>
#include <QUuid>
#include <QMap>
#include <QVariantMap>
#include <QList>
#include <QThread>
#include <QThreadPool>
#include <QRunnable>
#include <QPointer>
#include <QMetaObject>
#include <functional>
#include <utility>
#include <limits>

namespace {
void writeLittleEndian16(QFile *file, quint16 value)
{
    const char bytes[2] = {
        static_cast<char>(value & 0xff),
        static_cast<char>((value >> 8) & 0xff)
    };
    file->write(bytes, sizeof(bytes));
}

void writeLittleEndian32(QFile *file, quint32 value)
{
    const char bytes[4] = {
        static_cast<char>(value & 0xff),
        static_cast<char>((value >> 8) & 0xff),
        static_cast<char>((value >> 16) & 0xff),
        static_cast<char>((value >> 24) & 0xff)
    };
    file->write(bytes, sizeof(bytes));
}

bool writePcmWaveHeader(QFile *file, const QAudioFormat &format,
                        quint32 dataBytes)
{
    if (!file || !file->isOpen() || dataBytes == 0 ||
        dataBytes > (std::numeric_limits<quint32>::max)() - 36)
        return false;

    const quint16 channels = static_cast<quint16>(format.channelCount());
    const quint16 bitsPerSample = static_cast<quint16>(format.sampleSize());
    const quint32 byteRate = static_cast<quint32>(
        format.sampleRate() * channels * bitsPerSample / 8);
    const quint16 blockAlign = static_cast<quint16>(
        channels * bitsPerSample / 8);

    if (!file->seek(0) || file->write("RIFF", 4) != 4)
        return false;
    writeLittleEndian32(file, dataBytes + 36);
    if (file->write("WAVEfmt ", 8) != 8)
        return false;
    writeLittleEndian32(file, 16);
    writeLittleEndian16(file, 1);
    writeLittleEndian16(file, channels);
    writeLittleEndian32(file, static_cast<quint32>(format.sampleRate()));
    writeLittleEndian32(file, byteRate);
    writeLittleEndian16(file, blockAlign);
    writeLittleEndian16(file, bitsPerSample);
    if (file->write("data", 4) != 4)
        return false;
    writeLittleEndian32(file, dataBytes);
    return file->flush();
}
} // namespace

namespace {
class GifClassificationRunnable final : public QRunnable
{
public:
    explicit GifClassificationRunnable(std::function<void()> task)
        : m_task(std::move(task)) {}

    void run() override
    {
        if (m_task)
            m_task();
    }

private:
    std::function<void()> m_task;
};
} // namespace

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



void Backend::startVoiceRecording()
{
    if (!m_storageReady) {
        emit voiceRecordingFailed(
            QStringLiteral("Open your encrypted storage before recording")
        );
        return;
    }

    if (m_voiceAudioInput &&
        m_voiceAudioInput->state() == QAudio::ActiveState) {
        emit voiceRecordingFailed(
            QStringLiteral("A voice recording is already in progress")
        );
        return;
    }

    const QAudioDeviceInfo device = QAudioDeviceInfo::defaultInputDevice();
    if (device.isNull()) {
        emit voiceRecordingFailed(
            QStringLiteral("No microphone is available on this device")
        );
        return;
    }

    QAudioFormat format;
    format.setCodec(QStringLiteral("audio/pcm"));
    format.setSampleRate(48000);
    format.setChannelCount(1);
    format.setSampleSize(16);
    format.setSampleType(QAudioFormat::SignedInt);
    format.setByteOrder(QAudioFormat::LittleEndian);

    if (!device.isFormatSupported(format))
        format = device.nearestFormat(format);

    if (format.codec() != QStringLiteral("audio/pcm") ||
        format.sampleSize() != 16 ||
        format.sampleType() != QAudioFormat::SignedInt ||
        format.byteOrder() != QAudioFormat::LittleEndian ||
        format.sampleRate() <= 0 ||
        format.channelCount() <= 0) {
        emit voiceRecordingFailed(
            QStringLiteral("The microphone does not provide a compatible PCM audio format")
        );
        return;
    }

    const QString cacheRoot =
        QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    const QString recordingDirectory =
        QDir(cacheRoot).filePath(QStringLiteral("voice-recordings"));

    if (cacheRoot.isEmpty() || !QDir().mkpath(recordingDirectory)) {
        emit voiceRecordingFailed(
            QStringLiteral("Could not create the temporary recording directory")
        );
        return;
    }

    // Remove stale plaintext recordings left by an interrupted app session.
    QDir staleRecordings(recordingDirectory);
    const QStringList staleFiles =
        staleRecordings.entryList(QDir::Files | QDir::NoDotAndDotDot);
    for (const QString &staleFile : staleFiles)
        staleRecordings.remove(staleFile);

    const QString path = QDir(recordingDirectory).filePath(
        QUuid::createUuid().toString(QUuid::WithoutBraces) +
        QStringLiteral(".wav")
    );

    m_voiceRecordingFile = new QFile(path, this);
    if (!m_voiceRecordingFile->open(QIODevice::ReadWrite) ||
        m_voiceRecordingFile->write(QByteArray(44, '\0')) != 44) {
        delete m_voiceRecordingFile;
        m_voiceRecordingFile = nullptr;
        emit voiceRecordingFailed(
            QStringLiteral("Could not prepare the temporary recording file")
        );
        return;
    }

    m_voiceAudioFormat = format;
    m_voiceRecordingPath = path;
    m_voiceAudioInput = new QAudioInput(device, format, this);
    connect(m_voiceAudioInput, &QAudioInput::stateChanged, this,
            [this](QAudio::State state) {
        if (state == QAudio::ActiveState) {
            emit voiceRecordingStateChanged(true);
        } else if (state == QAudio::StoppedState) {
            emit voiceRecordingStateChanged(false);
            if (m_voiceAudioInput &&
                m_voiceAudioInput->error() != QAudio::NoError &&
                !m_voiceRecordingFinalizing) {
                const QString error = QStringLiteral("Microphone capture stopped: %1")
                    .arg(static_cast<int>(m_voiceAudioInput->error()));
                cancelVoiceRecording();
                emit voiceRecordingFailed(error);
            }
        }
    });

    m_voiceRecordingFinalizing = false;
    m_voiceAudioInput->start(m_voiceRecordingFile);
    if (m_voiceAudioInput->error() != QAudio::NoError) {
        const QString error = m_voiceAudioInput->error() == QAudio::OpenError
            ? QStringLiteral("The microphone could not be opened")
            : QStringLiteral("The microphone could not start recording");
        cancelVoiceRecording();
        emit voiceRecordingFailed(error);
        return;
    }
    // Treat an idle input as recording too: some backends do not emit
    // ActiveState until the first microphone samples arrive.
    emit voiceRecordingStateChanged(true);
}

void Backend::stopVoiceRecording()
{
    if (!m_voiceAudioInput ||
        m_voiceAudioInput->state() != QAudio::ActiveState ||
        !m_voiceRecordingFile) {
        emit voiceRecordingFailed(
            QStringLiteral("There is no active voice recording")
        );
        return;
    }

    m_voiceRecordingFinalizing = true;
    m_voiceAudioInput->stop();
    m_voiceRecordingFile->flush();

    const qint64 fileBytes = m_voiceRecordingFile->size();
    const qint64 dataBytes = fileBytes - 44;
    const qint64 bytesPerSecond =
        m_voiceAudioFormat.sampleRate() *
        m_voiceAudioFormat.channelCount() *
        m_voiceAudioFormat.sampleSize() / 8;
    const qint64 durationMs = bytesPerSecond > 0
        ? dataBytes * 1000 / bytesPerSecond : 0;

    if (dataBytes <= 0 || dataBytes > 0xffffffffLL - 36 ||
        durationMs <= 0 ||
        !writePcmWaveHeader(m_voiceRecordingFile, m_voiceAudioFormat,
                            static_cast<quint32>(dataBytes))) {
        cancelVoiceRecording();
        emit voiceRecordingFailed(
            QStringLiteral("The recording did not contain usable PCM audio")
        );
        return;
    }

    m_voiceRecordingFile->close();
    delete m_voiceAudioInput;
    m_voiceAudioInput = nullptr;
    delete m_voiceRecordingFile;
    m_voiceRecordingFile = nullptr;
    m_voiceRecordingFinalizing = false;

    const QString completedPath = m_voiceRecordingPath;
    m_voiceRecordingPath.clear();
    emit voiceRecordingStateChanged(false);
    emit voiceRecordingReady(
        QUrl::fromLocalFile(completedPath).toString(),
        durationMs
    );
}

void Backend::cancelVoiceRecording()
{
    m_voiceRecordingFinalizing = false;
    if (m_voiceAudioInput) {
        disconnect(m_voiceAudioInput, nullptr, this, nullptr);
        m_voiceAudioInput->stop();
        delete m_voiceAudioInput;
        m_voiceAudioInput = nullptr;
    }
    if (m_voiceRecordingFile) {
        m_voiceRecordingFile->close();
        delete m_voiceRecordingFile;
        m_voiceRecordingFile = nullptr;
    }
    if (!m_voiceRecordingPath.isEmpty())
        QFile::remove(m_voiceRecordingPath);
    m_voiceRecordingPath.clear();
    emit voiceRecordingStateChanged(false);
}


void Backend::startWavPlaybackOutput(bool resumeAfterStart)
{
    if (!m_wavPlaybackFile || !m_wavPlaybackFile->isOpen() ||
        m_wavPlaybackBytesPerSecond <= 0)
        return;

    if (m_wavPlaybackOutput) {
        m_wavPlaybackOutput->stop();
        m_wavPlaybackOutput->deleteLater();
        m_wavPlaybackOutput = nullptr;
    }

    const QAudioFormat format = m_wavPlaybackFormat;
    const QAudioDeviceInfo device = QAudioDeviceInfo::defaultOutputDevice();
    if (device.isNull() || !device.isFormatSupported(format)) {
        stopWavPlayback();
        emit wavPlaybackFailed(
            QStringLiteral("This device cannot play the recording's PCM format")
        );
        return;
    }

    m_wavPlaybackOutput = new QAudioOutput(device, format, this);
    QAudioOutput *output = m_wavPlaybackOutput;
    output->setNotifyInterval(100);

    connect(output, &QAudioOutput::notify, this, [this, output]() {
        if (output != m_wavPlaybackOutput || !m_wavPlaybackBytesPerSecond)
            return;
        const qint64 elapsed = output->processedUSecs() / 1000;
        const qint64 position = qMin(
            m_wavPlaybackDataBytes * 1000 / m_wavPlaybackBytesPerSecond,
            m_wavPlaybackBasePositionMs + elapsed);
        emit wavPlaybackUpdated(
            position,
            m_wavPlaybackDataBytes * 1000 / m_wavPlaybackBytesPerSecond,
            output->state() == QAudio::ActiveState);
    });

    connect(output, &QAudioOutput::stateChanged, this,
            [this, output](QAudio::State state) {
        if (output != m_wavPlaybackOutput || state != QAudio::IdleState)
            return;

        const qint64 duration =
            m_wavPlaybackDataBytes * 1000 / m_wavPlaybackBytesPerSecond;
        const qint64 position = m_wavPlaybackBasePositionMs +
                                output->processedUSecs() / 1000;
        if (position >= duration - 40) {
            if (m_wavPlaybackFile)
                m_wavPlaybackFile->seek(m_wavPlaybackDataOffset);
            m_wavPlaybackBasePositionMs = 0;
            output->stop();
            output->deleteLater();
            m_wavPlaybackOutput = nullptr;
            emit wavPlaybackUpdated(0, duration, false);
            emit wavPlaybackFinished();
        } else {
            emit wavPlaybackUpdated(position, duration, false);
        }
    });

    if (!m_wavPlaybackFile->seek(
            m_wavPlaybackDataOffset +
            m_wavPlaybackBasePositionMs * m_wavPlaybackBytesPerSecond / 1000)) {
        output->deleteLater();
        m_wavPlaybackOutput = nullptr;
        stopWavPlayback();
        emit wavPlaybackFailed(QStringLiteral("Could not seek within the WAV recording"));
        return;
    }

    output->start(m_wavPlaybackFile);
    if (resumeAfterStart)
        output->suspend();
    emit wavPlaybackUpdated(
        m_wavPlaybackBasePositionMs,
        m_wavPlaybackDataBytes * 1000 / m_wavPlaybackBytesPerSecond,
        !resumeAfterStart);
}

bool Backend::startDecodedAudioPlayback(const QString &fileUrl)
{
    stopWavPlayback();
    // Storage workers normally return file:// URLs, but accept an absolute
    // local path too. QUrl(QString) treats a plain filesystem path as a URL
    // with no local-file scheme, which otherwise prevents the decoder starting.
    QUrl url(fileUrl);
    if (!url.isLocalFile() && QFileInfo(fileUrl).isAbsolute())
        url = QUrl::fromLocalFile(QFileInfo(fileUrl).absoluteFilePath());
    if (!url.isLocalFile()) {
        qWarning() << "ASTRO_AUDIO_PLAYBACK: rejected non-local source" << fileUrl;
        emit wavPlaybackFailed(QStringLiteral("The audio file path is invalid"));
        return false;
    }

    const QString cacheRoot = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    const QString directory = QDir(cacheRoot).filePath(QStringLiteral("audio-playback"));
    if (cacheRoot.isEmpty() || !QDir().mkpath(directory)) {
        emit wavPlaybackFailed(QStringLiteral("Could not create temporary audio playback storage"));
        return false;
    }

    QTemporaryFile *decoded = new QTemporaryFile(
        QDir(directory).filePath(QStringLiteral("decoded-XXXXXX.wav")), this);
    decoded->setAutoRemove(false);
    if (!decoded->open() || decoded->write(QByteArray(44, '\0')) != 44) {
        const QString error = decoded->errorString();
        delete decoded;
        emit wavPlaybackFailed(QStringLiteral("Could not prepare decoded audio: ") + error);
        return false;
    }

    QAudioFormat outputFormat;
    outputFormat.setCodec(QStringLiteral("audio/pcm"));
    outputFormat.setSampleRate(48000);
    outputFormat.setChannelCount(1);
    outputFormat.setSampleSize(16);
    outputFormat.setSampleType(QAudioFormat::SignedInt);
    outputFormat.setByteOrder(QAudioFormat::LittleEndian);

    QAudioDecoder *decoder = new QAudioDecoder(this);
    decoder->setAudioFormat(outputFormat);
    decoder->setSourceFilename(url.toLocalFile());
    m_decodedAudioFile = decoded;
    m_audioPlaybackDecoder = decoder;
    const QString tempPath = decoded->fileName();
    const qint64 maximumDecodedBytes = 128LL * 1024LL * 1024LL;

    connect(decoder, &QAudioDecoder::bufferReady, this,
            [this, decoder, outputFormat, maximumDecodedBytes]() {
        if (decoder != m_audioPlaybackDecoder || !m_decodedAudioFile)
            return;
        const QAudioBuffer buffer = decoder->read();
        if (!buffer.isValid() || buffer.byteCount() <= 0)
            return;
        const QAudioFormat format = buffer.format();
        if (format.codec() != outputFormat.codec() ||
            format.sampleRate() != outputFormat.sampleRate() ||
            format.channelCount() != outputFormat.channelCount() ||
            format.sampleSize() != outputFormat.sampleSize() ||
            format.sampleType() != outputFormat.sampleType() ||
            format.byteOrder() != outputFormat.byteOrder()) {
            stopWavPlayback();
            emit wavPlaybackFailed(QStringLiteral("The decoder could not convert this audio to seekable PCM"));
            return;
        }
        if (m_decodedAudioFile->size() + buffer.byteCount() > maximumDecodedBytes) {
            stopWavPlayback();
            emit wavPlaybackFailed(QStringLiteral("Decoded audio exceeds the 128 MiB playback limit"));
            return;
        }
        if (m_decodedAudioFile->write(static_cast<const char *>(buffer.constData()),
                                      buffer.byteCount()) != buffer.byteCount()) {
            const QString error = m_decodedAudioFile->errorString();
            stopWavPlayback();
            emit wavPlaybackFailed(QStringLiteral("Could not write decoded audio: ") + error);
        }
    });

    connect(decoder, &QAudioDecoder::finished, this,
            [this, decoder, tempPath, outputFormat]() {
        if (decoder != m_audioPlaybackDecoder || !m_decodedAudioFile)
            return;
        const qint64 dataBytes = m_decodedAudioFile->size() - 44;
        if (dataBytes <= 0 ||
            dataBytes > (std::numeric_limits<quint32>::max)() - 36 ||
            dataBytes % 2 != 0 ||
            !writePcmWaveHeader(m_decodedAudioFile, outputFormat,
                                static_cast<quint32>(dataBytes))) {
            stopWavPlayback();
            emit wavPlaybackFailed(QStringLiteral("The audio file produced no usable decoded samples"));
            return;
        }
        m_decodedAudioFile->close();
        m_decodedAudioFile->deleteLater();
        m_decodedAudioFile = nullptr;
        m_audioPlaybackDecoder = nullptr;
        decoder->deleteLater();
        m_decodedAudioTempPath = tempPath;
        // startWavPlayback accepts a local-file URL, not a bare filesystem path.
        if (!startWavPlayback(QUrl::fromLocalFile(tempPath).toString())) {
            QFile::remove(tempPath);
            m_decodedAudioTempPath.clear();
        }
    });

    connect(decoder, QOverload<QAudioDecoder::Error>::of(&QAudioDecoder::error),
            this, [this, decoder](QAudioDecoder::Error error) {
        if (decoder != m_audioPlaybackDecoder || error == QAudioDecoder::NoError)
            return;
        const QString message = decoder->errorString().isEmpty()
            ? QStringLiteral("This audio format could not be decoded")
            : decoder->errorString();
        stopWavPlayback();
        emit wavPlaybackFailed(message);
    });

    decoder->start();
    return true;
}

bool Backend::startWavPlayback(const QString &fileUrl)
{
    // Accept both QML file URLs and absolute filesystem paths. In particular,
    // keep the decoded-audio handoff resilient to URL/path representation
    // differences across Qt versions.
    QUrl url(fileUrl);
    if (!url.isLocalFile() && QFileInfo(fileUrl).isAbsolute())
        url = QUrl::fromLocalFile(QFileInfo(fileUrl).absoluteFilePath());
    const QString requestedPath = url.isLocalFile() ? url.toLocalFile() : QString();
    const bool isDecodedTemporaryFile = !m_decodedAudioTempPath.isEmpty() && requestedPath == m_decodedAudioTempPath;
    const QString preservedTemporaryPath = isDecodedTemporaryFile ? m_decodedAudioTempPath : QString();
    if (isDecodedTemporaryFile)
        m_decodedAudioTempPath.clear();
    stopWavPlayback();
    if (isDecodedTemporaryFile)
        m_decodedAudioTempPath = preservedTemporaryPath;

    if (!url.isLocalFile()) {
        qWarning() << "ASTRO_AUDIO_PLAYBACK: rejected WAV source" << fileUrl;
        emit wavPlaybackFailed(QStringLiteral("The WAV recording path is invalid"));
        return false;
    }

    QFile *file = new QFile(url.toLocalFile(), this);
    if (!file->open(QIODevice::ReadOnly)) {
        delete file;
        emit wavPlaybackFailed(QStringLiteral("Could not open the WAV recording"));
        return false;
    }

    QByteArray header = file->read(44);
    if (header.size() != 44 ||
        header.mid(0, 4) != "RIFF" ||
        header.mid(8, 4) != "WAVE" ||
        header.mid(12, 4) != "fmt " ||
        header.mid(36, 4) != "data") {
        file->close();
        delete file;
        emit wavPlaybackFailed(QStringLiteral("The WAV recording has an unsupported header"));
        return false;
    }

    const auto *bytes = reinterpret_cast<const uchar *>(header.constData());
    const quint16 encoding = qFromLittleEndian<quint16>(bytes + 20);
    const quint16 channels = qFromLittleEndian<quint16>(bytes + 22);
    const quint32 sampleRate = qFromLittleEndian<quint32>(bytes + 24);
    const quint32 byteRate = qFromLittleEndian<quint32>(bytes + 28);
    const quint16 blockAlign = qFromLittleEndian<quint16>(bytes + 32);
    const quint16 bitsPerSample = qFromLittleEndian<quint16>(bytes + 34);
    const quint32 dataBytes = qFromLittleEndian<quint32>(bytes + 40);

    if (encoding != 1 || channels == 0 || channels > 2 ||
        sampleRate == 0 || bitsPerSample != 16 ||
        blockAlign != channels * 2 ||
        byteRate != sampleRate * blockAlign ||
        dataBytes == 0 || dataBytes % blockAlign != 0 ||
        dataBytes > static_cast<quint64>(file->size() - 44)) {
        file->close();
        delete file;
        emit wavPlaybackFailed(
            QStringLiteral("Only standard 16-bit PCM WAV recordings are supported")
        );
        return false;
    }

    QAudioFormat format;
    format.setCodec(QStringLiteral("audio/pcm"));
    format.setSampleRate(static_cast<int>(sampleRate));
    format.setChannelCount(channels);
    format.setSampleSize(bitsPerSample);
    format.setSampleType(QAudioFormat::SignedInt);
    format.setByteOrder(QAudioFormat::LittleEndian);

    m_wavPlaybackFile = file;
    m_wavPlaybackDataOffset = 44;
    m_wavPlaybackDataBytes = dataBytes;
    m_wavPlaybackBytesPerSecond = byteRate;
    m_wavPlaybackBasePositionMs = 0;
    m_wavPlaybackFormat = format;
    startWavPlaybackOutput(false);
    return m_wavPlaybackOutput != nullptr;
}

void Backend::pauseWavPlayback()
{
    if (!m_wavPlaybackOutput)
        return;
    m_wavPlaybackOutput->suspend();
    const qint64 position = m_wavPlaybackBasePositionMs +
                            m_wavPlaybackOutput->processedUSecs() / 1000;
    emit wavPlaybackUpdated(
        position,
        m_wavPlaybackDataBytes * 1000 / m_wavPlaybackBytesPerSecond,
        false);
}

void Backend::resumeWavPlayback()
{
    if (m_wavPlaybackOutput) {
        m_wavPlaybackOutput->resume();
        emit wavPlaybackUpdated(
            m_wavPlaybackBasePositionMs +
                m_wavPlaybackOutput->processedUSecs() / 1000,
            m_wavPlaybackDataBytes * 1000 / m_wavPlaybackBytesPerSecond,
            true);
    } else if (m_wavPlaybackFile) {
        startWavPlaybackOutput(false);
    }
}

void Backend::seekWavPlayback(qint64 positionMs)
{
    if (!m_wavPlaybackFile || m_wavPlaybackBytesPerSecond <= 0)
        return;

    const bool wasPaused = m_wavPlaybackOutput &&
                           m_wavPlaybackOutput->state() == QAudio::SuspendedState;
    const qint64 duration =
        m_wavPlaybackDataBytes * 1000 / m_wavPlaybackBytesPerSecond;
    m_wavPlaybackBasePositionMs = qBound<qint64>(0, positionMs, duration);
    m_wavPlaybackBasePositionMs =
        (m_wavPlaybackBasePositionMs * m_wavPlaybackBytesPerSecond / 1000) *
        1000 / m_wavPlaybackBytesPerSecond;
    startWavPlaybackOutput(wasPaused);
}

void Backend::stopWavPlayback()
{
    if (m_audioPlaybackDecoder) {
        QAudioDecoder *decoder = m_audioPlaybackDecoder;
        m_audioPlaybackDecoder = nullptr;
        disconnect(decoder, nullptr, this, nullptr);
        decoder->stop();
        decoder->deleteLater();
    }
    if (m_decodedAudioFile) {
        m_decodedAudioFile->close();
        m_decodedAudioFile->deleteLater();
        m_decodedAudioFile = nullptr;
    }
    if (!m_decodedAudioTempPath.isEmpty()) {
        QFile::remove(m_decodedAudioTempPath);
        m_decodedAudioTempPath.clear();
    }
    if (m_wavPlaybackOutput) {
        m_wavPlaybackOutput->stop();
        m_wavPlaybackOutput->deleteLater();
        m_wavPlaybackOutput = nullptr;
    }
    if (m_wavPlaybackFile) {
        m_wavPlaybackFile->close();
        m_wavPlaybackFile->deleteLater();
        m_wavPlaybackFile = nullptr;
    }
    m_wavPlaybackDataOffset = 44;
    m_wavPlaybackDataBytes = 0;
    m_wavPlaybackBytesPerSecond = 0;
    m_wavPlaybackBasePositionMs = 0;
}

void Backend::requestRoomAvatar(
    const QString &roomId,
    const QString &mxcUri
)
{
    if (!m_storageReady) {
        emit roomAvatarFailed(
            roomId,
            QStringLiteral("Encrypted storage is not open")
        );

        return;
    }

    if (roomId.isEmpty() || mxcUri.isEmpty()) {
        emit roomAvatarFailed(
            roomId,
            QStringLiteral("Room ID or avatar URI is empty")
        );

        return;
    }

    // Request a 96 x 96 thumbnail.
    // The request is queued on the existing worker thread.
    // Avatar retrieval does not block normal storage operations.

    emit requestFetchRoomAvatar(
        roomId,
        mxcUri,
        96,
        96
    );
}


void Backend::requestSenderAvatar(
    const QString &requestKey,
    const QString &mxcUri
)
{
    if (!m_storageReady) {
        emit senderAvatarFailed(
            requestKey,
            QStringLiteral("Encrypted storage is not open")
        );

        return;
    }

    if (requestKey.isEmpty() || mxcUri.isEmpty()) {
        emit senderAvatarFailed(
            requestKey,
            QStringLiteral("Request key or avatar URI is empty")
        );

        return;
    }

    // Request a 96 x 96 thumbnail.
    // The request is queued on the existing worker thread.
    // Avatar retrieval does not block normal storage operations.

    emit requestFetchSenderAvatar(
        requestKey,
        mxcUri,
        96,
        96
    );
}


void Backend::requestMessageImage(
    const QString &requestKey,
    const QString &mediaSourceJson
)
{
    if (!m_storageReady) {
        emit messageImageFailed(
            requestKey,
            QStringLiteral("Encrypted storage is not open")
        );
        return;
    }

    if (requestKey.isEmpty() || mediaSourceJson.isEmpty()) {
        emit messageImageFailed(
            requestKey,
            QStringLiteral("Request key or media source is empty")
        );
        return;
    }

    emit requestFetchMessageImage(requestKey, mediaSourceJson);
}




void Backend::exportMessageImage(
    const QString &requestKey,
    const QString &mediaSourceJson,
    const QString &mimeType,
    const QString &fileName
)
{
    if (!m_storageReady) {
        emit messageImageExportFailed(
            requestKey,
            QStringLiteral("Encrypted storage is not open")
        );
        return;
    }

    if (requestKey.isEmpty() || mediaSourceJson.isEmpty()) {
        emit messageImageExportFailed(
            requestKey,
            QStringLiteral("Request key or media source is empty")
        );
        return;
    }

    emit requestExportMessageImage(
        requestKey,
        mediaSourceJson,
        mimeType,
        fileName
    );
}


void Backend::requestMessageThumbnail(
    const QString &requestKey,
    const QString &mediaSourceJson,
    quint32 width,
    quint32 height
)
{
    if (!m_storageReady) {
        emit messageThumbnailFailed(
            requestKey,
            QStringLiteral("Encrypted storage is not open")
        );
        return;
    }

    if (requestKey.isEmpty() || mediaSourceJson.isEmpty()) {
        emit messageThumbnailFailed(
            requestKey,
            QStringLiteral("Request key or media source is empty")
        );
        return;
    }

    if (width == 0 || height == 0 || width > 2048 || height > 2048) {
        emit messageThumbnailFailed(
            requestKey,
            QStringLiteral("Thumbnail dimensions are invalid")
        );
        return;
    }

    emit requestFetchMessageThumbnail(
        requestKey,
        mediaSourceJson,
        width,
        height
    );
}


void Backend::requestMessageVideo(
    const QString &requestKey,
    const QString &mediaSourceJson,
    const QString &mimeType
)
{
    if (!m_storageReady) {
        emit messageVideoFailed(
            requestKey,
            QStringLiteral("Encrypted storage is not open")
        );
        return;
    }

    if (requestKey.isEmpty() || mediaSourceJson.isEmpty()) {
        emit messageVideoFailed(
            requestKey,
            QStringLiteral("Request key or media source is empty")
        );
        return;
    }

    emit requestFetchMessageVideo(
        requestKey,
        mediaSourceJson,
        mimeType
    );
}



void Backend::cancelAudioWaveform()
{
    if (m_audioWaveformDecoder) {
        disconnect(m_audioWaveformDecoder, nullptr, this, nullptr);
        m_audioWaveformDecoder->stop();
        m_audioWaveformDecoder->deleteLater();
        m_audioWaveformDecoder = nullptr;
    }
    m_audioWaveformRequestKey.clear();
    m_audioWaveformEnvelope.clear();
    m_audioWaveformBucketEnergy = 0.0;
    m_audioWaveformBucketFrames = 0;
}

void Backend::requestAudioWaveform(
    const QString &requestKey,
    const QString &fileUrl,
    int sampleCount
)
{
    const QUrl url(fileUrl);
    if (requestKey.isEmpty() || !url.isLocalFile() ||
        sampleCount < 8 || sampleCount > 128) {
        emit audioWaveformFailed(
            requestKey,
            QStringLiteral("The audio waveform request is invalid")
        );
        return;
    }

    if (m_audioWaveformDecoder) {
        disconnect(m_audioWaveformDecoder, nullptr, this, nullptr);
        m_audioWaveformDecoder->stop();
        m_audioWaveformDecoder->deleteLater();
        m_audioWaveformDecoder = nullptr;
    }

    m_audioWaveformRequestKey = requestKey;
    m_audioWaveformEnvelope.clear();
    m_audioWaveformBucketEnergy = 0.0;
    m_audioWaveformBucketFrames = 0;
    m_audioWaveformFramesPerBucket = 480;

    QAudioDecoder *decoder = new QAudioDecoder(this);
    m_audioWaveformDecoder = decoder;

    connect(decoder, &QAudioDecoder::bufferReady, this,
            [this, decoder]() {
        if (decoder != m_audioWaveformDecoder)
            return;

        const QAudioBuffer buffer = decoder->read();
        if (!buffer.isValid() || buffer.frameCount() <= 0)
            return;

        const QAudioFormat format = buffer.format();
        const int channels = format.channelCount();
        const int sampleSize = format.sampleSize();
        const int bytesPerSample = (sampleSize + 7) / 8;
        const int sampleRate = format.sampleRate();

        if (channels <= 0 || channels > 8 || sampleRate <= 0 ||
            (sampleSize != 8 && sampleSize != 16 && sampleSize != 24 && sampleSize != 32) ||
            (format.sampleType() != QAudioFormat::SignedInt &&
             format.sampleType() != QAudioFormat::UnSignedInt &&
             !(format.sampleType() == QAudioFormat::Float && sampleSize == 32))) {
            const QString key = m_audioWaveformRequestKey;
            m_audioWaveformRequestKey.clear();
            m_audioWaveformEnvelope.clear();
            m_audioWaveformBucketEnergy = 0.0;
            m_audioWaveformBucketFrames = 0;
            m_audioWaveformDecoder = nullptr;
            decoder->stop();
            decoder->deleteLater();
            emit audioWaveformFailed(
                key,
                QStringLiteral("The audio decoder returned an unsupported sample format")
            );
            return;
        }

        m_audioWaveformFramesPerBucket = qMax(1, sampleRate / 100);
        const char *data = static_cast<const char *>(buffer.constData());
        const int frameCount = buffer.frameCount();

        for (int frame = 0; frame < frameCount; ++frame) {
            qreal frameEnergy = 0.0;
            for (int channel = 0; channel < channels; ++channel) {
                const char *sample = data +
                    (static_cast<qint64>(frame) * channels + channel) *
                    bytesPerSample;
                qreal normalized = 0.0;

                if (format.sampleType() == QAudioFormat::Float) {
                    quint32 bits = format.byteOrder() == QAudioFormat::LittleEndian
                        ? qFromLittleEndian<quint32>(
                              reinterpret_cast<const uchar *>(sample))
                        : qFromBigEndian<quint32>(
                              reinterpret_cast<const uchar *>(sample));
                    float value = 0.0f;
                    std::memcpy(&value, &bits, sizeof(value));
                    normalized = std::isfinite(value)
                        ? qBound<qreal>(-1.0, value, 1.0) : 0.0;
                } else if (format.sampleType() == QAudioFormat::SignedInt) {
                    if (sampleSize == 8) {
                        normalized = static_cast<qint8>(sample[0]) / 128.0;
                    } else if (sampleSize == 16) {
                        const quint16 raw = format.byteOrder() == QAudioFormat::LittleEndian
                            ? qFromLittleEndian<quint16>(
                                  reinterpret_cast<const uchar *>(sample))
                            : qFromBigEndian<quint16>(
                                  reinterpret_cast<const uchar *>(sample));
                        normalized = static_cast<qint16>(raw) / 32768.0;
                    } else if (sampleSize == 24) {
                        quint32 raw = format.byteOrder() == QAudioFormat::LittleEndian
                            ? (static_cast<quint32>(static_cast<quint8>(sample[0])) |
                               (static_cast<quint32>(static_cast<quint8>(sample[1])) << 8) |
                               (static_cast<quint32>(static_cast<quint8>(sample[2])) << 16))
                            : (static_cast<quint32>(static_cast<quint8>(sample[2])) |
                               (static_cast<quint32>(static_cast<quint8>(sample[1])) << 8) |
                               (static_cast<quint32>(static_cast<quint8>(sample[0])) << 16));
                        if (raw & 0x00800000)
                            raw |= 0xff000000;
                        normalized = static_cast<qint32>(raw) / 8388608.0;
                    } else {
                        const quint32 raw = format.byteOrder() == QAudioFormat::LittleEndian
                            ? qFromLittleEndian<quint32>(
                                  reinterpret_cast<const uchar *>(sample))
                            : qFromBigEndian<quint32>(
                                  reinterpret_cast<const uchar *>(sample));
                        normalized = static_cast<qint32>(raw) / 2147483648.0;
                    }
                } else {
                    if (sampleSize == 8) {
                        normalized = (static_cast<quint8>(sample[0]) - 128) / 128.0;
                    } else if (sampleSize == 16) {
                        const quint16 raw = format.byteOrder() == QAudioFormat::LittleEndian
                            ? qFromLittleEndian<quint16>(
                                  reinterpret_cast<const uchar *>(sample))
                            : qFromBigEndian<quint16>(
                                  reinterpret_cast<const uchar *>(sample));
                        normalized = (static_cast<qreal>(raw) - 32768.0) / 32768.0;
                    } else if (sampleSize == 24) {
                        const quint32 raw = format.byteOrder() == QAudioFormat::LittleEndian
                            ? (static_cast<quint32>(static_cast<quint8>(sample[0])) |
                               (static_cast<quint32>(static_cast<quint8>(sample[1])) << 8) |
                               (static_cast<quint32>(static_cast<quint8>(sample[2])) << 16))
                            : (static_cast<quint32>(static_cast<quint8>(sample[2])) |
                               (static_cast<quint32>(static_cast<quint8>(sample[1])) << 8) |
                               (static_cast<quint32>(static_cast<quint8>(sample[0])) << 16));
                        normalized = (static_cast<qreal>(raw) - 8388608.0) /
                                     8388608.0;
                    } else {
                        const quint32 raw = format.byteOrder() == QAudioFormat::LittleEndian
                            ? qFromLittleEndian<quint32>(
                                  reinterpret_cast<const uchar *>(sample))
                            : qFromBigEndian<quint32>(
                                  reinterpret_cast<const uchar *>(sample));
                        normalized = (static_cast<qreal>(raw) - 2147483648.0) /
                                     2147483648.0;
                    }
                }

                frameEnergy += normalized * normalized;
            }

            m_audioWaveformBucketEnergy += frameEnergy / channels;
            ++m_audioWaveformBucketFrames;
            if (m_audioWaveformBucketFrames >= m_audioWaveformFramesPerBucket) {
                if (m_audioWaveformEnvelope.size() < 360000) {
                    m_audioWaveformEnvelope.append(std::sqrt(
                        m_audioWaveformBucketEnergy /
                        m_audioWaveformBucketFrames));
                }
                m_audioWaveformBucketEnergy = 0.0;
                m_audioWaveformBucketFrames = 0;
            }
        }
    });

    connect(decoder, &QAudioDecoder::finished, this, [this, decoder, sampleCount]() {
        if (decoder != m_audioWaveformDecoder)
            return;

        if (m_audioWaveformBucketFrames > 0 &&
            m_audioWaveformEnvelope.size() < 360000) {
            m_audioWaveformEnvelope.append(std::sqrt(
                m_audioWaveformBucketEnergy /
                m_audioWaveformBucketFrames));
        }

        QVariantList levels;
        const int sourceCount = m_audioWaveformEnvelope.size();
        qreal peak = 0.0;
        for (qreal value : m_audioWaveformEnvelope)
            peak = qMax(peak, value);

        if (sourceCount > 0) {
            levels.reserve(sampleCount);
            for (int i = 0; i < sampleCount; ++i) {
                const int first = i * sourceCount / sampleCount;
                const int last = qMax(first + 1,
                    (i + 1) * sourceCount / sampleCount);
                qreal sectionPeak = 0.0;
                for (int j = first; j < qMin(last, sourceCount); ++j)
                    sectionPeak = qMax(sectionPeak, m_audioWaveformEnvelope.at(j));
                const qreal normalizedLevel = peak > 0.000001
                    ? sectionPeak / peak : 0.035;
                levels.append(qBound<qreal>(0.035, normalizedLevel, 1.0));
            }
        }

        const QString key = m_audioWaveformRequestKey;
        m_audioWaveformRequestKey.clear();
        m_audioWaveformEnvelope.clear();
        m_audioWaveformBucketEnergy = 0.0;
        m_audioWaveformBucketFrames = 0;
        m_audioWaveformDecoder = nullptr;
        decoder->deleteLater();

        if (levels.isEmpty()) {
            emit audioWaveformFailed(
                key,
                QStringLiteral("No usable audio samples were decoded")
            );
        } else {
            emit audioWaveformReady(key, levels);
        }
    });

    connect(decoder,
            QOverload<QAudioDecoder::Error>::of(&QAudioDecoder::error),
            this,
            [this, decoder](QAudioDecoder::Error error) {
        if (decoder != m_audioWaveformDecoder ||
            error == QAudioDecoder::NoError)
            return;

        const QString key = m_audioWaveformRequestKey;
        const QString message = decoder->errorString().isEmpty()
            ? QStringLiteral("The audio format could not be decoded for its waveform")
            : decoder->errorString();
        m_audioWaveformRequestKey.clear();
        m_audioWaveformEnvelope.clear();
        m_audioWaveformBucketEnergy = 0.0;
        m_audioWaveformBucketFrames = 0;
        m_audioWaveformDecoder = nullptr;
        decoder->stop();
        decoder->deleteLater();
        emit audioWaveformFailed(key, message);
    });

    decoder->setSourceFilename(url.toLocalFile());
    decoder->start();
}



void Backend::requestMessagePdf(
    const QString &requestKey,
    const QString &mediaSourceJson
)
{
    if (!m_storageReady) {
        emit messagePdfFailed(requestKey, QStringLiteral("Encrypted storage is not open"));
        return;
    }
    if (requestKey.isEmpty() || mediaSourceJson.isEmpty()) {
        emit messagePdfFailed(requestKey, QStringLiteral("Request key or media source is empty"));
        return;
    }
    emit requestFetchMessagePdf(requestKey, mediaSourceJson);
}

int Backend::openPdfDocument(const QString &fileUrl)
{
    closePdfDocument();
    const QUrl url(fileUrl);
    if (!url.isLocalFile())
        return 0;
    QFile file(url.toLocalFile());
    if (!file.open(QIODevice::ReadOnly) || file.size() <= 0 ||
        file.size() > 64 * 1024 * 1024)
        return 0;
    m_openPdfBytes = file.readAll();
    if (m_openPdfBytes.size() != file.size() ||
        !m_openPdfBytes.left(1024).contains("%PDF-")) {
        closePdfDocument();
        return 0;
    }
    std::unique_ptr<Poppler::Document> document(
        Poppler::Document::loadFromData(m_openPdfBytes));
    if (!document || document->isLocked() ||
        document->numPages() <= 0 || document->numPages() > 100000) {
        closePdfDocument();
        return 0;
    }
    return document->numPages();
}

QString Backend::renderPdfPage(int pageNumber, qreal scaleFactor)
{
    if (m_openPdfBytes.isEmpty())
        return QString();
    std::unique_ptr<Poppler::Document> document(
        Poppler::Document::loadFromData(m_openPdfBytes));
    if (!document || document->isLocked() ||
        pageNumber < 0 || pageNumber >= document->numPages())
        return QString();
    std::unique_ptr<Poppler::Page> page(document->page(pageNumber));
    if (!page)
        return QString();

    const QSizeF points = page->pageSizeF();
    if (!std::isfinite(points.width()) || !std::isfinite(points.height()) ||
        points.width() <= 0.0 || points.height() <= 0.0)
        return QString();

    const double scale = std::isfinite(scaleFactor)
        ? qBound(1.0, static_cast<double>(scaleFactor), 5.0) : 1.0;
    const double longest = qMax(points.width(), points.height());
    const double pageArea = points.width() * points.height();
    if (!std::isfinite(longest) || !std::isfinite(pageArea) ||
        longest <= 0.0 || pageArea <= 0.0)
        return QString();

    // Leave headroom below the hard pixel limit because Poppler rounds the
    // requested dimensions to integer pixels. Some PDFs also contain very
    // large-format pages, so progressively retry at lower resolutions rather
    // than failing the entire document after one unsuccessful high-DPI render.
    const double maxDimensionDpi = 4096.0 * 72.0 / longest;
    const double pixelBudgetDpi = std::sqrt(
        3.5 * 1024.0 * 1024.0 * 72.0 * 72.0 / pageArea);
    double dpi = qMin(96.0 * scale,
                      qMin(maxDimensionDpi, pixelBudgetDpi));
    if (!std::isfinite(dpi) || dpi <= 0.0)
        return QString();

    QImage image;
    for (int attempt = 0; attempt < 4; ++attempt) {
        image = page->renderToImage(dpi, dpi);
        if (!image.isNull() && image.width() <= 4096 &&
            image.height() <= 4096 &&
            static_cast<qint64>(image.width()) * image.height() <=
                4 * 1024 * 1024)
            break;

        image = QImage();
        dpi *= 0.7;
        if (!std::isfinite(dpi) || dpi < 1.0)
            return QString();
    }
    if (image.isNull() || image.width() > 4096 || image.height() > 4096 ||
        static_cast<qint64>(image.width()) * image.height() > 4 * 1024 * 1024)
        return QString();

    QByteArray png;
    QBuffer buffer(&png);
    if (!buffer.open(QIODevice::WriteOnly) || !image.save(&buffer, "PNG"))
        return QString();
    return QStringLiteral("data:image/png;base64,") +
        QString::fromLatin1(png.toBase64());
}

void Backend::closePdfDocument()
{
    if (!m_openPdfBytes.isEmpty()) {
        m_openPdfBytes.fill('\0');
        m_openPdfBytes.clear();
    }
}

// =============================================================
// RTC camera frame forwarding
// =============================================================




bool Backend::copyFileTo(const QString &sourceUrl, const QString &destinationUrl)
{
    const QUrl source = QUrl(sourceUrl);
    const QUrl destination = QUrl(destinationUrl);
    if (!source.isLocalFile() || !destination.isLocalFile()) {
        qWarning() << "Astro: refusing non-local media export path";
        return false;
    }

    const QString sourcePath = source.toLocalFile();
    const QString destinationPath = destination.toLocalFile();
    if (sourcePath.isEmpty() || destinationPath.isEmpty() ||
        QFileInfo(sourcePath).canonicalFilePath() ==
            QFileInfo(destinationPath).canonicalFilePath()) {
        qWarning() << "Astro: invalid media export source or destination";
        return false;
    }

    QFile::remove(destinationPath);
    if (!QFile::copy(sourcePath, destinationPath)) {
        qWarning() << "Astro: failed to copy exported media"
                   << sourcePath << "to" << destinationPath;
        return false;
    }
    return true;
}


// =============================================================
// Open-licence GIF downloads
// =============================================================

void Backend::downloadGif(
    const QString &requestKey,
    const QString &rawUrl,
    const QString &fileName
)
{
    auto fail = [this, &requestKey](const QString &message) {
        emit gifDownloadFinished(requestKey, QString(), message);
    };

    if (requestKey.isEmpty() || rawUrl.isEmpty()) {
        fail(QStringLiteral("GIF download request is incomplete"));
        return;
    }

    const QUrl url(rawUrl);
    if (!url.isValid() || url.scheme() != QStringLiteral("https") ||
        url.host().isEmpty() || !url.userInfo().isEmpty()) {
        fail(QStringLiteral("Refusing an invalid or insecure GIF URL"));
        return;
    }

    if (!m_gifNetworkAccessManager)
        m_gifNetworkAccessManager = new QNetworkAccessManager(this);

    QNetworkRequest request(url);
    request.setRawHeader(
        "User-Agent",
        "Astro Matrix Client (open-licence GIF download)"
    );
    request.setRawHeader(
        "Accept",
        "image/gif, video/mp4, video/*;q=0.9, */*;q=0.1"
    );
    request.setAttribute(
        QNetworkRequest::RedirectPolicyAttribute,
        QNetworkRequest::NoLessSafeRedirectPolicy
    );

    QNetworkReply *reply = m_gifNetworkAccessManager->get(request);
    QSharedPointer<QByteArray> downloaded(new QByteArray());
    const qint64 maximumBytes = 10LL * 1024LL * 1024LL;

    connect(
        reply,
        &QIODevice::readyRead,
        this,
        [reply, downloaded, maximumBytes]() {
            downloaded->append(reply->readAll());
            if (downloaded->size() > maximumBytes)
                reply->abort();
        }
    );

    connect(
        reply,
        &QNetworkReply::finished,
        this,
        [this, reply, downloaded, maximumBytes, requestKey, fileName]() {
            downloaded->append(reply->readAll());

            auto finish = [this, &requestKey, reply](const QString &fileUrl,
                                                     const QString &error) {
                emit gifDownloadFinished(requestKey, fileUrl, error);
                reply->deleteLater();
            };

            if (downloaded->size() > maximumBytes) {
                finish(QString(), QStringLiteral("GIF exceeds the 10 MiB download limit"));
                return;
            }

            if (reply->error() != QNetworkReply::NoError) {
                finish(QString(), QStringLiteral("GIF download failed: ") + reply->errorString());
                return;
            }

            const int status = reply->attribute(
                QNetworkRequest::HttpStatusCodeAttribute
            ).toInt();
            const QString mimeType = reply->header(
                QNetworkRequest::ContentTypeHeader
            ).toString().section(QLatin1Char(';'), 0, 0).trimmed().toLower();

            if (status < 200 || status >= 300) {
                finish(QString(), QStringLiteral("The selected source could not provide the archived GIF"));
                return;
            }

            // Openverse/archive sources provide GIF bytes, while Mastodon
            // commonly represents animated GIFs as MP4/GIFV. Validate the
            // actual file signature rather than trusting a URL suffix.
            const bool gifSignature =
                downloaded->startsWith("GIF87a") ||
                downloaded->startsWith("GIF89a");
            const bool mp4Signature =
                downloaded->size() >= 12 &&
                downloaded->mid(4, 4) == QByteArray("ftyp", 4);
            if (!gifSignature && !mp4Signature) {
                qWarning().noquote()
                    << "[AstroGIF] Rejected non-media response"
                    << "status=" << status
                    << "contentType=" << (mimeType.isEmpty()
                        ? QStringLiteral("unknown") : mimeType)
                    << "finalUrl=" << reply->url().toString()
                    << "bytes=" << downloaded->size();
                finish(QString(), QStringLiteral("The source did not return GIF or MP4 media (content type: ") +
                       (mimeType.isEmpty() ? QStringLiteral("unknown") : mimeType) +
                       QStringLiteral(")"));
                return;
            }

            const QString cacheRoot = QStandardPaths::writableLocation(
                QStandardPaths::CacheLocation
            );
            if (cacheRoot.isEmpty()) {
                finish(QString(), QStringLiteral("Could not locate Astro's cache directory"));
                return;
            }

            const QString directory = QDir(cacheRoot).filePath(
                QStringLiteral("gif-downloads")
            );
            if (!QDir().mkpath(directory)) {
                finish(QString(), QStringLiteral("Could not create the GIF cache directory"));
                return;
            }

            QString safeName = fileName.trimmed();
            safeName.replace(QRegularExpression(QStringLiteral("[^A-Za-z0-9._-]")), QStringLiteral("_"));
            if (safeName.isEmpty())
                safeName = QStringLiteral("animated");
            if (safeName.endsWith(QStringLiteral(".gif"), Qt::CaseInsensitive) ||
                safeName.endsWith(QStringLiteral(".mp4"), Qt::CaseInsensitive))
                safeName = QFileInfo(safeName).completeBaseName();
            safeName += mp4Signature ? QStringLiteral(".mp4") : QStringLiteral(".gif");

            const QByteArray keyHash = QCryptographicHash::hash(
                requestKey.toUtf8(), QCryptographicHash::Sha256
            ).toHex();
            const QString path = QDir(directory).filePath(
                QString::fromLatin1(keyHash) + QLatin1Char('-') + safeName
            );

            QFile output(path);
            if (!output.open(QIODevice::WriteOnly)) {
                finish(QString(), QStringLiteral("Could not save the downloaded GIF: ") + output.errorString());
                return;
            }

            if (output.write(*downloaded) != downloaded->size()) {
                output.close();
                QFile::remove(path);
                finish(QString(), QStringLiteral("Could not write the complete GIF file"));
                return;
            }
            output.close();

            finish(QUrl::fromLocalFile(path).toString(), QString());
        }
    );
}


// =============================================================
// Asynchronous local GIF classification
// =============================================================

void Backend::classifyGifFile(
    const QString &requestKey,
    const QString &fileUrl
)
{
    auto finish = [this, &requestKey](const QString &status,
                                      float score,
                                      const QString &error) {
        emit gifClassificationFinished(requestKey, status, score, error);
    };

    if (requestKey.isEmpty() || fileUrl.isEmpty()) {
        finish(QStringLiteral("unknown"), 0.0f,
               QStringLiteral("GIF classification request is incomplete"));
        return;
    }

    const QUrl url(fileUrl);
    if (!url.isValid() || !url.isLocalFile()) {
        finish(QStringLiteral("unknown"), 0.0f,
               QStringLiteral("GIF classification requires a local file"));
        return;
    }

    // Keep inference isolated from the GUI and network threads. At most two
    // jobs may be queued/running so rapid picker actions cannot grow memory.
    if (m_pendingGifClassifications >= 2) {
        finish(QStringLiteral("unknown"), 0.0f,
               QStringLiteral("GIF classifier is busy; try again shortly"));
        return;
    }
    if (!m_gifClassifierPool) {
        m_gifClassifierPool = new QThreadPool(this);
        m_gifClassifierPool->setMaxThreadCount(1);
        m_gifClassifierPool->setExpiryTimeout(30000);
    }

    ++m_pendingGifClassifications;
    const QString path = url.toLocalFile();
    const QPointer<Backend> guard(this);
    m_gifClassifierPool->start(new GifClassificationRunnable(
        [guard, requestKey, path]() {
            const GifNsfwResult result = GifNsfwClassifier::classify(path);
            if (!guard)
                return;
            QMetaObject::invokeMethod(
                guard.data(),
                [guard, requestKey, result]() {
                    if (!guard)
                        return;
                    guard->m_pendingGifClassifications =
                        qMax(0, guard->m_pendingGifClassifications - 1);
                    QString status = QStringLiteral("unknown");
                    if (result.status == GifNsfwResult::Safe)
                        status = QStringLiteral("safe");
                    else if (result.status == GifNsfwResult::Unsafe)
                        status = QStringLiteral("unsafe");
                    emit guard->gifClassificationFinished(
                        requestKey, status, result.score, result.error);
                },
                Qt::QueuedConnection
            );
        }
    ));
}
