#include "GifNsfwClassifier.h"

#include <onnxruntime_cxx_api.h>

#include <QBuffer>
#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QImage>
#include <QImageReader>
#include <QMediaContent>
#include <QMediaPlayer>
#include <QVideoProbe>
#include <QVideoFrame>
#include <QAbstractVideoBuffer>
#include <QEventLoop>
#include <QTimer>
#include <QFile>

#include <cmath>

#include <QStandardPaths>
#include <QStringList>
#include <QVector>

#include <algorithm>
#include <array>
#include <memory>
#include <vector>

namespace {
constexpr int kFrameSize = 224;
constexpr int kResizeSize = 256;
constexpr int kMaximumFrames = 8;
constexpr float kUnsafeThreshold = 0.5f;

struct Runtime
{
    Ort::Env env{ORT_LOGGING_LEVEL_WARNING, "AstroGIFNSFW"};
    Ort::SessionOptions options;
    std::unique_ptr<Ort::Session> session;
    std::string inputName;
    std::string outputName;
    QString error;

    Runtime()
    {
        try {
            options.SetIntraOpNumThreads(2);
            options.SetInterOpNumThreads(1);
            options.SetExecutionMode(ExecutionMode::ORT_SEQUENTIAL);
            options.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_ALL);

            const QString appDir = QCoreApplication::applicationDirPath();
            QStringList candidates;
#ifdef ASTRO_NSFW_MODEL_INSTALL_PATH
            candidates.append(QStringLiteral(ASTRO_NSFW_MODEL_INSTALL_PATH));
#endif
            candidates << QDir::current().filePath("assets/models/open-nsfw.onnx")
                       << QDir(appDir).filePath("assets/models/open-nsfw.onnx")
                       << QDir(appDir).filePath("../assets/models/open-nsfw.onnx")
                       << QStringLiteral("/assets/models/open-nsfw.onnx")
                       << QDir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation))
                              .filePath("assets/models/open-nsfw.onnx");
            QString modelPath;
            for (const QString &candidate : candidates) {
                if (QFileInfo::exists(candidate)) {
                    modelPath = QFileInfo(candidate).canonicalFilePath();
                    break;
                }
            }
            if (modelPath.isEmpty()) {
                error = QStringLiteral("The bundled OpenNSFW model could not be found");
                return;
            }

            const QByteArray encodedModelPath = QFile::encodeName(modelPath);
            session.reset(new Ort::Session(
                env, encodedModelPath.constData(), options));
            Ort::AllocatorWithDefaultOptions allocator;
            auto input = session->GetInputNameAllocated(0, allocator);
            auto output = session->GetOutputNameAllocated(0, allocator);
            inputName = input.get();
            outputName = output.get();
        } catch (const Ort::Exception &e) {
            error = QString::fromUtf8(e.what());
        } catch (...) {
            error = QStringLiteral("Could not initialise the NSFW classifier");
        }
    }
};

Runtime &runtime()
{
    static Runtime instance;
    return instance;
}

bool scoreImage(const QImage &source, float *score, QString *error)
{
    Runtime &rt = runtime();
    if (!rt.session) {
        *error = rt.error.isEmpty()
            ? QStringLiteral("ONNX Runtime is unavailable") : rt.error;
        return false;
    }

    // Match the pinned ONNX model's reference preprocessing:
    // resize 256x256, centre-crop 224x224, JPEG round-trip, RGB->BGR,
    // subtract [104,117,123]. The model consumes NHWC, not NCHW.
    QImage resized = source.convertToFormat(QImage::Format_RGB888)
                         .scaled(kResizeSize, kResizeSize,
                                 Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    QImage cropped = resized.copy(
        (kResizeSize - kFrameSize) / 2,
        (kResizeSize - kFrameSize) / 2,
        kFrameSize, kFrameSize
    );
    QByteArray jpeg;
    QBuffer buffer(&jpeg);
    if (!buffer.open(QIODevice::WriteOnly) || !cropped.save(&buffer, "JPEG", 75)) {
        *error = QStringLiteral("Could not preprocess a GIF frame");
        return false;
    }
    QImage decoded;
    if (!decoded.loadFromData(jpeg, "JPEG")) {
        *error = QStringLiteral("Could not decode a preprocessed GIF frame");
        return false;
    }
    const QImage image = decoded.convertToFormat(QImage::Format_RGB888);

    // NHWC, with BGR channels and the model's training mean subtracted.
    std::vector<float> input(kFrameSize * kFrameSize * 3);
    for (int y = 0; y < kFrameSize; ++y) {
        const uchar *line = image.constScanLine(y);
        for (int x = 0; x < kFrameSize; ++x) {
            const int pixel = x * 3;
            const int index = (y * kFrameSize + x) * 3;
            input[index] = float(line[pixel + 2]) - 104.0f;
            input[index + 1] = float(line[pixel + 1]) - 117.0f;
            input[index + 2] = float(line[pixel]) - 123.0f;
        }
    }

    try {
        const std::array<int64_t, 4> shape{{1, kFrameSize, kFrameSize, 3}};
        auto memory = Ort::MemoryInfo::CreateCpu(
            OrtArenaAllocator, OrtMemTypeDefault);
        auto tensor = Ort::Value::CreateTensor<float>(
            memory, input.data(), input.size(), shape.data(), shape.size());
        const char *inputNames[] = {rt.inputName.c_str()};
        const char *outputNames[] = {rt.outputName.c_str()};
        auto outputs = rt.session->Run(
            Ort::RunOptions{nullptr}, inputNames, &tensor, 1,
            outputNames, 1);
        if (outputs.empty() || !outputs[0].IsTensor()) {
            *error = QStringLiteral("The NSFW model returned an invalid result");
            return false;
        }
        const auto info = outputs[0].GetTensorTypeAndShapeInfo();
        if (info.GetElementCount() != 2) {
            *error = QStringLiteral("The NSFW model returned an unexpected output shape");
            return false;
        }
        const float *probabilities = outputs[0].GetTensorData<float>();
        *score = probabilities[1];
        if (!std::isfinite(*score) || *score < 0.0f || *score > 1.0f) {
            *error = QStringLiteral("The NSFW model returned an invalid probability");
            return false;
        }
        return true;
    } catch (const Ort::Exception &e) {
        *error = QString::fromUtf8(e.what());
        return false;
    }
}


QImage videoFrameToImage(const QVideoFrame &source)
{
    QVideoFrame frame(source);
    if (!frame.isValid() || !frame.map(QAbstractVideoBuffer::ReadOnly))
        return QImage();

    const int width = frame.width();
    const int height = frame.height();
    if (width <= 0 || height <= 0 || width > 4096 || height > 4096 ||
        static_cast<qint64>(width) * height > 4 * 1024 * 1024) {
        frame.unmap();
        return QImage();
    }
    const QVideoFrame::PixelFormat pixelFormat = frame.pixelFormat();
    const QImage::Format imageFormat =
        QVideoFrame::imageFormatFromPixelFormat(pixelFormat);
    QImage image;

    if (imageFormat != QImage::Format_Invalid && frame.planeCount() == 1) {
        image = QImage(frame.bits(), width, height,
                       frame.bytesPerLine(), imageFormat).copy();
    } else if ((pixelFormat == QVideoFrame::Format_YUV420P ||
                pixelFormat == QVideoFrame::Format_YV12 ||
                pixelFormat == QVideoFrame::Format_NV12 ||
                pixelFormat == QVideoFrame::Format_NV21) &&
               frame.planeCount() >= 2 && width > 0 && height > 0) {
        const uchar *yPlane = frame.bits(0);
        const uchar *plane1 = frame.bits(1);
        const uchar *plane2 = frame.planeCount() > 2 ? frame.bits(2) : nullptr;
        const int yStride = frame.bytesPerLine(0);
        const int chromaStride = frame.bytesPerLine(1);
        const int chromaWidth = (width + 1) / 2;
        const int chromaHeight = (height + 1) / 2;
        const bool planar = pixelFormat == QVideoFrame::Format_YUV420P ||
                            pixelFormat == QVideoFrame::Format_YV12;
        const bool vuOrder = pixelFormat == QVideoFrame::Format_YV12 ||
                             pixelFormat == QVideoFrame::Format_NV21;
        const int chroma2Stride = planar ? frame.bytesPerLine(2) : 0;
        const bool validPlanes =
            yPlane && plane1 && (!planar || plane2) &&
            yStride >= width &&
            chromaStride >= (planar ? chromaWidth : chromaWidth * 2) &&
            (!planar || chroma2Stride >= chromaWidth) &&
            qint64(yStride) * height <= frame.mappedBytes(0) &&
            qint64(chromaStride) * chromaHeight <= frame.mappedBytes(1) &&
            (!planar || qint64(chroma2Stride) * chromaHeight <= frame.mappedBytes(2));

        if (validPlanes) {
            image = QImage(width, height, QImage::Format_RGB32);
            for (int y = 0; y < height; ++y) {
                const uchar *yLine = yPlane + y * yStride;
                QRgb *destination = reinterpret_cast<QRgb *>(image.scanLine(y));
                const int cy = y / 2;
                const uchar *chromaLine1 = plane1 + cy * chromaStride;
                const uchar *chromaLine2 = planar
                    ? plane2 + cy * chroma2Stride : nullptr;
                for (int x = 0; x < width; ++x) {
                    const int cx = x / 2;
                    int u = 128;
                    int v = 128;
                    if (planar) {
                        const uchar first = chromaLine1[cx];
                        const uchar second = chromaLine2[cx];
                        u = vuOrder ? second : first;
                        v = vuOrder ? first : second;
                    } else {
                        const uchar first = chromaLine1[cx * 2];
                        const uchar second = chromaLine1[cx * 2 + 1];
                        u = vuOrder ? second : first;
                        v = vuOrder ? first : second;
                    }

                    const int c = qMax(0, int(yLine[x]) - 16);
                    const int d = u - 128;
                    const int e = v - 128;
                    const int red = qBound(0, (298 * c + 409 * e + 128) >> 8, 255);
                    const int green = qBound(0, (298 * c - 100 * d - 208 * e + 128) >> 8, 255);
                    const int blue = qBound(0, (298 * c + 516 * d + 128) >> 8, 255);
                    destination[x] = qRgb(red, green, blue);
                }
            }
        }
    }

    frame.unmap();
    return image;
}

bool sampleVideoFrames(const QString &filePath, QVector<QImage> *frames,
                       QString *error)
{
    if (!frames || !error)
        return false;

    QMediaPlayer player;
    QVideoProbe probe;
    if (!probe.setSource(&player)) {
        *error = QStringLiteral("Qt Multimedia could not attach a video frame probe");
        return false;
    }

    QString playbackError;
    QEventLoop loadLoop;
    QTimer loadTimer;
    loadTimer.setSingleShot(true);

    QObject::connect(&player, &QMediaPlayer::mediaStatusChanged,
                     &loadLoop, [&loadLoop](QMediaPlayer::MediaStatus status) {
        if (status == QMediaPlayer::LoadedMedia ||
            status == QMediaPlayer::InvalidMedia ||
            status == QMediaPlayer::NoMedia) {
            loadLoop.quit();
        }
    });
    QObject::connect(&player,
                     QOverload<QMediaPlayer::Error>::of(&QMediaPlayer::error),
                     &loadLoop, [&player, &playbackError, &loadLoop](QMediaPlayer::Error) {
        playbackError = player.errorString();
        loadLoop.quit();
    });
    QObject::connect(&loadTimer, &QTimer::timeout,
                     &loadLoop, &QEventLoop::quit);

    player.setMuted(true);
    player.setVolume(0);
    player.setMedia(QMediaContent(QUrl::fromLocalFile(filePath)));
    loadTimer.start(10000);
    if (player.mediaStatus() != QMediaPlayer::LoadedMedia &&
        player.mediaStatus() != QMediaPlayer::InvalidMedia) {
        loadLoop.exec();
    }
    loadTimer.stop();

    if (player.mediaStatus() != QMediaPlayer::LoadedMedia) {
        *error = playbackError.isEmpty()
            ? QStringLiteral("Qt Multimedia could not load this video")
            : playbackError;
        player.stop();
        return false;
    }

    const qint64 duration = player.duration();
    if (!player.isSeekable()) {
        *error = QStringLiteral("This video backend does not support seeking for frame sampling");
        player.stop();
        return false;
    }
    if (duration <= 0) {
        *error = QStringLiteral("Qt Multimedia did not report a valid video duration");
        player.stop();
        return false;
    }

    const int sampleCount = kMaximumFrames;
    frames->clear();
    frames->reserve(sampleCount);

    for (int sample = 0; sample < sampleCount; ++sample) {
        const qint64 targetMs = qMin(
            duration - 1,
            qMax<qint64>(0, ((qint64(sample) * 2 + 1) * duration) /
                              (qint64(sampleCount) * 2)));

        QImage captured;
        QEventLoop frameLoop;
        QTimer frameTimer;
        frameTimer.setSingleShot(true);

        const QMetaObject::Connection frameConnection = QObject::connect(
            &probe, &QVideoProbe::videoFrameProbed,
            &frameLoop, [&captured, &frameLoop, targetMs](const QVideoFrame &frame) {
                if (!frame.isValid())
                    return;
                const qint64 timestamp = frame.startTime();
                if (timestamp >= 0 && timestamp + 150000 < targetMs * 1000)
                    return;
                const QImage image = videoFrameToImage(frame);
                if (image.isNull())
                    return;
                captured = image;
                frameLoop.quit();
            });

        QObject::connect(&frameTimer, &QTimer::timeout,
                         &frameLoop, &QEventLoop::quit);
        player.setPosition(targetMs);
        player.play();
        frameTimer.start(3000);
        frameLoop.exec();
        frameTimer.stop();
        QObject::disconnect(frameConnection);
        player.pause();

        if (captured.isNull()) {
            *error = QStringLiteral("Qt Multimedia did not provide a frame at a sampled position");
            player.stop();
            return false;
        }
        frames->append(captured);
    }

    player.stop();
    if (frames->isEmpty()) {
        *error = QStringLiteral("Qt Multimedia did not decode any video frames");
        return false;
    }
    return true;
}


} // namespace

GifNsfwResult GifNsfwClassifier::classify(const QString &filePath)
{
    GifNsfwResult result;
    QFile file(filePath);
    if (!file.open(QIODevice::ReadOnly)) {
        result.error = QStringLiteral("Could not open the downloaded animated media");
        return result;
    }
    const QByteArray signature = file.read(12);
    file.close();

    const bool isMp4 = signature.size() >= 12 &&
                       signature.mid(4, 4) == QByteArray("ftyp", 4);
    if (isMp4) {
        QVector<QImage> frames;
        if (!sampleVideoFrames(filePath, &frames, &result.error))
            return result;

        float maximumScore = 0.0f;
        for (const QImage &frame : frames) {
            float score = 0.0f;
            if (!scoreImage(frame, &score, &result.error))
                return result;
            maximumScore = std::max(maximumScore, score);
        }
        result.score = maximumScore;
        result.status = maximumScore >= kUnsafeThreshold
            ? GifNsfwResult::Unsafe : GifNsfwResult::Safe;
        return result;
    }

    QImageReader reader(filePath);
    reader.setDecideFormatFromContent(true);
    if (reader.format().toLower() != "gif") {
        result.error = QStringLiteral("The downloaded file is not a supported GIF");
        return result;
    }

    const int frameCount = reader.imageCount();
    if (frameCount <= 0) {
        result.error = QStringLiteral("Could not determine the GIF frame count");
        return result;
    }

    const int samples = std::min(frameCount, kMaximumFrames);
    float maximumScore = 0.0f;
    for (int sample = 0; sample < samples; ++sample) {
        const int frameIndex = samples == 1 ? 0
            : int((qint64(sample) * (frameCount - 1)) / (samples - 1));
        if (!reader.jumpToImage(frameIndex)) {
            result.error = QStringLiteral("Could not seek to a sampled GIF frame");
            return result;
        }
        const QImage frame = reader.read();
        if (frame.isNull()) {
            result.error = QStringLiteral("Could not decode a sampled GIF frame");
            return result;
        }
        float score = 0.0f;
        if (!scoreImage(frame, &score, &result.error))
            return result;
        maximumScore = std::max(maximumScore, score);
    }

    result.score = maximumScore;
    result.status = maximumScore >= kUnsafeThreshold
        ? GifNsfwResult::Unsafe : GifNsfwResult::Safe;
    return result;
}
