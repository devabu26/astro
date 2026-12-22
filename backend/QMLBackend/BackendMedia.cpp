

#include "Backend.h"
#include "GifNsfwClassifier.h"
#include "StorageWorker/StorageWorker.h"
#include "notifications/NotificationManager.h"

#include <QCoreApplication>
#include <QStandardPaths>
#include <QDir>
#include <QFileInfo>
#include <QFile>
#include <QUrl>
#include <QNetworkAccessManager>
#include <QNetworkRequest>
#include <QNetworkReply>
#include <QSharedPointer>
#include <QCryptographicHash>
#include <QRegularExpression>
#include <QDebug>
#include <QVideoFrame>
#include <QAudioRecorder>
#include <QAudioEncoderSettings>
#include <QMediaRecorder>
#include <QMultimedia>
#include <QImage>
#include <QBuffer>
#include <QByteArray>
#include <cmath>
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

    if (m_voiceRecorder &&
        m_voiceRecorder->state() != QMediaRecorder::StoppedState) {
        emit voiceRecordingFailed(
            QStringLiteral("A voice recording is already in progress")
        );
        return;
    }

    if (!m_voiceRecorder) {
        m_voiceRecorder = new QAudioRecorder(this);

        connect(
            m_voiceRecorder,
            &QAudioRecorder::stateChanged,
            this,
            [this](QMediaRecorder::State state) {
                emit voiceRecordingStateChanged(
                    state == QMediaRecorder::RecordingState
                );

                if (state != QMediaRecorder::StoppedState ||
                    !m_voiceRecordingFinalizing) {
                    return;
                }

                m_voiceRecordingFinalizing = false;
                const QString path = m_voiceRecordingPath;
                const QFileInfo info(path);
                const qint64 duration = m_voiceRecorder
                    ? m_voiceRecorder->duration() : 0;

                if (!info.exists() || !info.isFile() || info.size() <= 44 ||
                    duration <= 0) {
                    QFile::remove(path);
                    m_voiceRecordingPath.clear();
                    emit voiceRecordingFailed(
                        QStringLiteral("The recording did not contain usable audio")
                    );
                    return;
                }

                emit voiceRecordingReady(
                    QUrl::fromLocalFile(path).toString(),
                    duration
                );
            }
        );

        connect(
            m_voiceRecorder,
            QOverload<QMediaRecorder::Error>::of(&QAudioRecorder::error),
            this,
            [this](QMediaRecorder::Error error) {
                if (error == QMediaRecorder::NoError)
                    return;

                const QString message = m_voiceRecorder
                    ? m_voiceRecorder->errorString()
                    : QStringLiteral("Audio recording failed");
                m_voiceRecordingFinalizing = false;
                if (!m_voiceRecordingPath.isEmpty())
                    QFile::remove(m_voiceRecordingPath);
                m_voiceRecordingPath.clear();
                emit voiceRecordingFailed(
                    message.isEmpty()
                        ? QStringLiteral("Audio recording failed")
                        : message
                );
            }
        );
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

    const QStringList codecs = m_voiceRecorder->supportedAudioCodecs();
    const QStringList containers = m_voiceRecorder->supportedContainers();
    QString pcmCodec;
    for (const QString &codec : codecs) {
        if (codec.compare(QStringLiteral("audio/pcm"), Qt::CaseInsensitive) == 0) {
            pcmCodec = codec;
            break;
        }
    }
    if (pcmCodec.isEmpty() ||
        !containers.contains(QStringLiteral("wav"), Qt::CaseInsensitive)) {
        emit voiceRecordingFailed(
            QStringLiteral("This device does not provide the PCM/WAV recording format")
        );
        return;
    }

    QAudioEncoderSettings settings;
    settings.setCodec(pcmCodec);
    settings.setSampleRate(48000);
    settings.setChannelCount(1);
    settings.setBitRate(768000);
    settings.setQuality(QMultimedia::HighQuality);

    m_voiceRecorder->setAudioSettings(settings);
    m_voiceRecorder->setContainerFormat(QStringLiteral("wav"));
    if (!m_voiceRecorder->setOutputLocation(QUrl::fromLocalFile(path))) {
        emit voiceRecordingFailed(
            QStringLiteral("Could not prepare the temporary recording file")
        );
        return;
    }

    m_voiceRecordingPath = path;
    m_voiceRecordingFinalizing = false;
    m_voiceRecorder->record();

    if (m_voiceRecorder->state() != QMediaRecorder::RecordingState) {
        const QString message = m_voiceRecorder->errorString();
        QFile::remove(path);
        m_voiceRecordingPath.clear();
        emit voiceRecordingFailed(
            message.isEmpty()
                ? QStringLiteral("The microphone could not start recording")
                : message
        );
    }
}

void Backend::stopVoiceRecording()
{
    if (!m_voiceRecorder ||
        m_voiceRecorder->state() != QMediaRecorder::RecordingState) {
        emit voiceRecordingFailed(
            QStringLiteral("There is no active voice recording")
        );
        return;
    }

    m_voiceRecordingFinalizing = true;
    m_voiceRecorder->stop();

    // Some multimedia backends transition to StoppedState synchronously.
    if (m_voiceRecorder->state() == QMediaRecorder::StoppedState &&
        m_voiceRecordingFinalizing) {
        m_voiceRecordingFinalizing = false;
        const QFileInfo info(m_voiceRecordingPath);
        const qint64 duration = m_voiceRecorder->duration();
        if (!info.exists() || info.size() <= 44 || duration <= 0) {
            QFile::remove(m_voiceRecordingPath);
            m_voiceRecordingPath.clear();
            emit voiceRecordingFailed(
                QStringLiteral("The recording did not contain usable audio")
            );
            return;
        }
        emit voiceRecordingReady(
            QUrl::fromLocalFile(m_voiceRecordingPath).toString(),
            duration
        );
    }
}

void Backend::cancelVoiceRecording()
{
    m_voiceRecordingFinalizing = false;
    if (m_voiceRecorder &&
        m_voiceRecorder->state() != QMediaRecorder::StoppedState) {
        m_voiceRecorder->stop();
    }

    if (!m_voiceRecordingPath.isEmpty())
        QFile::remove(m_voiceRecordingPath);
    m_voiceRecordingPath.clear();
    emit voiceRecordingStateChanged(false);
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
    double dpi = 96.0 * scale;
    const double longest = qMax(points.width(), points.height());
    dpi = qMin(dpi, 4096.0 * 72.0 / longest);
    const double pixelBudgetDpi = std::sqrt(
        4.0 * 1024.0 * 1024.0 * 72.0 * 72.0 /
        (points.width() * points.height()));
    dpi = qMin(dpi, pixelBudgetDpi);
    if (!std::isfinite(dpi) || dpi < 12.0)
        return QString();

    QImage image = page->renderToImage(dpi, dpi);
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
