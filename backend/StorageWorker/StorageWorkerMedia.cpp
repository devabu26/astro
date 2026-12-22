
#include "StorageWorker.h"

#include <QByteArray>
#include <QBuffer>
#include <QIODevice>
#include <QImage>
#include <QImageReader>
#include <QDir>
#include <QStandardPaths>
#include <QDebug>
#include <QCryptographicHash>
#include <QFile>
#include <QFileInfo>
#include <QMimeDatabase>
#include <QSaveFile>
#include <QUrl>
#include <QSize>
#include <QDateTime>

#include <climits>
#include <limits>

// =============================================================
// Room and sender avatars
// =============================================================

void StorageWorker::fetchRoomAvatar(
    const QString &roomId,
    const QString &mxcUri,
    quint32 width,
    quint32 height
)
{
    if (!m_matrixClient) {
        emit roomAvatarFailed(
            roomId,
            QStringLiteral("No active Matrix session")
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

    if (width == 0 || height == 0 ||
        width > 1024 || height > 1024) {

        emit roomAvatarFailed(
            roomId,
            QStringLiteral("Invalid avatar dimensions")
        );
        return;
    }

    const QByteArray uriBytes = mxcUri.toUtf8();

    uint8_t *data = nullptr;
    uintptr_t len = 0;
    char *error = nullptr;

    const int result = astro_matrix_thumbnail(
        m_matrixClient,
        uriBytes.constData(),
        width,
        height,
        &data,
        &len,
        &error
    );

    if (result != 1) {
        QString message =
            QStringLiteral("Could not download room avatar");

        if (error) {
            message = QString::fromUtf8(error);
            astro_string_free(error);
        }

        if (data) {
            astro_media_bytes_free(data, len);
        }

        emit roomAvatarFailed(roomId, message);
        return;
    }

    if (error) {
        astro_string_free(error);
    }

    if (!data || len == 0 ||
        len > static_cast<uintptr_t>(INT_MAX)) {

        if (data) {
            astro_media_bytes_free(data, len);
        }

        emit roomAvatarFailed(
            roomId,
            QStringLiteral("Downloaded room avatar is empty or too large")
        );
        return;
    }

    // Copy Rust-owned memory before releasing the original buffer.
    const QByteArray encoded(
        reinterpret_cast<const char *>(data),
        static_cast<int>(len)
    );

    astro_media_bytes_free(data, len);

    QImage image;

    if (!image.loadFromData(encoded)) {
        emit roomAvatarFailed(
            roomId,
            QStringLiteral(
                "Downloaded room avatar has an unsupported image format"
            )
        );
        return;
    }

    QByteArray pngData;
    QBuffer buffer(&pngData);

    if (!buffer.open(QIODevice::WriteOnly) ||
        !image.save(&buffer, "PNG")) {

        emit roomAvatarFailed(
            roomId,
            QStringLiteral("Could not convert room avatar to PNG")
        );
        return;
    }

    const QString dataUrl =
        QStringLiteral("data:image/png;base64,") +
        QString::fromLatin1(pngData.toBase64());

    emit roomAvatarRetrieved(roomId, dataUrl);
}

void StorageWorker::fetchSenderAvatar(
    const QString &requestKey,
    const QString &mxcUri,
    quint32 width,
    quint32 height
)
{
    if (!m_matrixClient) {
        emit senderAvatarFailed(
            requestKey,
            QStringLiteral("No active Matrix session")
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

    if (width == 0 || height == 0 ||
        width > 1024 || height > 1024) {

        emit senderAvatarFailed(
            requestKey,
            QStringLiteral("Invalid avatar dimensions")
        );
        return;
    }

    qInfo().noquote()
        << "[AstroAvatarDiag] fetch started"
        << "requestKey=" << requestKey
        << "requestedSize=" << QStringLiteral("%1x%2").arg(width).arg(height);

    const QByteArray uriBytes = mxcUri.toUtf8();

    uint8_t *data = nullptr;
    uintptr_t len = 0;
    char *error = nullptr;

    const int result = astro_matrix_thumbnail(
        m_matrixClient,
        uriBytes.constData(),
        width,
        height,
        &data,
        &len,
        &error
    );

    qInfo().noquote()
        << "[AstroAvatarDiag] FFI returned"
        << "requestKey=" << requestKey
        << "result=" << result
        << "dataPresent=" << (data != nullptr)
        << "length=" << static_cast<qulonglong>(len);

    if (result != 1) {
        QString message =
            QStringLiteral("Could not download sender avatar");

        if (error) {
            message = QString::fromUtf8(error);
            astro_string_free(error);
        }

        if (data) {
            astro_media_bytes_free(data, len);
            qInfo().noquote()
                << "[AstroAvatarDiag] failure buffer freed"
                << "requestKey=" << requestKey;
        }

        emit senderAvatarFailed(requestKey, message);
        return;
    }

    if (error) {
        astro_string_free(error);
    }

    // A thumbnail should be small. Reject unexpectedly large responses before
    // copying or decoding them, rather than trusting the remote media server.
    constexpr uintptr_t maximumAvatarBytes = 8U * 1024U * 1024U;
    if (!data || len == 0 || len > maximumAvatarBytes ||
        len > static_cast<uintptr_t>(INT_MAX)) {

        if (data) {
            astro_media_bytes_free(data, len);
            qInfo().noquote()
                << "[AstroAvatarDiag] invalid response buffer freed"
                << "requestKey=" << requestKey;
        }

        emit senderAvatarFailed(
            requestKey,
            QStringLiteral("Downloaded sender avatar is empty or too large")
        );
        return;
    }

    // Copy Rust-owned memory before releasing the original buffer.
    const QByteArray encoded(
        reinterpret_cast<const char *>(data),
        static_cast<int>(len)
    );

    qInfo().noquote()
        << "[AstroAvatarDiag] QByteArray copy complete"
        << "requestKey=" << requestKey
        << "length=" << static_cast<qulonglong>(len);

    astro_media_bytes_free(data, len);
    data = nullptr;

    qInfo().noquote()
        << "[AstroAvatarDiag] Rust buffer freed"
        << "requestKey=" << requestKey;

    // Inspect image dimensions before decoding to avoid oversized image
    // allocations if the homeserver ignores the requested thumbnail size.
    QBuffer imageBuffer;
    imageBuffer.setData(encoded);
    if (!imageBuffer.open(QIODevice::ReadOnly)) {
        emit senderAvatarFailed(
            requestKey,
            QStringLiteral("Could not inspect downloaded sender avatar")
        );
        return;
    }

    QImageReader imageReader(&imageBuffer);
    const QSize sourceSize = imageReader.size();
    constexpr qint64 maximumAvatarPixels = 4LL * 1024LL * 1024LL;
    if (sourceSize.isValid() &&
        (sourceSize.width() > 4096 ||
         sourceSize.height() > 4096 ||
         static_cast<qint64>(sourceSize.width()) *
             static_cast<qint64>(sourceSize.height()) >
                 maximumAvatarPixels)) {
        emit senderAvatarFailed(
            requestKey,
            QStringLiteral("Downloaded sender avatar dimensions are too large")
        );
        return;
    }

    qInfo().noquote()
        << "[AstroAvatarDiag] image metadata inspected"
        << "requestKey=" << requestKey
        << "dimensions=" << (sourceSize.isValid()
            ? QStringLiteral("%1x%2").arg(sourceSize.width()).arg(sourceSize.height())
            : QStringLiteral("unknown"));

    QImage image;
    if (!image.loadFromData(encoded)) {
        qWarning().noquote()
            << "[AstroAvatarDiag] image decode failed"
            << "requestKey=" << requestKey;
        emit senderAvatarFailed(
            requestKey,
            QStringLiteral(
                "Downloaded sender avatar has an unsupported image format"
            )
        );
        return;
    }

    qInfo().noquote()
        << "[AstroAvatarDiag] image decoded"
        << "requestKey=" << requestKey
        << "dimensions="
        << QStringLiteral("%1x%2").arg(image.width()).arg(image.height())
        << "hasAlpha=" << image.hasAlphaChannel();

    // A fully transparent PNG is a valid image to Qt (Image.Ready), but
    // renders as an empty circle and hides the QML fallback letter. Reject
    // that response here so the banner receives senderAvatarFailed instead.
    // Convert once to a predictable pixel layout before inspecting alpha.
    const QImage alphaImage = image.convertToFormat(QImage::Format_ARGB32);
    quint64 visiblePixelCount = 0;
    quint64 transparentPixelCount = 0;
    for (int y = 0; y < alphaImage.height(); ++y) {
        const QRgb *row = reinterpret_cast<const QRgb *>(
            alphaImage.constScanLine(y)
        );
        for (int x = 0; x < alphaImage.width(); ++x) {
            if (qAlpha(row[x]) > 8)
                ++visiblePixelCount;
            else
                ++transparentPixelCount;
        }
    }

    qInfo().noquote()
        << "[AstroAvatarDiag] alpha inspection"
        << "requestKey=" << requestKey
        << "visiblePixels=" << visiblePixelCount
        << "transparentOrNearTransparentPixels=" << transparentPixelCount;

    if (visiblePixelCount == 0) {
        qWarning().noquote()
            << "[AstroAvatarDiag] rejecting fully transparent avatar"
            << "requestKey=" << requestKey;
        emit senderAvatarFailed(
            requestKey,
            QStringLiteral("Downloaded sender avatar is fully transparent")
        );
        return;
    }

    QByteArray pngData;
    QBuffer buffer(&pngData);

    if (!buffer.open(QIODevice::WriteOnly) ||
        !image.save(&buffer, "PNG")) {

        qWarning().noquote()
            << "[AstroAvatarDiag] PNG encoding failed"
            << "requestKey=" << requestKey;
        emit senderAvatarFailed(
            requestKey,
            QStringLiteral("Could not convert sender avatar to PNG")
        );
        return;
    }

    qInfo().noquote()
        << "[AstroAvatarDiag] PNG encoded"
        << "requestKey=" << requestKey
        << "pngLength=" << pngData.size();

    const QString dataUrl =
        QStringLiteral("data:image/png;base64,") +
        QString::fromLatin1(pngData.toBase64());

    qInfo().noquote()
        << "[AstroAvatarDiag] emitting avatar"
        << "requestKey=" << requestKey;

    emit senderAvatarRetrieved(requestKey, dataUrl);
}

// =============================================================
// Message image retrieval
// =============================================================

void StorageWorker::fetchMessageImage(
    const QString &requestKey,
    const QString &mediaSourceJson
)
{
    if (!m_matrixClient) {
        emit messageImageFailed(
            requestKey,
            QStringLiteral("No active Matrix session")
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

    const QByteArray sourceBytes = mediaSourceJson.toUtf8();

    uint8_t *data = nullptr;
    uintptr_t len = 0;
    char *error = nullptr;

    const int result = astro_matrix_image(
        m_matrixClient,
        sourceBytes.constData(),
        &data,
        &len,
        &error
    );

    if (result != 1) {
        QString message =
            QStringLiteral("Could not download message image");

        if (error) {
            message = QString::fromUtf8(error);
            astro_string_free(error);
        }

        if (data) {
            astro_media_bytes_free(data, len);
        }

        emit messageImageFailed(requestKey, message);
        return;
    }

    if (error) {
        astro_string_free(error);
    }

    if (!data || len == 0 ||
        len > static_cast<uintptr_t>(INT_MAX)) {

        if (data) {
            astro_media_bytes_free(data, len);
        }

        emit messageImageFailed(
            requestKey,
            QStringLiteral("Downloaded image is empty or too large")
        );
        return;
    }

    const QByteArray encoded(
        reinterpret_cast<const char *>(data),
        static_cast<int>(len)
    );

    astro_media_bytes_free(data, len);

    // Preserve animated GIFs as files. Qt 5.12's AnimatedImage uses
    // QMovie for decoding; a local file URL is more reliable than feeding it
    // a large base64 data URL (which can display a still frame without
    // advancing the animation on some Ubuntu Touch builds).
    if (encoded.startsWith("GIF87a") ||
        encoded.startsWith("GIF89a")) {

        const QString cacheRoot = QStandardPaths::writableLocation(
            QStandardPaths::CacheLocation
        );
        if (!cacheRoot.isEmpty()) {
            const QString directory = QDir(cacheRoot).filePath(
                QStringLiteral("message-gifs")
            );
            if (QDir().mkpath(directory)) {
                const QByteArray keyHash = QCryptographicHash::hash(
                    requestKey.toUtf8(), QCryptographicHash::Sha256
                ).toHex();
                const QString gifPath = QDir(directory).filePath(
                    QString::fromLatin1(keyHash) + QStringLiteral(".gif")
                );
                QSaveFile output(gifPath);
                if (output.open(QIODevice::WriteOnly) &&
                    output.write(encoded) == encoded.size() &&
                    output.commit()) {
                    emit messageImageRetrieved(
                        requestKey,
                        QUrl::fromLocalFile(gifPath).toString(QUrl::FullyEncoded)
                    );
                    return;
                }
                qWarning() << "Astro: could not cache animated GIF at" << gifPath
                           << output.errorString();
            }
        }

        // Keep a fallback for read-only or unavailable cache directories.
        const QString dataUrl =
            QStringLiteral("data:image/gif;base64,") +
            QString::fromLatin1(encoded.toBase64());
        emit messageImageRetrieved(requestKey, dataUrl);
        return;
    }

    QImage image;

    if (!image.loadFromData(encoded)) {
        emit messageImageFailed(
            requestKey,
            QStringLiteral(
                "Downloaded message image has an unsupported format"
            )
        );
        return;
    }

    // Limit large images before passing them to Qt Quick.
    if (image.width() > 1600 || image.height() > 1600) {
        image = image.scaled(
            QSize(1600, 1600),
            Qt::KeepAspectRatio,
            Qt::SmoothTransformation
        );
    }

    QByteArray pngData;
    QBuffer buffer(&pngData);

    if (!buffer.open(QIODevice::WriteOnly) ||
        !image.save(&buffer, "PNG")) {

        emit messageImageFailed(
            requestKey,
            QStringLiteral("Could not convert message image to PNG")
        );
        return;
    }

    const QString dataUrl =
        QStringLiteral("data:image/png;base64,") +
        QString::fromLatin1(pngData.toBase64());

    emit messageImageRetrieved(requestKey, dataUrl);
}

// =============================================================
// Export original message images
// =============================================================

void StorageWorker::exportMessageImage(
    const QString &requestKey,
    const QString &mediaSourceJson,
    const QString &mimeType,
    const QString &fileName
)
{
    if (!m_matrixClient) {
        emit messageImageExportFailed(
            requestKey,
            QStringLiteral("No active Matrix session")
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

    const QString cacheLocation =
        QStandardPaths::writableLocation(
            QStandardPaths::CacheLocation
        );

    if (cacheLocation.isEmpty()) {
        emit messageImageExportFailed(
            requestKey,
            QStringLiteral("Could not determine the media export directory")
        );
        return;
    }

    const QString cachePath =
        QDir(cacheLocation).filePath(
            QStringLiteral("media-exports")
        );

    QDir directory;

    if (!directory.mkpath(cachePath)) {
        emit messageImageExportFailed(
            requestKey,
            QStringLiteral("Could not create media export directory")
        );
        return;
    }

    // Remove abandoned temporary exports older than 24 hours.
    const QDateTime expiryTime =
        QDateTime::currentDateTime().addSecs(-24 * 60 * 60);

    const QFileInfoList oldExports =
        QDir(cachePath).entryInfoList(
            QDir::Files | QDir::NoDotAndDotDot
        );

    for (const QFileInfo &info : oldExports) {
        if (info.lastModified() < expiryTime) {
            QFile::remove(info.absoluteFilePath());
        }
    }

    // Strip directory components and replace unsafe filename characters.
    QString safeName = QFileInfo(fileName).fileName().trimmed();

    for (int i = 0; i < safeName.size(); ++i) {
        const QChar character = safeName.at(i);

        if (character.unicode() < 32 ||
            QStringLiteral("/\\:*?\"<>|").contains(character)) {
            safeName[i] = QLatin1Char('_');
        }
    }

    while (safeName.startsWith('.')) {
        safeName.remove(0, 1);
    }

    safeName = safeName.trimmed();

    QMimeDatabase mimeDatabase;

    const QString suffix =
        mimeDatabase.mimeTypeForName(mimeType).preferredSuffix();

    if (safeName.isEmpty()) {
        safeName = QStringLiteral("image");
    }

    if (QFileInfo(safeName).suffix().isEmpty() &&
        !suffix.isEmpty() &&
        suffix != QStringLiteral("bin")) {

        safeName += QStringLiteral(".") + suffix;
    }

    // Hash the request key to avoid filename collisions.
    const QByteArray keyHash =
        QCryptographicHash::hash(
            requestKey.toUtf8(),
            QCryptographicHash::Sha256
        ).toHex();

    const QString filePath =
        QDir(cachePath).filePath(
            QString::fromLatin1(keyHash) +
            QStringLiteral("_") +
            safeName
        );

    const QByteArray sourceBytes = mediaSourceJson.toUtf8();

    uint8_t *data = nullptr;
    uintptr_t len = 0;
    char *error = nullptr;

    const int result = astro_matrix_image(
        m_matrixClient,
        sourceBytes.constData(),
        &data,
        &len,
        &error
    );

    if (result != 1) {
        QString message =
            QStringLiteral("Could not download original message image");

        if (error) {
            message = QString::fromUtf8(error);
            astro_string_free(error);
        }

        if (data) {
            astro_media_bytes_free(data, len);
        }

        emit messageImageExportFailed(requestKey, message);
        return;
    }

    if (error) {
        astro_string_free(error);
    }

    if (!data || len == 0 ||
        len > static_cast<uintptr_t>(
            std::numeric_limits<qint64>::max()
        )) {

        if (data) {
            astro_media_bytes_free(data, len);
        }

        emit messageImageExportFailed(
            requestKey,
            QStringLiteral("Downloaded image is empty or too large")
        );
        return;
    }

    QSaveFile output(filePath);

    if (!output.open(QIODevice::WriteOnly)) {
        astro_media_bytes_free(data, len);

        emit messageImageExportFailed(
            requestKey,
            QStringLiteral("Could not open export file: ") +
            output.errorString()
        );
        return;
    }

    const qint64 written = output.write(
        reinterpret_cast<const char *>(data),
        static_cast<qint64>(len)
    );

    astro_media_bytes_free(data, len);

    if (written != static_cast<qint64>(len)) {
        output.cancelWriting();

        emit messageImageExportFailed(
            requestKey,
            QStringLiteral("Could not write the complete image")
        );
        return;
    }

    if (!output.commit()) {
        emit messageImageExportFailed(
            requestKey,
            QStringLiteral("Could not save exported image: ") +
            output.errorString()
        );
        return;
    }

    // Make the completed export readable by its owner.
    QFile::Permissions permissions = QFile::permissions(filePath);
    permissions |= QFileDevice::ReadOwner;

    if (!QFile::setPermissions(filePath, permissions)) {

        emit messageImageExportFailed(
            requestKey,
            QStringLiteral("Could not set read permissions on exported file")
        );
        return;
    }

    // Verify the committed file before returning its URL to QML.
    QFileInfo exportedInfo(filePath);

    if (!exportedInfo.exists() ||
        !exportedInfo.isFile() ||
        !exportedInfo.isReadable() ||
        exportedInfo.size() != static_cast<qint64>(len)) {

        emit messageImageExportFailed(
            requestKey,
            QStringLiteral("Exported file failed verification")
        );
        return;
    }

    emit messageImageExported(
        requestKey,
        QUrl::fromLocalFile(filePath).toString(),
        safeName
    );
}

// =============================================================
// Message video thumbnails
// =============================================================

void StorageWorker::fetchMessageThumbnail(
    const QString &requestKey,
    const QString &mediaSourceJson,
    quint32 width,
    quint32 height
)
{
    if (!m_matrixClient) {
        emit messageThumbnailFailed(
            requestKey,
            QStringLiteral("No active Matrix session")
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

    if (width == 0 || height == 0 ||
        width > 2048 || height > 2048) {

        emit messageThumbnailFailed(
            requestKey,
            QStringLiteral("Thumbnail dimensions are invalid")
        );
        return;
    }

    const QByteArray sourceBytes = mediaSourceJson.toUtf8();

    uint8_t *data = nullptr;
    uintptr_t len = 0;
    char *error = nullptr;

    const int result = astro_matrix_media_thumbnail(
        m_matrixClient,
        sourceBytes.constData(),
        width,
        height,
        &data,
        &len,
        &error
    );

    if (result != 1) {
        QString message =
            QStringLiteral("Could not download video thumbnail");

        if (error) {
            message = QString::fromUtf8(error);
            astro_string_free(error);
        }

        if (data) {
            astro_media_bytes_free(data, len);
        }

        emit messageThumbnailFailed(requestKey, message);
        return;
    }

    if (error) {
        astro_string_free(error);
    }

    if (!data || len == 0 ||
        len > static_cast<uintptr_t>(INT_MAX)) {

        if (data) {
            astro_media_bytes_free(data, len);
        }

        emit messageThumbnailFailed(
            requestKey,
            QStringLiteral("Downloaded thumbnail is empty or too large")
        );
        return;
    }

    const QByteArray encoded(
        reinterpret_cast<const char *>(data),
        static_cast<int>(len)
    );

    astro_media_bytes_free(data, len);

    QImage image;

    if (!image.loadFromData(encoded)) {
        emit messageThumbnailFailed(
            requestKey,
            QStringLiteral(
                "Downloaded video thumbnail has an unsupported format"
            )
        );
        return;
    }

    if (image.width() > 1024 || image.height() > 1024) {
        image = image.scaled(
            QSize(1024, 1024),
            Qt::KeepAspectRatio,
            Qt::SmoothTransformation
        );
    }

    QByteArray pngData;
    QBuffer buffer(&pngData);

    if (!buffer.open(QIODevice::WriteOnly) ||
        !image.save(&buffer, "PNG")) {

        emit messageThumbnailFailed(
            requestKey,
            QStringLiteral("Could not encode video thumbnail")
        );
        return;
    }

    const QString dataUrl =
        QStringLiteral("data:image/png;base64,") +
        QString::fromLatin1(pngData.toBase64());

    emit messageThumbnailRetrieved(requestKey, dataUrl);
}

// =============================================================
// Message video downloads and local caching
// =============================================================

void StorageWorker::fetchMessageVideo(
    const QString &requestKey,
    const QString &mediaSourceJson,
    const QString &mimeType
)
{
    if (!m_matrixClient) {
        emit messageVideoFailed(
            requestKey,
            QStringLiteral("No active Matrix session")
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

    const QString dataPath =
        QStandardPaths::writableLocation(
            QStandardPaths::AppDataLocation
        );

    if (dataPath.isEmpty()) {
        emit messageVideoFailed(
            requestKey,
            QStringLiteral(
                "Could not determine the application data directory"
            )
        );
        return;
    }

    const QString cachePath =
        QDir(dataPath).filePath(QStringLiteral("video-cache"));

    QDir directory;

    if (!directory.mkpath(cachePath)) {
        emit messageVideoFailed(
            requestKey,
            QStringLiteral("Could not create the video cache directory")
        );
        return;
    }

    QMimeDatabase mimeDatabase;
    const QString normalizedMimeType =
        mimeType.section(QLatin1Char(';'), 0, 0).trimmed().toLower();

    // Prefer conventional extensions for audio formats. Some MIME databases
    // report audio/mpeg as .mpga, for example, while media backends commonly
    // identify MP3 files through the .mp3 extension.
    QString suffix;
    if (normalizedMimeType == QStringLiteral("audio/mpeg") ||
        normalizedMimeType == QStringLiteral("audio/mp3") ||
        normalizedMimeType == QStringLiteral("audio/x-mpeg")) {
        suffix = QStringLiteral("mp3");
    } else if (normalizedMimeType == QStringLiteral("audio/mp4") ||
               normalizedMimeType == QStringLiteral("audio/x-m4a")) {
        suffix = QStringLiteral("m4a");
    } else if (normalizedMimeType == QStringLiteral("audio/aac") ||
               normalizedMimeType == QStringLiteral("audio/x-aac")) {
        suffix = QStringLiteral("aac");
    } else if (normalizedMimeType == QStringLiteral("audio/flac") ||
               normalizedMimeType == QStringLiteral("audio/x-flac")) {
        suffix = QStringLiteral("flac");
    } else if (normalizedMimeType == QStringLiteral("audio/wav") ||
               normalizedMimeType == QStringLiteral("audio/x-wav") ||
               normalizedMimeType == QStringLiteral("audio/wave")) {
        suffix = QStringLiteral("wav");
    } else if (normalizedMimeType == QStringLiteral("audio/ogg") ||
               normalizedMimeType == QStringLiteral("audio/opus") ||
               normalizedMimeType == QStringLiteral("audio/vorbis")) {
        suffix = QStringLiteral("ogg");
    } else if (normalizedMimeType == QStringLiteral("audio/webm")) {
        suffix = QStringLiteral("webm");
    } else if (normalizedMimeType == QStringLiteral("audio/3gpp")) {
        suffix = QStringLiteral("3gp");
    } else if (normalizedMimeType.startsWith(QStringLiteral("audio/"))) {
        suffix = mimeDatabase.mimeTypeForName(normalizedMimeType)
                     .preferredSuffix();
        if (suffix.isEmpty() || suffix == QStringLiteral("bin"))
            suffix = QStringLiteral("audio");
    } else {
        suffix = mimeDatabase.mimeTypeForName(normalizedMimeType)
                     .preferredSuffix();
        if (suffix.isEmpty() || suffix == QStringLiteral("bin"))
            suffix = QStringLiteral("mp4");
    }

    // The request key gives each cached media request a stable filename.
    const QByteArray keyHash =
        QCryptographicHash::hash(
            requestKey.toUtf8(),
            QCryptographicHash::Sha256
        ).toHex();

    const QString filePath =
        QDir(cachePath).filePath(
            QString::fromLatin1(keyHash) +
            QStringLiteral(".") +
            suffix
        );

    const QFileInfo cachedFile(filePath);

    if (cachedFile.exists() &&
        cachedFile.isFile() &&
        cachedFile.isReadable() &&
        cachedFile.size() > 0) {

        QMimeDatabase cachedMimeDatabase;
        const QMimeType cachedMime =
            cachedMimeDatabase.mimeTypeForFile(
                cachedFile,
                QMimeDatabase::MatchContent
            );

        qInfo().noquote()
            << "[AstroVideoDiag] using cached video"
            << "requestKey=" << requestKey
            << "path=" << filePath
            << "size=" << cachedFile.size()
            << "declaredMime=" << mimeType
            << "detectedMime="
            << (cachedMime.isValid()
                ? cachedMime.name()
                : QStringLiteral("unknown"));

        emit messageVideoRetrieved(
            requestKey,
            QUrl::fromLocalFile(filePath).toString()
        );
        return;
    }

    const QByteArray sourceBytes = mediaSourceJson.toUtf8();

    uint8_t *data = nullptr;
    uintptr_t len = 0;
    char *error = nullptr;

    const int result = astro_matrix_video(
        m_matrixClient,
        sourceBytes.constData(),
        &data,
        &len,
        &error
    );

    if (result != 1) {
        QString message =
            QStringLiteral("Could not download message video");

        if (error) {
            message = QString::fromUtf8(error);
            astro_string_free(error);
        }

        if (data) {
            astro_media_bytes_free(data, len);
        }

        emit messageVideoFailed(requestKey, message);
        return;
    }

    if (error) {
        astro_string_free(error);
    }

    if (!data || len == 0 ||
        len > static_cast<uintptr_t>(
            std::numeric_limits<qint64>::max()
        )) {

        if (data) {
            astro_media_bytes_free(data, len);
        }

        emit messageVideoFailed(
            requestKey,
            QStringLiteral("Downloaded video is empty or too large")
        );
        return;
    }

    QSaveFile output(filePath);

    if (!output.open(QIODevice::WriteOnly)) {
        astro_media_bytes_free(data, len);

        emit messageVideoFailed(
            requestKey,
            QStringLiteral("Could not open video cache file: ") +
            output.errorString()
        );
        return;
    }

    const qint64 written = output.write(
        reinterpret_cast<const char *>(data),
        static_cast<qint64>(len)
    );

    astro_media_bytes_free(data, len);

    if (written != static_cast<qint64>(len)) {
        output.cancelWriting();

        emit messageVideoFailed(
            requestKey,
            QStringLiteral("Could not write the complete video to cache")
        );
        return;
    }

    if (!output.commit()) {
        emit messageVideoFailed(
            requestKey,
            QStringLiteral("Could not save cached video: ") +
            output.errorString()
        );
        return;
    }

    const QFileInfo savedFile(filePath);

    if (!savedFile.exists() ||
        !savedFile.isFile() ||
        !savedFile.isReadable() ||
        savedFile.size() != static_cast<qint64>(len)) {

        QFile::remove(filePath);

        emit messageVideoFailed(
            requestKey,
            QStringLiteral("Cached video failed verification")
        );
        return;
    }

    QMimeDatabase savedMimeDatabase;
    const QMimeType savedMime =
        savedMimeDatabase.mimeTypeForFile(
            savedFile,
            QMimeDatabase::MatchContent
        );

    qInfo().noquote()
        << "[AstroVideoDiag] downloaded video cached"
        << "requestKey=" << requestKey
        << "path=" << filePath
        << "size=" << savedFile.size()
        << "declaredMime=" << mimeType
        << "detectedMime="
        << (savedMime.isValid()
            ? savedMime.name()
            : QStringLiteral("unknown"))
        << "suffix=" << suffix;

    emit messageVideoRetrieved(
        requestKey,
        QUrl::fromLocalFile(filePath).toString()
    );
}


// =============================================================
// Matrix room attachment uploads
// =============================================================

struct AstroAttachmentProgressContext {
    StorageWorker *worker = nullptr;
    QString requestKey;
    QString roomId;
};

extern "C" void astroMatrixAttachmentProgress(
    void *context,
    uintptr_t current,
    uintptr_t total
)
{
    auto *progress =
        static_cast<AstroAttachmentProgressContext *>(context);

    if (!progress || !progress->worker)
        return;

    emit progress->worker->matrixAttachmentProgress(
        progress->requestKey,
        progress->roomId,
        static_cast<quint64>(current),
        static_cast<quint64>(total)
    );
}

void StorageWorker::sendRoomAttachment(
    const QString &requestKey,
    const QString &roomId,
    const QString &fileUrl,
    const QString &caption
)
{
    auto fail = [&](const QString &message) {
        emit matrixAttachmentSent(
            requestKey, roomId, QString(), message
        );
    };

    if (!m_matrixClient) {
        fail(QStringLiteral("No active Matrix session"));
        return;
    }

    if (requestKey.isEmpty() || roomId.isEmpty() || fileUrl.isEmpty()) {
        fail(QStringLiteral("Attachment request is incomplete"));
        return;
    }

    const QUrl sourceUrl(fileUrl);

    if (!sourceUrl.isValid() || !sourceUrl.isLocalFile()) {
        fail(QStringLiteral(
            "Content Hub did not provide a local attachment file"
        ));
        return;
    }

    const QFileInfo fileInfo(sourceUrl.toLocalFile());

    if (!fileInfo.exists() ||
        !fileInfo.isFile() ||
        !fileInfo.isReadable()) {
        fail(QStringLiteral(
            "Selected attachment is not a readable file"
        ));
        return;
    }

    constexpr qint64 maximumAttachmentSize =
        256LL * 1024LL * 1024LL;

    if (fileInfo.size() <= 0) {
        fail(QStringLiteral("Selected attachment is empty"));
        return;
    }

    if (fileInfo.size() > maximumAttachmentSize) {
        fail(QStringLiteral(
            "Attachment exceeds Astro's 256 MiB upload limit"
        ));
        return;
    }

    QMimeDatabase mimeDatabase;
    const QMimeType detectedMime =
        mimeDatabase.mimeTypeForFile(
            fileInfo,
            QMimeDatabase::MatchContent
        );

    const QString contentType = detectedMime.isValid()
        ? detectedMime.name()
        : QStringLiteral("application/octet-stream");

    const QString localPath = fileInfo.absoluteFilePath();

    const QByteArray roomBytes = roomId.toUtf8();
    const QByteArray pathBytes = localPath.toUtf8();
    const QByteArray mimeBytes = contentType.toUtf8();
    const QByteArray captionBytes = caption.toUtf8();

    AstroAttachmentProgressContext progressContext;
    progressContext.worker = this;
    progressContext.requestKey = requestKey;
    progressContext.roomId = roomId;

    char *error = nullptr;

    char *eventId = astro_matrix_send_room_attachment(
        m_matrixClient,
        roomBytes.constData(),
        pathBytes.constData(),
        mimeBytes.constData(),
        captionBytes.constData(),
        astroMatrixAttachmentProgress,
        &progressContext,
        &error
    );

    if (!eventId) {
        QString message =
            QStringLiteral("Could not upload attachment");

        if (error) {
            message = QString::fromUtf8(error);
            astro_string_free(error);
        }

        emit matrixAttachmentSent(
            requestKey, roomId, QString(), message
        );
        return;
    }

    const QString result = QString::fromUtf8(eventId);
    astro_string_free(eventId);

    if (error)
        astro_string_free(error);

    emit matrixAttachmentSent(
        requestKey, roomId, result, QString()
    );
}


void StorageWorker::sendRoomVoiceMessage(
    const QString &requestKey,
    const QString &roomId,
    const QString &fileUrl,
    qint64 durationMs
)
{
    auto fail = [&](const QString &message) {
        emit matrixAttachmentSent(requestKey, roomId, QString(), message);
    };

    if (!m_matrixClient) {
        fail(QStringLiteral("No active Matrix session"));
        return;
    }

    const QUrl sourceUrl(fileUrl);
    if (requestKey.isEmpty() || roomId.isEmpty() ||
        !sourceUrl.isValid() || !sourceUrl.isLocalFile() ||
        durationMs <= 0 || durationMs > 5 * 60 * 1000) {
        fail(QStringLiteral("Voice message request is invalid"));
        return;
    }

    const QFileInfo fileInfo(sourceUrl.toLocalFile());
    if (!fileInfo.exists() || !fileInfo.isFile() || !fileInfo.isReadable()) {
        fail(QStringLiteral("The recorded voice message is not readable"));
        return;
    }
    if (fileInfo.size() <= 44 || fileInfo.size() > 64LL * 1024LL * 1024LL) {
        fail(QStringLiteral("Voice message is empty or exceeds the 64 MiB limit"));
        return;
    }

    const QString localPath = fileInfo.absoluteFilePath();
    const QByteArray roomBytes = roomId.toUtf8();
    const QByteArray pathBytes = localPath.toUtf8();

    AstroAttachmentProgressContext progressContext;
    progressContext.worker = this;
    progressContext.requestKey = requestKey;
    progressContext.roomId = roomId;

    char *error = nullptr;
    char *eventId = astro_matrix_send_room_voice_message(
        m_matrixClient,
        roomBytes.constData(),
        pathBytes.constData(),
        static_cast<uint64_t>(durationMs),
        astroMatrixAttachmentProgress,
        &progressContext,
        &error
    );

    if (!eventId) {
        QString message = QStringLiteral("Could not upload voice message");
        if (error) {
            message = QString::fromUtf8(error);
            astro_string_free(error);
        }
        emit matrixAttachmentSent(requestKey, roomId, QString(), message);
        return;
    }

    const QString result = QString::fromUtf8(eventId);
    astro_string_free(eventId);
    if (error)
        astro_string_free(error);

    // The Rust send path has read the temporary file into its upload buffer.
    // Remove the plaintext recording as soon as the upload completes.
    QFile::remove(localPath);
    emit matrixAttachmentSent(requestKey, roomId, result, QString());
}


// =============================================================
// Message PDF downloads and bounded local caching
// =============================================================

void StorageWorker::fetchMessagePdf(
    const QString &requestKey,
    const QString &mediaSourceJson
)
{
    constexpr uintptr_t MaxPdfBytes = 64u * 1024u * 1024u;
    auto fail = [this, &requestKey](const QString &message) {
        emit messagePdfFailed(requestKey, message);
    };

    if (!m_matrixClient) {
        fail(QStringLiteral("No active Matrix session"));
        return;
    }
    if (requestKey.isEmpty() || mediaSourceJson.isEmpty()) {
        fail(QStringLiteral("Request key or media source is empty"));
        return;
    }

    const QString dataPath =
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    if (dataPath.isEmpty()) {
        fail(QStringLiteral("Could not determine the application data directory"));
        return;
    }

    const QString cachePath = QDir(dataPath).filePath(QStringLiteral("pdf-cache"));
    if (!QDir().mkpath(cachePath)) {
        fail(QStringLiteral("Could not create the PDF cache directory"));
        return;
    }

    const QByteArray keyHash = QCryptographicHash::hash(
        requestKey.toUtf8(), QCryptographicHash::Sha256).toHex();
    const QString filePath = QDir(cachePath).filePath(
        QString::fromLatin1(keyHash) + QStringLiteral(".pdf"));

    const QFileInfo cached(filePath);
    if (cached.isFile() && cached.isReadable() &&
        cached.size() > 0 && cached.size() <= static_cast<qint64>(MaxPdfBytes)) {
        QFile verify(filePath);
        if (verify.open(QIODevice::ReadOnly) &&
            verify.read(1024).contains("%PDF-")) {
            emit messagePdfRetrieved(requestKey,
                QUrl::fromLocalFile(filePath).toString());
            return;
        }
    }

    const QByteArray sourceBytes = mediaSourceJson.toUtf8();
    uint8_t *data = nullptr;
    uintptr_t len = 0;
    char *error = nullptr;
    const int result = astro_matrix_video(
        m_matrixClient, sourceBytes.constData(), &data, &len, &error);

    if (result != 1) {
        QString message = QStringLiteral("Could not download the PDF attachment");
        if (error) {
            message = QString::fromUtf8(error);
            astro_string_free(error);
        }
        if (data)
            astro_media_bytes_free(data, len);
        fail(message);
        return;
    }
    if (error)
        astro_string_free(error);

    if (!data || len == 0 || len > MaxPdfBytes) {
        if (data)
            astro_media_bytes_free(data, len);
        fail(QStringLiteral("PDF is empty or exceeds the 64 MiB limit"));
        return;
    }

    const QByteArray header(reinterpret_cast<const char *>(data),
                            static_cast<int>(qMin<uintptr_t>(len, 1024)));
    if (!header.contains("%PDF-")) {
        astro_media_bytes_free(data, len);
        fail(QStringLiteral("The attachment does not contain a valid PDF header"));
        return;
    }

    QSaveFile output(filePath);
    if (!output.open(QIODevice::WriteOnly)) {
        astro_media_bytes_free(data, len);
        fail(QStringLiteral("Could not open PDF cache file: ") + output.errorString());
        return;
    }
    const qint64 written = output.write(
        reinterpret_cast<const char *>(data), static_cast<qint64>(len));
    astro_media_bytes_free(data, len);
    if (written != static_cast<qint64>(len)) {
        output.cancelWriting();
        fail(QStringLiteral("Could not write the complete PDF to cache"));
        return;
    }
    if (!output.commit()) {
        fail(QStringLiteral("Could not save cached PDF: ") + output.errorString());
        return;
    }

    const QFileInfo saved(filePath);
    QFile verify(filePath);
    if (!saved.isFile() || !saved.isReadable() ||
        saved.size() != static_cast<qint64>(len) ||
        !verify.open(QIODevice::ReadOnly) || !verify.read(1024).contains("%PDF-")) {
        QFile::remove(filePath);
        fail(QStringLiteral("Cached PDF failed verification"));
        return;
    }

    emit messagePdfRetrieved(requestKey, QUrl::fromLocalFile(filePath).toString());
}
