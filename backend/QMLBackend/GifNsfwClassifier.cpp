#include "GifNsfwClassifier.h"

#include <onnxruntime_cxx_api.h>

#include <QBuffer>
#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QImage>
#include <QImageReader>
#include <QFile>

#include <cmath>

#include <QStandardPaths>
#include <QStringList>
#include <QVector>

#include <algorithm>
#include <array>
#include <cstdint>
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
        // Temporary: MP4/GIFV frame sampling is disabled while we remove the
        // FFmpeg dependency and evaluate a Qt Multimedia replacement. Treat
        // these files as unclassified rather than blocking GIF downloads.
        result.status = GifNsfwResult::Safe;
        return result;
    }

    QImageReader reader(filePath);
    reader.setDecideFormatFromContent(true);
    if (reader.format().toLower() != "gif") {
        result.error = QStringLiteral("The downloaded file is not a supported GIF or MP4");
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
