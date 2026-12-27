
#include "StorageWorker.h"
#include "RustError.h"
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
#include "PulseAudioScreenShareCapture.h"
#endif

#include <QMutexLocker>
#include <thread>
#include <exception>
#include <QDebug>
#include <QElapsedTimer>
#include <QAbstractVideoSurface>
#include <QAbstractVideoBuffer>
#include <QVideoFrame>
#include <QCameraInfo>
#include <QCameraViewfinderSettings>
#include <QStringList>
#include <QImage>
#include <QImageReader>
#include <QFileInfo>
#include <QDir>
#include <QTemporaryFile>
#include <QMimeDatabase>
#include <QUrl>
#include <QVideoSurfaceFormat>
#include <QOpenGLContext>
#include <QOffscreenSurface>
#include <QOpenGLFunctions>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <cstring>
#if defined(__aarch64__) || defined(__ARM_NEON)
#include <arm_neon.h>
#endif
#include <algorithm>
#include <cmath>

#include <QByteArray>
#include <QAtomicInt>
#include <QMetaObject>
#include <QThread>
#include <QThreadPool>
#include <QRunnable>
#include <QVector>
#include <QSharedPointer>
#include <QCoreApplication>
#include <QFileInfo>
#include <QProcess>
#include <QtEndian>
#include <limits>
#include <memory>
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
#include <unistd.h>
#endif

#include <QDebug>

// MatrixRTC camera, audio, video and screen-share capture implementation.

namespace {

#if defined(__aarch64__) || defined(__ARM_NEON)
static inline void rgbaToYRowNeon(
    const uchar *source,
    uchar *destination,
    int width
)
{
    const uint8x8_t coeffR = vdup_n_u8(66);
    const uint8x8_t coeffG = vdup_n_u8(129);
    const uint8x8_t coeffB = vdup_n_u8(25);

    int x = 0;
    for (; x + 16 <= width; x += 16) {
        const uint8x16x4_t rgba = vld4q_u8(source + x * 4);

        uint16x8_t yLow = vmull_u8(vget_low_u8(rgba.val[0]), coeffR);
        yLow = vmlal_u8(yLow, vget_low_u8(rgba.val[1]), coeffG);
        yLow = vmlal_u8(yLow, vget_low_u8(rgba.val[2]), coeffB);
        yLow = vaddq_u16(yLow, vdupq_n_u16(128));
        yLow = vshrq_n_u16(yLow, 8);
        yLow = vaddq_u16(yLow, vdupq_n_u16(16));

        uint16x8_t yHigh = vmull_u8(vget_high_u8(rgba.val[0]), coeffR);
        yHigh = vmlal_u8(yHigh, vget_high_u8(rgba.val[1]), coeffG);
        yHigh = vmlal_u8(yHigh, vget_high_u8(rgba.val[2]), coeffB);
        yHigh = vaddq_u16(yHigh, vdupq_n_u16(128));
        yHigh = vshrq_n_u16(yHigh, 8);
        yHigh = vaddq_u16(yHigh, vdupq_n_u16(16));

        const uint8x8_t low = vqmovun_s16(vreinterpretq_s16_u16(yLow));
        const uint8x8_t high = vqmovun_s16(vreinterpretq_s16_u16(yHigh));
        vst1q_u8(destination + x, vcombine_u8(low, high));
    }

    for (; x < width; ++x) {
        const int r = source[x * 4];
        const int g = source[x * 4 + 1];
        const int b = source[x * 4 + 2];
        destination[x] = static_cast<uchar>(
            qBound(0, ((66 * r + 129 * g + 25 * b + 128) >> 8) + 16, 255)
        );
    }
}

static void rgbaToChromaRowsNeon(
    const uchar *row0,
    const uchar *row1,
    uchar *uOut,
    uchar *vOut,
    int width
)
{
    const int vectorWidth = width & ~15;
    int x = 0;
    for (; x < vectorWidth; x += 16) {
        const uint8x16x4_t top = vld4q_u8(row0 + x * 4);
        const uint8x16x4_t bottom = vld4q_u8(row1 + x * 4);

        const uint16x8_t rTop = vcombine_u16(
            vpaddl_u8(vget_low_u8(top.val[0])),
            vpaddl_u8(vget_high_u8(top.val[0]))
        );
        const uint16x8_t gTop = vcombine_u16(
            vpaddl_u8(vget_low_u8(top.val[1])),
            vpaddl_u8(vget_high_u8(top.val[1]))
        );
        const uint16x8_t bTop = vcombine_u16(
            vpaddl_u8(vget_low_u8(top.val[2])),
            vpaddl_u8(vget_high_u8(top.val[2]))
        );
        const uint16x8_t rBottom = vcombine_u16(
            vpaddl_u8(vget_low_u8(bottom.val[0])),
            vpaddl_u8(vget_high_u8(bottom.val[0]))
        );
        const uint16x8_t gBottom = vcombine_u16(
            vpaddl_u8(vget_low_u8(bottom.val[1])),
            vpaddl_u8(vget_high_u8(bottom.val[1]))
        );
        const uint16x8_t bBottom = vcombine_u16(
            vpaddl_u8(vget_low_u8(bottom.val[2])),
            vpaddl_u8(vget_high_u8(bottom.val[2]))
        );

        const uint16x8_t rounding = vdupq_n_u16(2);
        const int16x8_t r = vreinterpretq_s16_u16(vshrq_n_u16(
            vaddq_u16(vaddq_u16(rTop, rBottom), rounding), 2));
        const int16x8_t g = vreinterpretq_s16_u16(vshrq_n_u16(
            vaddq_u16(vaddq_u16(gTop, gBottom), rounding), 2));
        const int16x8_t b = vreinterpretq_s16_u16(vshrq_n_u16(
            vaddq_u16(vaddq_u16(bTop, bBottom), rounding), 2));

        int16x8_t u = vmulq_n_s16(r, -38);
        u = vmlaq_n_s16(u, g, -74);
        u = vmlaq_n_s16(u, b, 112);
        u = vaddq_s16(u, vdupq_n_s16(128));
        u = vshrq_n_s16(u, 8);
        u = vaddq_s16(u, vdupq_n_s16(128));

        int16x8_t v = vmulq_n_s16(r, 112);
        v = vmlaq_n_s16(v, g, -94);
        v = vmlaq_n_s16(v, b, -18);
        v = vaddq_s16(v, vdupq_n_s16(128));
        v = vshrq_n_s16(v, 8);
        v = vaddq_s16(v, vdupq_n_s16(128));

        const int outputOffset = x / 2;
        vst1_u8(uOut + outputOffset, vqmovun_s16(u));
        vst1_u8(vOut + outputOffset, vqmovun_s16(v));
    }

    for (; x < width; x += 2) {
        const uchar *p00 = row0 + x * 4;
        const uchar *p01 = p00 + 4;
        const uchar *p10 = row1 + x * 4;
        const uchar *p11 = p10 + 4;
        const int r = (p00[0] + p01[0] + p10[0] + p11[0] + 2) / 4;
        const int g = (p00[1] + p01[1] + p10[1] + p11[1] + 2) / 4;
        const int b = (p00[2] + p01[2] + p10[2] + p11[2] + 2) / 4;
        const int index = x / 2;
        uOut[index] = static_cast<uchar>(qBound(
            0, ((-38 * r - 74 * g + 112 * b + 128) >> 8) + 128, 255));
        vOut[index] = static_cast<uchar>(qBound(
            0, ((112 * r - 94 * g - 18 * b + 128) >> 8) + 128, 255));
    }
}

#endif

bool transformI420Frame(
    const QByteArray &source,
    int sourceWidth,
    int sourceHeight,
    int targetWidth,
    int targetHeight,
    bool rotate270,
    QByteArray &output
)
{
    if (sourceWidth < 2 || sourceHeight < 2 ||
        targetWidth < 2 || targetHeight < 2 ||
        (sourceWidth & 1) || (sourceHeight & 1) ||
        (targetWidth & 1) || (targetHeight & 1) ||
        source.size() != sourceWidth * sourceHeight * 3 / 2) {
        return false;
    }

    if (!rotate270 &&
        sourceWidth == targetWidth &&
        sourceHeight == targetHeight) {
        if (output.size() != source.size())
            output.resize(source.size());
        std::memcpy(output.data(), source.constData(),
                    static_cast<size_t>(source.size()));
        return true;
    }

    const int rotatedWidth = rotate270 ? sourceHeight : sourceWidth;
    const int rotatedHeight = rotate270 ? sourceWidth : sourceHeight;

    int cropWidth = rotatedWidth;
    int cropHeight = rotatedHeight;
    int cropX = 0;
    int cropY = 0;

    // Match VideoOutput.PreserveAspectCrop: fill the target and crop the
    // excess from the centre rather than stretching the camera image.
    if (static_cast<qint64>(rotatedWidth) * targetHeight >
        static_cast<qint64>(rotatedHeight) * targetWidth) {
        cropWidth = (rotatedHeight * targetWidth / targetHeight) & ~1;
        cropX = ((rotatedWidth - cropWidth) / 2) & ~1;
    } else {
        cropHeight = (rotatedWidth * targetHeight / targetWidth) & ~1;
        cropY = ((rotatedHeight - cropHeight) / 2) & ~1;
    }

    const int sourceYSize = sourceWidth * sourceHeight;
    const int sourceChromaSize = sourceYSize / 4;
    const int targetYSize = targetWidth * targetHeight;
    const int targetChromaSize = targetYSize / 4;

    const int outputSize = targetYSize + targetChromaSize * 2;
    // Reuse the surface-owned destination while dimensions stay constant.
    // The pending-frame gate prevents another conversion until the queued
    // submission has finished consuming its implicitly-shared snapshot.
    if (output.size() != outputSize)
        output.resize(outputSize);

    const uchar *sourceY =
        reinterpret_cast<const uchar *>(source.constData());
    const uchar *sourceU = sourceY + sourceYSize;
    const uchar *sourceV = sourceU + sourceChromaSize;
    uchar *targetY = reinterpret_cast<uchar *>(output.data());
    uchar *targetU = targetY + targetYSize;
    uchar *targetV = targetU + targetChromaSize;

    // Fuse rotation, centre crop and nearest-neighbour scaling into a
    // single source-to-destination pass per I420 plane. The previous
    // implementation allocated and filled a complete rotated temporary
    // plane before reading it again to crop/scale. Direct coordinate
    // mapping produces the same pixel selection without those allocations
    // or the extra full-frame memory pass.
    auto transformPlane = [rotate270](
        const uchar *input,
        int inputWidth,
        int inputHeight,
        uchar *destination,
        int outputWidth,
        int outputHeight,
        int left,
        int top,
        int cropPlaneWidth,
        int cropPlaneHeight
    ) {
        for (int y = 0; y < outputHeight; ++y) {
            const int rotatedY = top +
                std::min(cropPlaneHeight - 1,
                         y * cropPlaneHeight / outputHeight);
            uchar *destinationRow =
                destination + y * outputWidth;

            for (int x = 0; x < outputWidth; ++x) {
                const int rotatedX = left +
                    std::min(cropPlaneWidth - 1,
                             x * cropPlaneWidth / outputWidth);

                const int sourceX = rotate270
                    ? inputWidth - 1 - rotatedY
                    : rotatedX;
                const int sourceY = rotate270
                    ? rotatedX
                    : rotatedY;

                // Keep the mapped coordinates bounded even when unusual
                // aspect ratios produce an edge-aligned crop.
                const int boundedX =
                    std::min(inputWidth - 1, std::max(0, sourceX));
                const int boundedY =
                    std::min(inputHeight - 1, std::max(0, sourceY));

                destinationRow[x] =
                    input[boundedY * inputWidth + boundedX];
            }
        }
    };

    transformPlane(
        sourceY, sourceWidth, sourceHeight,
        targetY, targetWidth, targetHeight,
        cropX, cropY, cropWidth, cropHeight
    );
    transformPlane(
        sourceU, sourceWidth / 2, sourceHeight / 2,
        targetU, targetWidth / 2, targetHeight / 2,
        cropX / 2, cropY / 2, cropWidth / 2, cropHeight / 2
    );
    transformPlane(
        sourceV, sourceWidth / 2, sourceHeight / 2,
        targetV, targetWidth / 2, targetHeight / 2,
        cropX / 2, cropY / 2, cropWidth / 2, cropHeight / 2
    );

    return true;
}


struct ScreenShareI420FrameOwner
{
    AstroRtcI420Frame *frame = nullptr;

    ~ScreenShareI420FrameOwner()
    {
        if (frame)
            astro_matrix_free_rtc_screenshare_frame(frame);
    }
};


bool mirRgbaFrameToI420(
    const uchar *source, int sourceStride, int width, int height,
    uchar *yOut, int strideY,
    uchar *uOut, int strideU,
    uchar *vOut, int strideV
)
{
    if (!source || !yOut || !uOut || !vOut ||
        width < 2 || height < 2 || (width & 1) || (height & 1) ||
        sourceStride < width * 4 ||
        strideY < width || strideU < width / 2 || strideV < width / 2)
        return false;

    auto clamp = [](int value) -> uchar {
        return static_cast<uchar>(qBound(0, value, 255));
    };
    for (int row = 0; row < height; ++row) {
        const uchar *sourceRow = source + (height - 1 - row) * sourceStride;
        uchar *destinationRow = yOut + row * strideY;
#if defined(__aarch64__) || defined(__ARM_NEON)
        rgbaToYRowNeon(sourceRow, destinationRow, width);
#else
        for (int col = 0; col < width; ++col) {
            const uchar *pixel = sourceRow + col * 4;
            destinationRow[col] = clamp(
                ((66 * pixel[0] + 129 * pixel[1] + 25 * pixel[2] + 128) >> 8) + 16);
        }
#endif
    }
    for (int row = 0; row < height; row += 2) {
        const uchar *row0 = source + (height - 1 - row) * sourceStride;
        const uchar *row1 = source + (height - 2 - row) * sourceStride;
        uchar *uRow = uOut + (row / 2) * strideU;
        uchar *vRow = vOut + (row / 2) * strideV;
#if defined(__aarch64__) || defined(__ARM_NEON)
        rgbaToChromaRowsNeon(row0, row1, uRow, vRow, width);
#else
        for (int col = 0; col < width; col += 2) {
            const uchar *p00 = row0 + col * 4, *p01 = p00 + 4;
            const uchar *p10 = row1 + col * 4, *p11 = p10 + 4;
            const int r = (p00[0] + p01[0] + p10[0] + p11[0] + 2) / 4;
            const int g = (p00[1] + p01[1] + p10[1] + p11[1] + 2) / 4;
            const int b = (p00[2] + p01[2] + p10[2] + p11[2] + 2) / 4;
            const int i = col / 2;
            uRow[i] = clamp(((-38 * r - 74 * g + 112 * b + 128) >> 8) + 128);
            vRow[i] = clamp(((112 * r - 94 * g - 18 * b + 128) >> 8) + 128);
        }
#endif
    }
    return true;
}

}

// =============================================================

class RtcCameraVideoSurface : public QAbstractVideoSurface
{
public:
    RtcCameraVideoSurface(
        StorageWorker *worker,
        const QString &roomId,
        int targetWidth,
        int targetHeight,
        QObject *parent = nullptr
    )
        : QAbstractVideoSurface(parent),
          m_worker(worker),
          m_roomId(roomId),
          m_targetWidth(targetWidth),
          m_targetHeight(targetHeight),
          m_pending(QSharedPointer<QAtomicInt>::create(0))
    {
    }

    QList<QVideoFrame::PixelFormat> supportedPixelFormats(
        QAbstractVideoBuffer::HandleType type =
            QAbstractVideoBuffer::NoHandle
    )

    const override
    {
        qInfo() << "RTC supportedPixelFormats requested handle:"
        << static_cast<int>(type);

        if (type == QAbstractVideoBuffer::GLTextureHandle) {
            if (m_allowGlTextureFrames.loadAcquire() == 0) {
                qInfo() << "RTC camera withholding GL formats during CPU-frame probe";
                return {};
            }
            // The Ubuntu Touch camera backend supplies RGB32 frames backed
            // by GL_TEXTURE_2D. RtcCameraVideoSurface::present() reads these
            // back synchronously through the worker's shared context before
            // the camera releases/reuses the texture.
            qInfo() << "RTC supportedPixelFormats enabling GL texture readback";
            return { QVideoFrame::Format_RGB32 };
        }

        if (type != QAbstractVideoBuffer::NoHandle) {
            qInfo() << "RTC camera rejecting unsupported surface handle:"
                    << static_cast<int>(type);
            return {};
        }

        qInfo() << "RTC supportedPixelFormats returning CPU-backed formats";
        return {
            QVideoFrame::Format_RGB32,
            QVideoFrame::Format_ARGB32,
            QVideoFrame::Format_ARGB32_Premultiplied,
            QVideoFrame::Format_RGB24,
            QVideoFrame::Format_YUV420P,
            QVideoFrame::Format_YV12,
            QVideoFrame::Format_NV12,
            QVideoFrame::Format_NV21,
            QVideoFrame::Format_YUYV,
            QVideoFrame::Format_UYVY
        };
    }

    bool hasAcceptedFormat() const
    {
        return m_surfaceStarted.loadAcquire() != 0;
    }

    void setAllowGlTextureFrames(bool allow)
    {
        m_allowGlTextureFrames.storeRelease(allow ? 1 : 0);
    }

    bool start(const QVideoSurfaceFormat &format) override
    {
        const bool glTextureFormat =
            format.handleType() == QAbstractVideoBuffer::GLTextureHandle;

        if (glTextureFormat) {
            if (m_allowGlTextureFrames.loadAcquire() == 0) {
                m_surfaceStarted.storeRelease(0);
                qInfo() << "RTC camera declining GL texture format during CPU-frame probe"
                        << format.pixelFormat() << format.frameSize();
                return false;
            }
            // Do not accept a GL surface unless the worker's shared context
            // can actually be made current. present() uses this context for
            // synchronous texture-to-CPU readback.
            QOpenGLContext *previousContext = nullptr;
            QSurface *previousSurface = nullptr;
            const bool contextReady =
                m_worker && m_worker->makeRtcCameraOpenGLContextCurrent(
                    &previousContext, &previousSurface
                );
            if (contextReady) {
                m_worker->releaseRtcCameraOpenGLContext(
                    previousContext, previousSurface
                );
            }

            if (!contextReady ||
                format.pixelFormat() != QVideoFrame::Format_RGB32) {
                m_surfaceStarted.storeRelease(0);
                qWarning() << "RTC camera refusing unusable GL surface format:"
                           << format.pixelFormat()
                           << format.frameSize()
                           << "contextReady:" << contextReady;
                return false;
            }

            qInfo() << "RTC camera accepting GL texture surface for readback"
                    << format.pixelFormat()
                    << format.frameSize();
        } else if (format.handleType() != QAbstractVideoBuffer::NoHandle) {
            m_surfaceStarted.storeRelease(0);
            qWarning() << "RTC camera refusing unsupported surface format:"
                       << format.pixelFormat()
                       << format.frameSize()
                       << "handle:" << static_cast<int>(format.handleType());
            return false;
        }

        const bool started = QAbstractVideoSurface::start(format);
        m_surfaceStarted.storeRelease(started ? 1 : 0);
        qInfo() << "RTC camera negotiated format:"
                << format.pixelFormat()
                << format.frameSize()
                << "surface handle:" << format.handleType()
                << "surface started:" << started
                << "surface error code:" << static_cast<int>(error());
        return started;
    }

    void stop() override
    {
        QAbstractVideoSurface::stop();
        m_surfaceStarted.storeRelease(0);
    }

    bool present(const QVideoFrame &frame) override
    {
        if (!frame.isValid()) {
            if (m_loggedInvalidFrame.testAndSetOrdered(0, 1))
                qWarning() << "RTC camera received an invalid QVideoFrame";
            return false;
        }

        const int width = frame.width();
        const int height = frame.height();
        const QVideoFrame::PixelFormat format = frame.pixelFormat();
        const bool glTextureFrame =
            frame.handleType() == QAbstractVideoBuffer::GLTextureHandle;

        // Keep native GL-camera diagnostics separate from the foreground QML
        // camera: both paths intentionally share this surface instance.
        if (glTextureFrame) {
            if (m_worker)
                m_worker->recordRtcNativeGlFrame();
            const int glFrameNumber = m_glFrameCount.fetchAndAddRelaxed(1) + 1;
            if (!m_glFrameDiagnosticTimer.isValid())
                m_glFrameDiagnosticTimer.start();
            if (glFrameNumber <= 3 || glFrameNumber % 30 == 0) {
                const qint64 elapsedMs = m_glFrameDiagnosticTimer.elapsed();
                qInfo() << "ASTRO_RTC_CAMERA: native GL frame received"
                        << "frames:" << glFrameNumber
                        << "elapsedMs:" << elapsedMs
                        << "averageFps:" << (elapsedMs > 0
                            ? (glFrameNumber * 1000.0 / elapsedMs) : 0.0)
                        << "size:" << width << "x" << height
                        << "format:" << format
                        << "pending:" << m_pending->loadAcquire()
                        << "thread:" << QThread::currentThreadId();
            }
        }

        const int frameNumber = m_loggedFrameCount.fetchAndAddRelaxed(1) + 1;
        if (!m_frameDiagnosticTimer.isValid())
            m_frameDiagnosticTimer.start();
        if (frameNumber % 60 == 0) {
            const qint64 elapsedMs = m_frameDiagnosticTimer.elapsed();
            qInfo() << "ASTRO_RTC_CAMERA: shared frame throughput"
                    << "frames:" << frameNumber
                    << "elapsedMs:" << elapsedMs
                    << "averageFps:" << (elapsedMs > 0
                        ? (frameNumber * 1000.0 / elapsedMs) : 0.0)
                    << "source:" << width << "x" << height
                    << "format:" << format
                    << "thread:" << QThread::currentThreadId();
        }

        if (frameNumber <= 10) {
            qInfo() << "RTC camera frame:"
                    << frameNumber
                    << width << "x" << height
                    << "format:" << format
                    << "handle:" << frame.handleType()
                    << "texture:" << frame.handle()
                    << "planes:" << frame.planeCount();
        }

        const qint64 framePixelCount =
            static_cast<qint64>(width) * static_cast<qint64>(height);
        if (width < 2 || height < 2 ||
            width > 1920 || height > 1920 ||
            framePixelCount > 1920LL * 1920LL ||
            (width & 1) || (height & 1)) {
            if (m_loggedInvalidDimensions.testAndSetOrdered(0, 1))
                qWarning() << "RTC camera rejected frame dimensions:"
                           << width << "x" << height
                           << "format:" << format;
            return false;
        }

        // A previous frame is still being converted/submitted on the worker.
        // Drop this capture before mapping CPU buffers or reading back a GL
        // texture; the camera preview itself continues rendering normally.
        if (m_pending->loadAcquire() != 0)
            return true;

        QVideoFrame mapped(frame);
        if (glTextureFrame) {
            // The filter invokes present() synchronously on Qt Quick's
            // render thread. The camera frame's GL texture must be mapped
            // while that thread's current context is active. The separate
            // StorageWorker context belongs to the worker thread and must
            // never be made current from this render-thread callback.
            QOpenGLContext *frameContext = QOpenGLContext::currentContext();
            const bool renderContextCurrent =
                frameContext &&
                frameContext->thread() == QThread::currentThread();
            const bool mapOk = renderContextCurrent &&
                mapped.map(QAbstractVideoBuffer::ReadOnly);

            if (!mapOk) {
                if (m_loggedMapFailure.testAndSetOrdered(0, 1)) {
                    qWarning() << "RTC camera could not map GL-backed frame:"
                               << width << "x" << height
                               << "format:" << format
                               << "handle:" << frame.handle()
                               << "planes:" << frame.planeCount()
                               << "render GL context current:" << renderContextCurrent
                               << "context:" << frameContext
                               << "contextThread:" << (frameContext ? frameContext->thread() : nullptr)
                               << "currentThread:" << QThread::currentThread();
                }
                // Keep the surface active so a later camera frame can recover.
                return true;
            }

            // Keep Qt Quick's render context current through unmap(). The
            // QVideoBuffer implementation owns the platform-specific texture
            // readback; do not switch to a context owned by StorageWorker.
            if (m_loggedMapFailure.testAndSetOrdered(0, 1)) {
                qInfo() << "RTC camera mapped GL-backed frame:"
                        << "planes:" << mapped.planeCount()
                        << "bytes:" << mapped.mappedBytes()
                        << "stride:" << mapped.bytesPerLine(0)
                        << "renderContext:" << frameContext
                        << "thread:" << QThread::currentThreadId();
            }
        } else if (!mapped.map(QAbstractVideoBuffer::ReadOnly)) {
            if (m_loggedMapFailure.testAndSetOrdered(0, 1))
                qWarning() << "RTC camera could not map first frame:"
                           << width << "x" << height
                           << "format:" << format
                           << "handle:" << frame.handleType()
                           << "planes:" << frame.planeCount();
            return false;
        }

        if (!m_pending->testAndSetOrdered(0, 1)) {
            if (mapped.isMapped())
                mapped.unmap();
            return true;
        }

        const int ySize = width * height;
        const int chromaSize = ySize / 4;
        const int i420Size = ySize + chromaSize * 2;
        if (m_i420Input.size() != i420Size)
            m_i420Input.resize(i420Size);
        uchar *yOut = reinterpret_cast<uchar *>(m_i420Input.data());
        uchar *uOut = yOut + ySize;
        uchar *vOut = uOut + chromaSize;
        bool converted = false;
        const int sourcePlaneCount = mapped.planeCount();
        QImage::Format fallbackImageFormat = QImage::Format_Invalid;
        int fallbackStride = 0;
        bool fallbackHasBits = false;

        if (format == QVideoFrame::Format_YUV420P ||
            format == QVideoFrame::Format_YV12) {
            if (mapped.planeCount() >= 3) {
                const int yStride = mapped.bytesPerLine(0);
                const int cStride1 = mapped.bytesPerLine(1);
                const int cStride2 = mapped.bytesPerLine(2);
                const uchar *yIn = mapped.bits(0);
                const uchar *plane1 = mapped.bits(1);
                const uchar *plane2 = mapped.bits(2);

                if (yIn && plane1 && plane2 &&
                    yStride >= width &&
                    cStride1 >= width / 2 &&
                    cStride2 >= width / 2) {
                    for (int row = 0; row < height; ++row)
                        std::memcpy(yOut + row * width, yIn + row * yStride, width);

                    const uchar *uIn =
                        format == QVideoFrame::Format_YUV420P
                            ? plane1 : plane2;
                    const uchar *vIn =
                        format == QVideoFrame::Format_YUV420P
                            ? plane2 : plane1;
                    const int uStride =
                        format == QVideoFrame::Format_YUV420P
                            ? cStride1 : cStride2;
                    const int vStride =
                        format == QVideoFrame::Format_YUV420P
                            ? cStride2 : cStride1;

                    for (int row = 0; row < height / 2; ++row) {
                        std::memcpy(uOut + row * (width / 2),
                               uIn + row * uStride, width / 2);
                        std::memcpy(vOut + row * (width / 2),
                               vIn + row * vStride, width / 2);
                    }
                    converted = true;
                }
            }
        } else if (format == QVideoFrame::Format_NV12 ||
                   format == QVideoFrame::Format_NV21) {
            if (mapped.planeCount() >= 2) {
                const int yStride = mapped.bytesPerLine(0);
                const int uvStride = mapped.bytesPerLine(1);
                const uchar *yIn = mapped.bits(0);
                const uchar *uvIn = mapped.bits(1);

                if (yIn && uvIn &&
                    yStride >= width &&
                    uvStride >= width) {
                    for (int row = 0; row < height; ++row)
                        std::memcpy(yOut + row * width, yIn + row * yStride, width);

                    for (int row = 0; row < height / 2; ++row) {
                        const uchar *src = uvIn + row * uvStride;
                        for (int col = 0; col < width / 2; ++col) {
                            const int offset = col * 2;
                            if (format == QVideoFrame::Format_NV12) {
                                uOut[row * (width / 2) + col] = src[offset];
                                vOut[row * (width / 2) + col] = src[offset + 1];
                            } else {
                                vOut[row * (width / 2) + col] = src[offset];
                                uOut[row * (width / 2) + col] = src[offset + 1];
                            }
                        }
                    }
                    converted = true;
                }
            }
        } else if (format == QVideoFrame::Format_YUYV ||
                   format == QVideoFrame::Format_UYVY) {
            const int stride = mapped.bytesPerLine(0);
            const uchar *packed = mapped.bits(0);
            if (packed && stride >= width * 2) {
                for (int row = 0; row < height; row += 2) {
                    const uchar *src0 = packed + row * stride;
                    const uchar *src1 = packed + (row + 1) * stride;
                    for (int col = 0; col < width; col += 2) {
                        const int offset = col * 2;
                        int y00, y01, y10, y11;
                        int u0, v0, u1, v1;
                        if (format == QVideoFrame::Format_YUYV) {
                            y00 = src0[offset];
                            u0 = src0[offset + 1];
                            y01 = src0[offset + 2];
                            v0 = src0[offset + 3];
                            y10 = src1[offset];
                            u1 = src1[offset + 1];
                            y11 = src1[offset + 2];
                            v1 = src1[offset + 3];
                        } else {
                            u0 = src0[offset];
                            y00 = src0[offset + 1];
                            v0 = src0[offset + 2];
                            y01 = src0[offset + 3];
                            u1 = src1[offset];
                            y10 = src1[offset + 1];
                            v1 = src1[offset + 2];
                            y11 = src1[offset + 3];
                        }
                        yOut[row * width + col] = static_cast<uchar>(y00);
                        yOut[row * width + col + 1] = static_cast<uchar>(y01);
                        yOut[(row + 1) * width + col] = static_cast<uchar>(y10);
                        yOut[(row + 1) * width + col + 1] = static_cast<uchar>(y11);
                        const int chromaIndex =
                            (row / 2) * (width / 2) + col / 2;
                        uOut[chromaIndex] = static_cast<uchar>((u0 + u1 + 1) / 2);
                        vOut[chromaIndex] = static_cast<uchar>((v0 + v1 + 1) / 2);
                    }
                }
                converted = true;
            }
        } else {
            const QImage::Format imageFormat =
                QVideoFrame::imageFormatFromPixelFormat(format);
            fallbackImageFormat = imageFormat;
            fallbackStride = mapped.bytesPerLine(0);
            fallbackHasBits = mapped.bits(0) != nullptr;
            if (imageFormat != QImage::Format_Invalid &&
                fallbackHasBits &&
                fallbackStride > 0) {
                const QImage source(
                    mapped.bits(0),
                    width,
                    height,
                    mapped.bytesPerLine(0),
                    imageFormat
                );
                // RGBA8888 has a defined byte order on every CPU architecture.
                // Read channels explicitly instead of relying on native-endian QRgb
                // storage when converting the QML-captured image to I420.
                const QImage rgba = source.convertToFormat(QImage::Format_RGBA8888);

                if (m_loggedRgbFormat.testAndSetOrdered(0, 1)) {
                    qInfo() << "RTC camera RGB conversion formats:"
                            << "frame:" << format
                            << "source QImage:" << source.format()
                            << "RGBA output:" << rgba.format()
                            << "size:" << width << "x" << height;
                }

                if (!rgba.isNull()) {
                    auto clamp = [](int value) -> uchar {
                        return static_cast<uchar>(qBound(0, value, 255));
                    };

                    for (int row = 0; row < height; row += 2) {
                        const uchar *row0 = rgba.constScanLine(row);
                        const uchar *row1 = rgba.constScanLine(row + 1);

                        for (int col = 0; col < width; col += 2) {
                            const uchar *pixels[4] = {
                                row0 + col * 4,
                                row0 + (col + 1) * 4,
                                row1 + col * 4,
                                row1 + (col + 1) * 4
                            };

                            int rSum = 0;
                            int gSum = 0;
                            int bSum = 0;

                            for (int p = 0; p < 4; ++p) {
                                const int r = pixels[p][0];
                                const int g = pixels[p][1];
                                const int b = pixels[p][2];
                                rSum += r;
                                gSum += g;
                                bSum += b;

                                const int index =
                                    (row + p / 2) * width + col + p % 2;
                                yOut[index] = clamp(
                                    ((66 * r + 129 * g + 25 * b + 128) >> 8) + 16
                                );
                            }

                            const int r = (rSum + 2) / 4;
                            const int g = (gSum + 2) / 4;
                            const int b = (bSum + 2) / 4;
                            const int chromaIndex =
                                (row / 2) * (width / 2) + col / 2;

                            // This U/V ordering is intentionally reversed from the standard conversion.
                            // It avoids the blue cast observed on remote clients using
                            // the Ubuntu Touch camera path.
                            vOut[chromaIndex] = clamp(
                                ((-38 * r - 74 * g + 112 * b + 128) >> 8) + 128
                            );
                            uOut[chromaIndex] = clamp(
                                ((112 * r - 94 * g - 18 * b + 128) >> 8) + 128
                            );
                        }
                    }
                    converted = true;
                }
            }
        }

        if (mapped.isMapped())
            mapped.unmap();

        if (!converted) {
            if (m_loggedUnsupportedFormat.testAndSetOrdered(0, 1)) {
                qWarning() << "RTC camera frame format is not convertible:"
                           << format
                           << "planes:" << sourcePlaneCount
                           << "image format:" << fallbackImageFormat
                           << "stride:" << fallbackStride
                           << "has bits:" << fallbackHasBits;
            }
            m_pending->storeRelease(0);
            return false;
        }

        const bool rotate270 =
            (width > height && m_targetWidth < m_targetHeight) ||
            (width < height && m_targetWidth > m_targetHeight);
        if (!transformI420Frame(
                m_i420Input,
                width,
                height,
                m_targetWidth,
                m_targetHeight,
                rotate270,
                m_i420Output)) {
            m_pending->storeRelease(0);
            return false;
        }

        // Track native GL conversion independently from QML frames. Log
        // only a small sample so diagnostics do not add per-frame overhead.
        if (glTextureFrame) {
            const int convertedFrame =
                m_nativeI420ConversionCount.fetchAndAddRelaxed(1) + 1;
            if (!m_nativeI420ConversionTimer.isValid())
                m_nativeI420ConversionTimer.start();
            if (convertedFrame <= 3 || convertedFrame % 30 == 0) {
                const qint64 elapsedMs =
                    m_nativeI420ConversionTimer.elapsed();
                qInfo() << "ASTRO_RTC_CAMERA: native I420 conversion succeeded"
                        << "frames:" << convertedFrame
                        << "elapsedMs:" << elapsedMs
                        << "averageFps:" << (elapsedMs > 0
                            ? convertedFrame * 1000.0 / elapsedMs : 0.0)
                        << "source:" << width << "x" << height
                        << "format:" << format
                        << "output:" << m_targetWidth << "x" << m_targetHeight
                        << "bytes:" << m_i420Output.size()
                        << "rotated270:" << rotate270;
            }
        }

        // QByteArray's implicit sharing gives the queued worker a stable
        // snapshot. The pending gate prevents this surface from writing the
        // reusable storage again until pushRtcVideoFrame() has returned.
        const QByteArray outputFrame = m_i420Output;

        if (m_loggedFirstFrame.testAndSetOrdered(0, 1)) {
            qInfo() << "RTC camera submitted first I420 frame:"
                    << m_targetWidth << "x" << m_targetHeight
                    << "source:" << width << "x" << height
                    << "format:" << format
                    << "rotated 270:" << rotate270;
        }

        StorageWorker *worker = m_worker;
        const QString roomId = m_roomId;
        const auto pending = m_pending;
        const int outputWidth = m_targetWidth;
        const int outputHeight = m_targetHeight;

        const bool queued = QMetaObject::invokeMethod(
            worker,
            [worker, pending, roomId, outputFrame, outputWidth, outputHeight,
             nativeCameraFrame = true]() {
                worker->pushRtcVideoFrame(
                    roomId, outputWidth, outputHeight, outputFrame,
                    nativeCameraFrame, true
                );
                pending->storeRelease(0);
            },
            Qt::QueuedConnection
        );

        if (!queued) {
            if (m_loggedQueueFailure.testAndSetOrdered(0, 1))
                qWarning() << "RTC camera could not queue converted frame";
            m_pending->storeRelease(0);
        }

        return true;
    }

private:
    StorageWorker *m_worker = nullptr;
    QString m_roomId;
    int m_targetWidth = 360;
    int m_targetHeight = 480;
    QSharedPointer<QAtomicInt> m_pending;
    // Reuse conversion storage across camera frames. These buffers are only
    // touched while m_pending is clear, and the queued submission owns a
    // shared snapshot of the transformed output until FFI submission ends.
    QByteArray m_i420Input;
    QByteArray m_i420Output;
    QAtomicInt m_surfaceStarted{0};
    QAtomicInt m_allowGlTextureFrames{1};
    QAtomicInt m_loggedFrameCount{0};
    QElapsedTimer m_frameDiagnosticTimer;
    QAtomicInt m_glFrameCount{0};
    QAtomicInt m_glContextRestoreCount{0};
    QElapsedTimer m_glFrameDiagnosticTimer;
    QAtomicInt m_nativeI420ConversionCount{0};
    QElapsedTimer m_nativeI420ConversionTimer;
    QAtomicInt m_loggedInvalidFrame{0};
    QAtomicInt m_loggedInvalidDimensions{0};
    QAtomicInt m_loggedMapFailure{0};
    QAtomicInt m_loggedFirstFrame{0};
    QAtomicInt m_loggedRgbFormat{0};
    QAtomicInt m_loggedUnsupportedFormat{0};
    QAtomicInt m_loggedQueueFailure{0};
};


void StorageWorker::pollRtcRemoteAudioFrames()
{
    if (!m_matrixClient)
        return;

    for (int frameIndex = 0; frameIndex < 32; ++frameIndex) {
        char *frameError = nullptr;
        AstroRtcAudioFrame *frame = astro_matrix_take_rtc_audio_frame(
            m_matrixClient,
            &frameError
        );

        if (!frame) {
            if (frameError) {
                qWarning() << "ASTRO: Remote audio frame polling failed:"
                           << rustErrorToQString(frameError);
                astro_string_free(frameError);
            }
            break;
        }

        const QString roomId = frame->room_id
            ? QString::fromUtf8(frame->room_id) : QString();
        const QString identity = frame->identity
            ? QString::fromUtf8(frame->identity) : QString();

        const bool validFrame =
            frame->data && frame->len > 0 &&
            frame->len <= 192000 &&
            frame->sample_rate == 48000 &&
            (frame->channels == 1 || frame->channels == 2) &&
            (frame->len % (frame->channels * sizeof(qint16))) == 0;

        if (!validFrame) {
            qWarning() << "ASTRO: Rejected malformed or unsupported remote audio frame"
                       << "room:" << roomId
                       << "identity:" << identity
                       << "sampleRate:" << frame->sample_rate
                       << "channels:" << frame->channels
                       << "bytes:" << static_cast<qulonglong>(frame->len);
            astro_matrix_rtc_audio_frame_free(frame);
            continue;
        }

        if (!m_rtcRemoteAudioOutput) {
            const QAudioDeviceInfo outputDevice =
                QAudioDeviceInfo::defaultOutputDevice();
            if (outputDevice.isNull()) {
                qWarning() << "ASTRO RTC AUDIO: no default audio output device";
                astro_matrix_rtc_audio_frame_free(frame);
                continue;
            }

            QAudioFormat outputFormat;
            outputFormat.setCodec(QStringLiteral("audio/pcm"));
            outputFormat.setSampleRate(48000);
            outputFormat.setSampleSize(16);
            outputFormat.setByteOrder(QAudioFormat::LittleEndian);
            outputFormat.setSampleType(QAudioFormat::SignedInt);
            outputFormat.setChannelCount(2);

            if (!outputDevice.isFormatSupported(outputFormat)) {
                outputFormat.setChannelCount(1);
            }
            if (!outputDevice.isFormatSupported(outputFormat)) {
                outputFormat = outputDevice.nearestFormat(outputFormat);
            }
            if (outputFormat.codec() != QStringLiteral("audio/pcm") ||
                outputFormat.sampleSize() != 16 ||
                outputFormat.sampleType() != QAudioFormat::SignedInt ||
                outputFormat.byteOrder() != QAudioFormat::LittleEndian ||
                (outputFormat.channelCount() != 1 &&
                 outputFormat.channelCount() != 2) ||
                outputFormat.sampleRate() <= 0 ||
                !outputDevice.isFormatSupported(outputFormat)) {
                qWarning() << "ASTRO RTC AUDIO: no supported signed 16-bit PCM output format"
                           << "preferred:" << outputDevice.preferredFormat().sampleRate()
                           << outputDevice.preferredFormat().channelCount()
                           << outputDevice.preferredFormat().sampleSize();
                astro_matrix_rtc_audio_frame_free(frame);
                continue;
            }

            m_rtcRemoteAudioOutput = new QAudioOutput(
                outputDevice, outputFormat, this
            );
            m_rtcRemoteAudioOutput->setNotifyInterval(20);
            m_rtcRemoteAudioDevice = m_rtcRemoteAudioOutput->start();
            if (!m_rtcRemoteAudioDevice) {
                qWarning() << "ASTRO RTC AUDIO: could not start output:"
                           << m_rtcRemoteAudioOutput->error();
                m_rtcRemoteAudioOutput->deleteLater();
                m_rtcRemoteAudioOutput = nullptr;
                astro_matrix_rtc_audio_frame_free(frame);
                continue;
            }
            qInfo() << "ASTRO RTC AUDIO: remote playback started"
                    << "device:" << outputDevice.deviceName()
                    << "sampleRate:" << outputFormat.sampleRate()
                    << "channels:" << outputFormat.channelCount();
        }

        const int inputSamples = static_cast<int>(
            frame->len / sizeof(qint16)
        );
        QVector<qint16> alignedInput(inputSamples);
        std::memcpy(alignedInput.data(), frame->data, frame->len);
        const qint16 *input = alignedInput.constData();
        const int inputChannels = static_cast<int>(frame->channels);
        const int outputChannels =
            m_rtcRemoteAudioOutput->format().channelCount();

        const int inputSamplesPerChannel = inputSamples / inputChannels;
        const int outputRate = m_rtcRemoteAudioOutput->format().sampleRate();
        const int outputSamplesPerChannel = qMax(
            1,
            qRound(static_cast<double>(inputSamplesPerChannel) *
                   outputRate / static_cast<double>(frame->sample_rate))
        );

        QByteArray pcm;
        pcm.resize(
            outputSamplesPerChannel * outputChannels *
            static_cast<int>(sizeof(qint16))
        );
        qint16 *output = reinterpret_cast<qint16 *>(pcm.data());

        auto inputSample = [input, inputChannels, inputSamplesPerChannel](
            int sample, int channel
        ) -> qint16 {
            sample = qBound(0, sample, inputSamplesPerChannel - 1);
            if (inputChannels == 1)
                return input[sample];
            return input[sample * inputChannels + channel];
        };

        for (int sample = 0; sample < outputSamplesPerChannel; ++sample) {
            const double sourcePosition =
                static_cast<double>(sample) * frame->sample_rate / outputRate;
            const int sourceIndex = static_cast<int>(sourcePosition);
            const double fraction = sourcePosition - sourceIndex;
            auto interpolate = [&](int channel) -> qint16 {
                const qint16 first = inputSample(sourceIndex, channel);
                const qint16 second = inputSample(sourceIndex + 1, channel);
                const double value = first +
                    (static_cast<double>(second) - first) * fraction;
                return static_cast<qint16>(qBound(
                    -32768, static_cast<int>(qRound(value)), 32767
                ));
            };

            const qint16 left = interpolate(0);
            const qint16 right = inputChannels == 2
                ? interpolate(1) : left;
            if (outputChannels == 1) {
                output[sample] = static_cast<qint16>(
                    (static_cast<int>(left) + static_cast<int>(right)) / 2
                );
            } else {
                output[sample * 2] = left;
                output[sample * 2 + 1] = right;
            }
        }

        if (!m_loggedFirstRemoteRtcAudioFrame) {
            qInfo() << "ASTRO RTC AUDIO: first decoded frame reached Qt output"
                    << "room:" << roomId
                    << "identity:" << identity
                    << "inputChannels:" << inputChannels
                    << "outputChannels:" << outputChannels
                    << "bytes:" << pcm.size();
            m_loggedFirstRemoteRtcAudioFrame = true;
        }

        // Keep at most one second of pending PCM. If the audio device stalls,
        // discard the oldest samples instead of building unbounded latency.
        const int maxPendingBytes = outputRate * outputChannels * 2;
        if (m_rtcRemoteAudioPending.size() + pcm.size() > maxPendingBytes) {
            const int excess = m_rtcRemoteAudioPending.size() + pcm.size()
                - maxPendingBytes;
            const int frameBytes = outputChannels * static_cast<int>(sizeof(qint16));
            const int discard = ((excess + frameBytes - 1) / frameBytes) * frameBytes;
            m_rtcRemoteAudioPending.remove(
                0, qMin(discard, m_rtcRemoteAudioPending.size())
            );
        }
        m_rtcRemoteAudioPending.append(pcm);
        astro_matrix_rtc_audio_frame_free(frame);
    }

    if (!m_rtcRemoteAudioOutput || !m_rtcRemoteAudioDevice)
        return;

    if (m_rtcRemoteAudioOutput->state() == QAudio::StoppedState &&
        m_rtcRemoteAudioOutput->error() != QAudio::NoError) {
        qWarning() << "ASTRO RTC AUDIO: output stopped with error"
                   << m_rtcRemoteAudioOutput->error();
        m_rtcRemoteAudioOutput->stop();
        m_rtcRemoteAudioDevice = m_rtcRemoteAudioOutput->start();
        if (!m_rtcRemoteAudioDevice)
            return;
    }

    const QAudioFormat outputFormat = m_rtcRemoteAudioOutput->format();
    const int outputRate = outputFormat.sampleRate();
    const int outputChannels = outputFormat.channelCount();
    const int frameBytes =
        outputChannels * static_cast<int>(sizeof(qint16));

    const QAudio::State outputStateBeforeWrite =
        m_rtcRemoteAudioOutput->state();
    const bool outputCanAcceptData =
        outputStateBeforeWrite == QAudio::ActiveState ||
        outputStateBeforeWrite == QAudio::IdleState;
    if (outputCanAcceptData && !m_rtcRemoteAudioPending.isEmpty()) {
        const int available = qMax(0, m_rtcRemoteAudioOutput->bytesFree());
        const int writable = qMin(
            available,
            m_rtcRemoteAudioPending.size()
        ) / frameBytes * frameBytes;

        if (writable > 0) {
            const qint64 written = m_rtcRemoteAudioDevice->write(
                m_rtcRemoteAudioPending.constData(), writable
            );
            if (written > 0) {
                // Keep the AEC reference byte-for-byte identical to the PCM
                // accepted by Qt. It is analysed on subsequent 10 ms ticks.
                if (m_rtcEchoCancellationEnabled &&
                    !m_rtcAudioRoomId.isEmpty()) {
                    m_rtcRemoteAudioReferencePending.append(
                        m_rtcRemoteAudioPending.constData(),
                        static_cast<int>(written)
                    );
                }
                m_rtcRemoteAudioPending.remove(0, static_cast<int>(written));
            } else if (written < 0) {
                qWarning() << "ASTRO RTC AUDIO: PCM write failed:"
                           << m_rtcRemoteAudioDevice->errorString();
            }
        }
    }

    if (!m_rtcEchoCancellationEnabled || m_rtcAudioRoomId.isEmpty()) {
        m_rtcRemoteAudioReferencePending.clear();
        return;
    }

    const int bytesPer10Ms =
        outputRate >= 8000 && outputRate <= 96000 && outputRate % 100 == 0
            ? (outputRate / 100) * outputChannels *
                static_cast<int>(sizeof(qint16))
            : 0;
    if (bytesPer10Ms <= 0 ||
        m_rtcRemoteAudioReferencePending.size() < bytesPer10Ms) {
        return;
    }

    // Feed exactly one reverse frame per 10 ms audio-poll tick. Draining all
    // queued reference frames in one callback made APM analyse a burst of
    // future speaker audio, even though those frames would be rendered over
    // hundreds of milliseconds. Keeping the reverse stream on the same
    // cadence as playback lets the delay estimate describe the next frame
    // approaching the output device.
    const QAudio::State outputState = m_rtcRemoteAudioOutput->state();
    const bool outputQueueIsReadable =
        outputState == QAudio::ActiveState ||
        outputState == QAudio::IdleState;
    if (!outputQueueIsReadable)
        return;

    const qint64 bytesPerSecond = static_cast<qint64>(outputRate) *
        outputChannels * static_cast<int>(sizeof(qint16));
    const qint64 queuedBytes = qMax<qint64>(
        0, static_cast<qint64>(m_rtcRemoteAudioOutput->bufferSize()) -
            m_rtcRemoteAudioOutput->bytesFree()
    );
    const qint64 queuedBytesBeforeReference =
        queuedBytes - m_rtcRemoteAudioReferencePending.size();
    const int renderDelayMs = bytesPerSecond > 0
        ? qBound(-500, static_cast<int>(std::llround(
            static_cast<double>(queuedBytesBeforeReference) * 1000.0 /
            static_cast<double>(bytesPerSecond)
        )), 500)
        : 0;
    m_rtcLastRenderDelayMs = renderDelayMs;

    const QByteArray referenceFrame =
        m_rtcRemoteAudioReferencePending.left(bytesPer10Ms);
    m_rtcRemoteAudioReferencePending.remove(0, bytesPer10Ms);
    const QByteArray referenceRoomBytes = m_rtcAudioRoomId.toUtf8();
    char *referenceError = nullptr;
    const int32_t referenceResult =
        astro_matrix_push_rtc_remote_audio_reference_frame(
            m_matrixClient, referenceRoomBytes.constData(),
            reinterpret_cast<const int16_t *>(referenceFrame.constData()),
            static_cast<uint64_t>(referenceFrame.size() / sizeof(qint16)),
            static_cast<uint32_t>(outputRate),
            static_cast<uint32_t>(outputChannels),
            renderDelayMs, &referenceError
        );
    if (referenceError || referenceResult < 0) {
        const QString message = referenceError
            ? rustErrorToQString(referenceError)
            : tr("WebRTC rejected speaker-reference audio");
        if (referenceError)
            astro_string_free(referenceError);
        qWarning() << "ASTRO RTC AUDIO PROCESSING: speaker reference failed:"
                   << message
                   << "room:" << m_rtcAudioRoomId
                   << "sampleRate:" << outputRate
                   << "channels:" << outputChannels
                   << "renderDelayMs:" << renderDelayMs;
        m_rtcRemoteAudioReferencePending.clear();
        return;
    }

    ++m_rtcEchoReferenceFramesSubmitted;
    if (renderDelayMs < 0)
        ++m_rtcLateEchoReferenceFrames;
}

void StorageWorker::pollRtcRemoteVideoFrames()
{
    if (!m_matrixClient) {
        return;
    }

    // The Rust queue retains only the latest frame per subscribed camera.
    // Drain a bounded number so several participants can update each tick.
    for (int frameIndex = 0; frameIndex < 12; ++frameIndex) {
        char *frameError = nullptr;
        AstroRtcVideoFrame *frame = astro_matrix_take_rtc_video_frame(
            m_matrixClient,
            &frameError
        );

        if (!frame) {
            if (frameError) {
                qWarning() << "ASTRO: Remote video frame polling failed:"
                           << rustErrorToQString(frameError);
                astro_string_free(frameError);
            }
            break;
        }

        if (frameError) {
            astro_string_free(frameError);
        }

        if (frame->room_id && frame->identity && frame->source && frame->data &&
            frame->len <= static_cast<uintptr_t>(std::numeric_limits<int>::max())) {
            const QString roomId = QString::fromUtf8(frame->room_id);
            const QString identity = QString::fromUtf8(frame->identity);
            const QString source = QString::fromUtf8(frame->source);
            const QByteArray i420(
                reinterpret_cast<const char *>(frame->data),
                static_cast<int>(frame->len)
            );

            if (!m_loggedFirstRemoteRtcFrame) {
                qInfo() << "RTC remote frame reached StorageWorker:"
                        << roomId << identity
                        << static_cast<int>(frame->width) << "x"
                        << static_cast<int>(frame->height)
                        << "bytes:" << i420.size();
                m_loggedFirstRemoteRtcFrame = true;
            }

            emit matrixRtcRemoteVideoFrame(
                roomId,
                identity,
                source,
                static_cast<int>(frame->width),
                static_cast<int>(frame->height),
                i420
            );
        }

        astro_matrix_rtc_video_frame_free(frame);
    }
}



void StorageWorker::declineRtcCall(const QString &roomId, const QString &eventId)
{
    if (!m_matrixClient || roomId.isEmpty() || eventId.isEmpty()) {
        emit matrixRtcActionFinished(
            roomId,
            !m_matrixClient
                ? tr("No active Matrix session")
                : tr("Room ID or call event ID is empty")
        );
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    const QByteArray eventIdBytes = eventId.toUtf8();
    char *error = nullptr;
    const int32_t result = astro_matrix_decline_rtc_call(
        m_matrixClient, roomIdBytes.constData(),
        eventIdBytes.constData(), &error
    );

    QString errorMessage;
    if (error) {
        errorMessage = rustErrorToQString(error);
        astro_string_free(error);
    }
    if (result < 0 && errorMessage.isEmpty())
        errorMessage = tr("Could not decline call");

    emit matrixRtcActionFinished(roomId, errorMessage);
}



void StorageWorker::acceptRtcCall(const QString &roomId)
{
    if (!m_matrixClient || roomId.isEmpty()) {
        emit matrixRtcActionFinished(
            roomId,
            !m_matrixClient
                ? tr("No active Matrix session")
                : tr("Room ID is empty")
        );
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    char *error = nullptr;
    const int32_t result = astro_matrix_accept_rtc_call(
        m_matrixClient, roomIdBytes.constData(), &error
    );

    QString errorMessage;
    if (error) {
        errorMessage = rustErrorToQString(error);
        astro_string_free(error);
    }
    if (result < 0 && errorMessage.isEmpty())
        errorMessage = tr("Could not accept call");

    emit matrixRtcActionFinished(roomId, errorMessage);
}



void StorageWorker::joinRtcRoom(const QString &roomId)
{
    if (!m_matrixClient || roomId.isEmpty()) {
        emit matrixRtcActionFinished(
            roomId,
            !m_matrixClient
                ? tr("No active Matrix session")
                : tr("Room ID is empty")
        );
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    char *error = nullptr;
    const int32_t result = astro_matrix_join_rtc_room(
        m_matrixClient, roomIdBytes.constData(), &error
    );

    QString errorMessage;
    if (error) {
        errorMessage = rustErrorToQString(error);
        astro_string_free(error);
    }
    if (result < 0 && errorMessage.isEmpty())
        errorMessage = tr("Could not join call presence");

    if (result >= 0 && errorMessage.isEmpty())
        m_rtcJoinedRoomId = roomId;

    emit matrixRtcActionFinished(roomId, errorMessage);
}


void StorageWorker::leaveRtcRoom(const QString &roomId)
{
    if (!m_matrixClient || roomId.isEmpty()) {
        emit matrixRtcActionFinished(
            roomId,
            !m_matrixClient
                ? tr("No active Matrix session")
                : tr("Room ID is empty")
        );
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    char *error = nullptr;
    const int32_t result = astro_matrix_leave_rtc_room(
        m_matrixClient, roomIdBytes.constData(), &error
    );

    QString errorMessage;
    if (error) {
        errorMessage = rustErrorToQString(error);
        astro_string_free(error);
    }
    if (result < 0 && errorMessage.isEmpty())
        errorMessage = tr("Could not leave call presence");

    if (result >= 0 && errorMessage.isEmpty() &&
        m_rtcJoinedRoomId == roomId)
        m_rtcJoinedRoomId.clear();

    emit matrixRtcActionFinished(roomId, errorMessage);
}



void StorageWorker::startRtcAudio(
    const QString &roomId,
    bool echoCancellationEnabled,
    bool noiseSuppressionEnabled,
    bool highPassFilterEnabled,
    bool automaticMicrophoneGainEnabled
)
{
    if (!m_matrixClient || roomId.isEmpty()) {
        emit matrixRtcAudioActionFinished(
            roomId,
            !m_matrixClient
                ? tr("No active Matrix session")
                : tr("Room ID is empty")
        );
        return;
    }

    if (m_rtcMicrophoneInput) {
        emit matrixRtcAudioActionFinished(roomId, tr("Another microphone capture is already active"));
        return;
    }
    QAudioDeviceInfo inputDevice = QAudioDeviceInfo::defaultInputDevice();
    if (!m_rtcMicrophoneDeviceName.isEmpty()) {
        const QList<QAudioDeviceInfo> availableInputs = QAudioDeviceInfo::availableDevices(QAudio::AudioInput);
        bool foundSelectedDevice = false;
        for (const QAudioDeviceInfo &candidate : availableInputs) {
            if (candidate.deviceName() == m_rtcMicrophoneDeviceName) {
                inputDevice = candidate;
                foundSelectedDevice = true;
                break;
            }
        }
        if (!foundSelectedDevice) {
            qWarning() << "ASTRO_MICROPHONE_DEVICE: saved input disappeared; falling back to system default"
                       << m_rtcMicrophoneDeviceName;
            m_rtcMicrophoneDeviceName.clear();
        }
    }
    if (inputDevice.isNull()) {
        emit matrixRtcAudioActionFinished(roomId, tr("No default microphone input device is available"));
        return;
    }
    QAudioFormat format;
    format.setSampleRate(48000);
    format.setChannelCount(2);
    format.setSampleSize(16);
    format.setCodec(QStringLiteral("audio/pcm"));
    format.setByteOrder(QAudioFormat::LittleEndian);
    format.setSampleType(QAudioFormat::SignedInt);
    if (!inputDevice.isFormatSupported(format)) format = inputDevice.nearestFormat(format);
    if (format.codec() != QStringLiteral("audio/pcm") || format.sampleType() != QAudioFormat::SignedInt ||
        format.sampleSize() != 16 || format.byteOrder() != QAudioFormat::LittleEndian ||
        (format.channelCount() != 1 && format.channelCount() != 2) ||
        format.sampleRate() < 8000 || format.sampleRate() > 96000 || format.sampleRate() % 100 != 0) {
        emit matrixRtcAudioActionFinished(roomId, tr("The microphone does not support a compatible 10 ms PCM capture format"));
        return;
    }
    qInfo() << "ASTRO_MICROPHONE: opening input" << inputDevice.deviceName()
            << "rate:" << format.sampleRate() << "channels:" << format.channelCount()
            << "gain:" << m_rtcMicrophoneGain;
    const QByteArray roomIdBytes = roomId.toUtf8();
    char *error = nullptr;
    const int32_t result = astro_matrix_start_rtc_audio(
        m_matrixClient, roomIdBytes.constData(),
        static_cast<uint32_t>(format.sampleRate()),
        static_cast<uint32_t>(format.channelCount()),
        echoCancellationEnabled ? 1 : 0,
        noiseSuppressionEnabled ? 1 : 0,
        highPassFilterEnabled ? 1 : 0,
        automaticMicrophoneGainEnabled ? 1 : 0,
        &error
    );

    QString errorMessage;
    if (error) {
        errorMessage = rustErrorToQString(error);
        astro_string_free(error);
    }
    if (result < 0 && errorMessage.isEmpty())
        errorMessage = tr("Could not start LiveKit audio");

    if (result >= 0 && errorMessage.isEmpty()) {
        m_rtcMicrophoneInput = new QAudioInput(inputDevice, format, this);
        // Request a consistent 20 ms capture buffer regardless of mono/stereo
        // format. A fixed byte count made mono capture retain twice as much
        // audio as stereo capture at the same sample rate.
        const int targetCaptureBufferBytes = format.bytesForDuration(20000);
        if (targetCaptureBufferBytes > 0)
            m_rtcMicrophoneInput->setBufferSize(targetCaptureBufferBytes);
        m_rtcMicrophoneRoomId = roomId;
        m_rtcMicrophoneSampleRate = format.sampleRate();
        m_rtcMicrophoneChannels = format.channelCount();
        m_rtcMicrophoneBuffer.clear();
        m_rtcMicrophoneDevice = m_rtcMicrophoneInput->start();
        if (!m_rtcMicrophoneDevice || m_rtcMicrophoneInput->error() != QAudio::NoError ||
            m_rtcMicrophoneInput->state() == QAudio::StoppedState) {
            errorMessage = tr("Could not open microphone input: %1").arg(inputDevice.deviceName());
            if (m_rtcMicrophoneInput) {
                m_rtcMicrophoneInput->stop();
                m_rtcMicrophoneInput->deleteLater();
                m_rtcMicrophoneInput = nullptr;
            }
            m_rtcMicrophoneDevice = nullptr;
            m_rtcMicrophoneRoomId.clear();
            char *stopError = nullptr;
            astro_matrix_stop_rtc_audio(m_matrixClient, roomIdBytes.constData(), &stopError);
            if (stopError) astro_string_free(stopError);
        } else {
            connect(m_rtcMicrophoneDevice, &QIODevice::readyRead,
                    this, &StorageWorker::captureRtcMicrophoneAudio);
            m_rtcAudioRoomId = roomId;
            m_rtcEchoCancellationEnabled = echoCancellationEnabled;
            m_rtcAutomaticMicrophoneGainEnabled = automaticMicrophoneGainEnabled;
            m_rtcRemoteAudioReferencePending.clear();
            m_rtcEchoReferenceFramesSubmitted = 0;
            m_rtcLateEchoReferenceFrames = 0;
            m_rtcMicrophoneFramesProcessed = 0;
            m_rtcLastRenderDelayMs = 0;
            m_rtcLastCaptureDelayMs = 0;
            m_rtcEchoReferenceDiagnosticsTimer.invalidate();
            qInfo() << "ASTRO_MICROPHONE: capture started" << inputDevice.deviceName()
                    << "rate:" << format.sampleRate()
                    << "channels:" << format.channelCount()
                    << "bufferBytes:" << m_rtcMicrophoneInput->bufferSize()
                    << "periodBytes:" << m_rtcMicrophoneInput->periodSize()
                    << "AEC:" << echoCancellationEnabled
                    << "NS:" << noiseSuppressionEnabled
                    << "high-pass:" << highPassFilterEnabled
                    << "AGC:" << automaticMicrophoneGainEnabled;
        }
    }

    if (result >= 0 && errorMessage.isEmpty()) {

        // Local microphone-level and ActiveSpeakersChanged events are drained
        // by pollRoomTimelineUpdates(). Start that poller here as well as from
        // timeline loading: a call must not depend on the room timeline having
        // been opened first for its microphone indicator to update.
        if (m_timelinePollTimer && !m_timelinePollTimer->isActive())
            m_timelinePollTimer->start();

        // Remote audio and video queues belong to the LiveKit audio session.
        // Keep their polling asleep until that session is actually connected.
        if (m_rtcAudioPollTimer)
            m_rtcAudioPollTimer->start();
        if (m_rtcVideoPollTimer)
            m_rtcVideoPollTimer->start();
    }

    emit matrixRtcAudioActionFinished(roomId, errorMessage);
}


void StorageWorker::setRtcAudioProcessingOptions(
    const QString &roomId,
    bool echoCancellationEnabled,
    bool noiseSuppressionEnabled,
    bool highPassFilterEnabled,
    bool automaticMicrophoneGainEnabled
)
{
    if (!m_matrixClient || roomId.isEmpty() || roomId != m_rtcAudioRoomId) {
        qWarning() << "ASTRO RTC AUDIO PROCESSING: cannot update options for inactive room" << roomId;
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    char *error = nullptr;
    const int32_t result = astro_matrix_set_rtc_audio_processing_options(
        m_matrixClient, roomIdBytes.constData(),
        echoCancellationEnabled ? 1 : 0,
        noiseSuppressionEnabled ? 1 : 0,
        highPassFilterEnabled ? 1 : 0,
        automaticMicrophoneGainEnabled ? 1 : 0,
        &error
    );
    QString errorMessage;
    if (error) {
        errorMessage = rustErrorToQString(error);
        astro_string_free(error);
    }
    if (result < 0) {
        qWarning() << "ASTRO RTC AUDIO PROCESSING: update failed"
                   << (errorMessage.isEmpty() ? QStringLiteral("unknown error") : errorMessage);
        return;
    }

    m_rtcEchoCancellationEnabled = echoCancellationEnabled;
    m_rtcAutomaticMicrophoneGainEnabled = automaticMicrophoneGainEnabled;
    m_rtcRemoteAudioReferencePending.clear();
    m_rtcEchoReferenceFramesSubmitted = 0;
    m_rtcLateEchoReferenceFrames = 0;
    m_rtcMicrophoneFramesProcessed = 0;
    m_rtcLastRenderDelayMs = 0;
    m_rtcLastCaptureDelayMs = 0;
    m_rtcEchoReferenceDiagnosticsTimer.invalidate();
    qInfo() << "ASTRO RTC AUDIO PROCESSING: active call options updated"
            << "AEC:" << echoCancellationEnabled
            << "NS:" << noiseSuppressionEnabled
            << "high-pass:" << highPassFilterEnabled
            << "AGC:" << automaticMicrophoneGainEnabled;
}


void StorageWorker::setRtcCameraOpenGLContext(
    QOpenGLContext *context,
    QOffscreenSurface *surface
)
{
    m_rtcCameraOpenGLContext = context;
    m_rtcCameraOffscreenSurface = surface;
}


bool StorageWorker::makeRtcCameraOpenGLContextCurrent(
    QOpenGLContext **previousContext,
    QSurface **previousSurface
)
{
    if (previousContext)
        *previousContext = QOpenGLContext::currentContext();
    if (previousSurface) {
        QOpenGLContext *previous =
            previousContext ? *previousContext : QOpenGLContext::currentContext();
        *previousSurface = previous ? previous->surface() : nullptr;
    }

    if (!m_rtcCameraOpenGLContext ||
        !m_rtcCameraOffscreenSurface ||
        !m_rtcCameraOpenGLContext->isValid() ||
        !m_rtcCameraOffscreenSurface->isValid()) {
        return false;
    }

    if (QOpenGLContext::currentContext() == m_rtcCameraOpenGLContext)
        return true;

    QOpenGLContext *previous =
        previousContext ? *previousContext : QOpenGLContext::currentContext();
    if (previous)
        previous->doneCurrent();

    if (m_rtcCameraOpenGLContext->makeCurrent(m_rtcCameraOffscreenSurface))
        return true;

    // If the shared context cannot be activated, leave the caller's context
    // in the same state it had before the attempted switch.
    if (previous && previousSurface && *previousSurface &&
        previous->isValid()) {
        previous->makeCurrent(*previousSurface);
    }
    return false;
}


void StorageWorker::releaseRtcCameraOpenGLContext(
    QOpenGLContext *previousContext,
    QSurface *previousSurface
)
{
    // If the shared context was already current on entry, it belongs to the
    // caller and must remain current when this operation finishes.
    if (previousContext == m_rtcCameraOpenGLContext)
        return;

    if (m_rtcCameraOpenGLContext &&
        QOpenGLContext::currentContext() == m_rtcCameraOpenGLContext) {
        m_rtcCameraOpenGLContext->doneCurrent();
    }

    // Restore the context/surface pair that was current when readback began.
    // A null previous context intentionally leaves no context current.
    if (previousContext && previousSurface &&
        previousContext->isValid() &&
        previousContext->thread() == QThread::currentThread()) {
        previousContext->makeCurrent(previousSurface);
    }
}


void StorageWorker::startRtcVideo(
    const QString &roomId,
    int width,
    int height
)
{
    // Do not destroy a camera while the platform backend is still loading,
    // capturing, or asynchronously unloading it. Defer track setup until the
    // shared camera-release completion path confirms UnloadedStatus.
    if (m_rtcCamera || m_rtcBackgroundCameraStopPending) {
        m_rtcStartVideoAfterBackgroundUnload = true;
        m_rtcStartVideoAfterBackgroundUnloadRoomId = roomId;
        m_rtcStartVideoAfterBackgroundUnloadWidth = width;
        m_rtcStartVideoAfterBackgroundUnloadHeight = height;
        m_rtcSwitchCameraAfterBackgroundUnload = false;
        m_rtcSwitchCameraAfterBackgroundUnloadRoomId.clear();
        m_rtcSwitchCameraAfterBackgroundUnloadDeviceId.clear();
        m_rtcBackgroundCameraRestartAfterStop = false;
        m_rtcBackgroundCameraRestartRoomId.clear();
        m_rtcBackgroundCameraRestartDeviceId.clear();
        qInfo() << "ASTRO_BACKGROUND_CAMERA: deferring video-track start until camera unload"
                << "room:" << roomId
                << "cameraStatus:" << (m_rtcCamera
                    ? static_cast<int>(m_rtcCamera->status()) : -1)
                << "unloadPending:" << m_rtcBackgroundCameraStopPending;
        // Stop the camera using the room that owns its current track. The
        // requested new room is retained separately for the deferred start.
        stopRtcBackgroundCamera(m_rtcVideoRoomId);
        return;
    }

    stopRtcCamera();
    if (!m_matrixClient || roomId.isEmpty()) {
        emit matrixRtcVideoActionFinished(
            roomId,
            !m_matrixClient
                ? tr("No active Matrix session")
                : tr("Room ID is empty")
        );
        return;
    }

    if (width < 2 || height < 2) {
        emit matrixRtcVideoActionFinished(
            roomId,
            tr("Invalid camera dimensions")
        );
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    char *error = nullptr;
    const int32_t result = astro_matrix_start_rtc_video(
        m_matrixClient,
        roomIdBytes.constData(),
        static_cast<uint32_t>(width),
        static_cast<uint32_t>(height),
        &error
    );

    QString errorMessage;
    if (error) {
        errorMessage = rustErrorToQString(error);
        astro_string_free(error);
    }
    if (result < 0 && errorMessage.isEmpty())
        errorMessage = tr("Could not start LiveKit video");

    if (result >= 0 && errorMessage.isEmpty()) {
        // Foreground QML frames and background native-camera frames share this
        // conversion surface and are normalized to the published track size.
        m_rtcVideoWidth = width;
        m_rtcVideoHeight = height;
        m_rtcVideoSurface = new RtcCameraVideoSurface(
            this, roomId, width, height, this
        );
        m_rtcVideoRoomId = roomId;
        qInfo() << "RTC camera CPU frame bridge ready for Qt Quick VideoOutput";
    }

    if (result >= 0 && !errorMessage.isEmpty()) {
        stopRtcCamera();
        char *stopError = nullptr;
        astro_matrix_stop_rtc_video(
            m_matrixClient, roomIdBytes.constData(), &stopError
        );
        if (stopError)
            astro_string_free(stopError);
    }

    emit matrixRtcVideoActionFinished(roomId, errorMessage);
}



void StorageWorker::startRtcBackgroundCamera(
    const QString &roomId,
    const QString &deviceId
)
{
    QString errorMessage;
    QString selectedDeviceId;
    bool recoverExistingCamera = false;

    qInfo() << "ASTRO_BACKGROUND_CAMERA: native start requested"
            << "room:" << roomId
            << "deviceId:" << deviceId
            << "workerThread:" << QThread::currentThreadId()
            << "workerThreadObject:" << thread()
            << "matrixSession:" << (m_matrixClient != nullptr)
            << "videoSurface:" << m_rtcVideoSurface
            << "surfaceRoom:" << m_rtcVideoRoomId
            << "surfaceActive:" << (m_rtcVideoSurface && m_rtcVideoSurface->isActive());

    {
        QMutexLocker locker(&m_rtcCameraFrameMutex);

        if (!m_matrixClient || roomId.isEmpty()) {
            errorMessage = !m_matrixClient
                ? tr("No active Matrix session")
                : tr("Room ID is empty");
        } else if (!m_rtcVideoSurface || m_rtcVideoRoomId != roomId) {
            errorMessage = QStringLiteral(
                "The LiveKit camera track is not ready"
            );
        } else if (m_rtcBackgroundCameraStartPending) {
            // An app-state transition can issue duplicate start requests.
            return;
        } else if (m_rtcBackgroundCameraStopPending) {
            // The camera is still unloading. Remember the newest background
            // request and start it only after UnloadedStatus is confirmed.
            m_rtcBackgroundCameraRestartAfterStop = true;
            m_rtcBackgroundCameraRestartRoomId = roomId;
            m_rtcBackgroundCameraRestartDeviceId = deviceId;
            qInfo() << "RTC background camera restart deferred until unload completes";
            return;
        } else if (m_rtcCamera) {
            if (m_rtcCamera->status() == QCamera::ActiveStatus &&
                m_rtcVideoRoomId == roomId &&
                m_rtcVideoSurface &&
                m_rtcVideoSurface->isActive()) {
                qInfo() << "ASTRO_BACKGROUND_CAMERA: start request found"
                        << "an already active camera; keeping current capture"
                        << "room:" << roomId
                        << "generation:" << m_rtcCameraGeneration;
                return;
            }

            // Retain the newest foreground request and retry release of a
            // camera object left behind by a stalled asynchronous unload.
            m_rtcBackgroundCameraRestartAfterStop = true;
            m_rtcBackgroundCameraRestartRoomId = roomId;
            m_rtcBackgroundCameraRestartDeviceId = deviceId;
            recoverExistingCamera = true;
            qWarning() << "ASTRO_BACKGROUND_CAMERA: existing camera requires"
                       << "release before restart"
                       << "status:" << static_cast<int>(m_rtcCamera->status())
                       << "state:" << static_cast<int>(m_rtcCamera->state())
                       << "unloadPending:" << m_rtcBackgroundCameraStopPending;
        } else {

            QCameraInfo selected;
            const QList<QCameraInfo> cameras =
                QCameraInfo::availableCameras();

            qInfo() << "ASTRO_BACKGROUND_CAMERA: camera enumeration"
                    << "count:" << cameras.size()
                    << "requestedDevice:" << deviceId;
            for (const QCameraInfo &camera : cameras) {
                qInfo() << "ASTRO_BACKGROUND_CAMERA: available device"
                        << camera.deviceName()
                        << camera.description()
                        << "position:" << static_cast<int>(camera.position())
                        << "orientation:" << camera.orientation();
                if (!deviceId.isEmpty() &&
                    camera.deviceName() == deviceId) {
                    selected = camera;
                    break;
                }
            }

            if (selected.deviceName().isEmpty())
                selected = QCameraInfo::defaultCamera();

            if (selected.deviceName().isEmpty()) {
                errorMessage = QStringLiteral(
                    "No native camera device is available"
                );
            } else {
                selectedDeviceId = selected.deviceName();

                qInfo() << "ASTRO_BACKGROUND_CAMERA: constructing native QCamera"
                        << "device:" << selectedDeviceId
                        << "description:" << selected.description()
                        << "workerThread:" << QThread::currentThreadId()
                        << "parent:" << this;

                m_rtcCamera = new QCamera(selected, this);
                const quint64 cameraGeneration = ++m_rtcCameraGeneration;
                const QPointer<QCamera> cameraGuard(m_rtcCamera);

                connect(
                    m_rtcCamera,
                    &QCamera::stateChanged,
                    this,
                    [this, roomId, cameraGuard, cameraGeneration](QCamera::State state) {
                        if (cameraGuard && m_rtcCamera == cameraGuard.data() &&
                            m_rtcCameraGeneration == cameraGeneration) {
                            qInfo() << "ASTRO_BACKGROUND_CAMERA: native state changed"
                                    << "room:" << roomId
                                    << "state:" << static_cast<int>(state)
                                    << "status:" << static_cast<int>(m_rtcCamera->status())
                                    << "error:" << static_cast<int>(m_rtcCamera->error())
                                    << "errorString:" << m_rtcCamera->errorString()
                                    << "thread:" << QThread::currentThreadId();
                        }
                    }
                );
                connect(
                    m_rtcCamera,
                    &QCamera::statusChanged,
                    this,
                    [this, roomId, cameraGuard, cameraGeneration](QCamera::Status status) {
                        if (!cameraGuard || m_rtcCamera != cameraGuard.data() ||
                            m_rtcCameraGeneration != cameraGeneration)
                            return;
                        qInfo() << "ASTRO_BACKGROUND_CAMERA: native status changed"
                                << "room:" << roomId
                                << "status:" << static_cast<int>(status)
                                << "state:" << (m_rtcCamera
                                    ? static_cast<int>(m_rtcCamera->state()) : -1)
                                << "error:" << (m_rtcCamera
                                    ? static_cast<int>(m_rtcCamera->error()) : -1)
                                << "errorString:" << (m_rtcCamera
                                    ? m_rtcCamera->errorString() : QString())
                                << "thread:" << QThread::currentThreadId();
                    }
                );
                connect(
                    m_rtcCamera,
                    QOverload<QCamera::Error>::of(&QCamera::error),
                    this,
                    [this, roomId, cameraGuard, cameraGeneration](QCamera::Error error) {
                        if (!cameraGuard || m_rtcCamera != cameraGuard.data() ||
                            m_rtcCameraGeneration != cameraGeneration)
                            return;
                        qWarning() << "ASTRO_BACKGROUND_CAMERA: native camera error signal"
                                   << "room:" << roomId
                                   << "error:" << static_cast<int>(error)
                                   << "status:" << (m_rtcCamera
                                       ? static_cast<int>(m_rtcCamera->status()) : -1)
                                   << "state:" << (m_rtcCamera
                                       ? static_cast<int>(m_rtcCamera->state()) : -1)
                                   << "errorString:" << (m_rtcCamera
                                       ? m_rtcCamera->errorString() : QString())
                                   << "thread:" << QThread::currentThreadId();
                    }
                );

                qInfo() << "ASTRO_BACKGROUND_CAMERA: native QCamera constructed"
                        << "camera:" << m_rtcCamera
                        << "status:" << static_cast<int>(m_rtcCamera->status())
                        << "state:" << static_cast<int>(m_rtcCamera->state())
                        << "available:" << m_rtcCamera->isAvailable()
                        << "error:" << static_cast<int>(m_rtcCamera->error())
                        << "errorString:" << m_rtcCamera->errorString();

                qInfo() << "ASTRO_BACKGROUND_CAMERA: setting native camera capture mode"
                        << "mode:" << static_cast<int>(QCamera::CaptureVideo)
                        << "camera:" << m_rtcCamera;
                m_rtcCamera->setCaptureMode(QCamera::CaptureVideo);
                qInfo() << "ASTRO_BACKGROUND_CAMERA: native capture mode configured"
                        << "status:" << static_cast<int>(m_rtcCamera->status())
                        << "state:" << static_cast<int>(m_rtcCamera->state())
                        << "available:" << m_rtcCamera->isAvailable()
                        << "error:" << static_cast<int>(m_rtcCamera->error())
                        << "errorString:" << m_rtcCamera->errorString();

                // Load first so the camera backend can report its real
                // viewfinder capabilities. Starting with the backend's
                // default format can select a GL-backed surface that this
                // CPU-only RTC surface deliberately refuses.
                m_rtcBackgroundCameraStartPending = true;
                m_rtcBackgroundCameraPendingRoomId = roomId;
                m_rtcBackgroundCameraPendingDeviceId = selectedDeviceId;

                connect(
                    m_rtcCamera,
                    &QCamera::statusChanged,
                    this,
                    [this, roomId, cameraGuard, cameraGeneration](QCamera::Status status) {
                        if (!cameraGuard || m_rtcCamera != cameraGuard.data() ||
                            m_rtcCameraGeneration != cameraGeneration ||
                            !m_rtcBackgroundCameraStartPending ||
                            m_rtcBackgroundCameraPendingRoomId != roomId)
                            return;

                        qInfo() << "RTC background camera status:"
                                << static_cast<int>(status)
                                << "available:" << m_rtcCamera->isAvailable();

                        if (status == QCamera::LoadedStatus) {
                            if (!m_rtcVideoSurface ||
                                m_rtcVideoRoomId != roomId) {
                                const QString message = QStringLiteral(
                                    "The RTC video surface is no longer available"
                                );
                                m_rtcBackgroundCameraStartPending = false;
                                m_rtcBackgroundCameraPendingRoomId.clear();
                                m_rtcBackgroundCameraPendingDeviceId.clear();
                                emit matrixRtcBackgroundCameraActionFinished(
                                    roomId, false, QString(), message
                                );
                                stopRtcBackgroundCamera(roomId);
                                return;
                            }

                            const QList<QVideoFrame::PixelFormat> surfaceFormats =
                                m_rtcVideoSurface->supportedPixelFormats(
                                    QAbstractVideoBuffer::NoHandle
                                );
                            const QList<QCameraViewfinderSettings> cameraSettings =
                                m_rtcCamera->supportedViewfinderSettings();

                            // Prefer formats already handled efficiently by
                            // RtcCameraVideoSurface, then the packed RGB
                            // format observed from the working foreground
                            // camera. The camera's own settings list is
                            // already ordered by backend preference.
                            const QList<QVideoFrame::PixelFormat> formatPriority = {
                                QVideoFrame::Format_YUV420P,
                                QVideoFrame::Format_NV12,
                                QVideoFrame::Format_YV12,
                                QVideoFrame::Format_NV21,
                                QVideoFrame::Format_YUYV,
                                QVideoFrame::Format_UYVY,
                                QVideoFrame::Format_ARGB32_Premultiplied,
                                QVideoFrame::Format_ARGB32,
                                QVideoFrame::Format_RGB32,
                                QVideoFrame::Format_RGB24
                            };

                            QCameraViewfinderSettings selectedSettings;
                            bool foundCompatibleSettings = false;

                            qInfo() << "ASTRO_BACKGROUND_CAMERA: viewfinder capabilities"
                                    << "cameraSettings:" << cameraSettings.size()
                                    << "surfaceCpuFormats:" << surfaceFormats;

                            // This Ubuntu Touch backend exposes no
                            // supported viewfinder settings and selects an
                            // RGB32 GL texture. Negotiate that known-supported
                            // surface before starting QCamera; do not probe
                            // CPU formats or try to replace the surface after
                            // the camera has entered ActiveStatus.
                            if (cameraSettings.isEmpty()) {
                                m_rtcVideoSurface->setAllowGlTextureFrames(true);

                                qInfo() << "ASTRO_BACKGROUND_CAMERA: camera backend"
                                        << "exposes no viewfinder settings; enabling"
                                        << "GL texture readback before attaching surface"
                                        << "device:"
                                        << m_rtcBackgroundCameraPendingDeviceId;

                                m_rtcCamera->setViewfinder(m_rtcVideoSurface);

                                qInfo() << "ASTRO_BACKGROUND_CAMERA: GL viewfinder"
                                        << "attached before camera start"
                                        << "surfaceAccepted:"
                                        << m_rtcVideoSurface->hasAcceptedFormat()
                                        << "surfaceActive:"
                                        << m_rtcVideoSurface->isActive();

                                m_rtcNativeGlFrameCount.storeRelease(0);
                                m_rtcNativeGlWatchdogPreviousCount = 0;
                                m_rtcNativeGlWatchdogTicks = 0;
                                if (m_rtcBackgroundCameraWatchdogTimer)
                                    m_rtcBackgroundCameraWatchdogTimer->start();
                                qInfo() << "ASTRO_BACKGROUND_CAMERA: native camera watchdog started"
                                        << "intervalMs:"
                                        << (m_rtcBackgroundCameraWatchdogTimer
                                            ? m_rtcBackgroundCameraWatchdogTimer->interval() : -1);

                                m_rtcCamera->start();
                                return;
                            }

                            for (QVideoFrame::PixelFormat preferredFormat : formatPriority) {
                                if (!surfaceFormats.contains(preferredFormat))
                                    continue;

                                for (const QCameraViewfinderSettings &candidate : cameraSettings) {
                                    if (candidate.pixelFormat() != preferredFormat)
                                        continue;

                                    const QSize resolution = candidate.resolution();
                                    if (!resolution.isEmpty() &&
                                        ((resolution.width() & 1) ||
                                         (resolution.height() & 1))) {
                                        continue;
                                    }

                                    selectedSettings = candidate;
                                    foundCompatibleSettings = true;
                                    break;
                                }

                                if (foundCompatibleSettings)
                                    break;
                            }

                            if (!foundCompatibleSettings) {
                                QStringList cameraFormats;
                                for (const QCameraViewfinderSettings &candidate : cameraSettings) {
                                    cameraFormats.append(
                                        QStringLiteral("%1x%2:%3@%4-%5")
                                            .arg(candidate.resolution().width())
                                            .arg(candidate.resolution().height())
                                            .arg(static_cast<int>(candidate.pixelFormat()))
                                            .arg(candidate.minimumFrameRate())
                                            .arg(candidate.maximumFrameRate())
                                    );
                                }

                                const QString message = QStringLiteral(
                                    "The native camera has no viewfinder format compatible with the CPU video surface"
                                );
                                qWarning() << "ASTRO_BACKGROUND_CAMERA: no compatible viewfinder format"
                                           << "cameraFormats:" << cameraFormats
                                           << "surfaceFormats:" << surfaceFormats;

                                m_rtcBackgroundCameraStartPending = false;
                                m_rtcBackgroundCameraPendingRoomId.clear();
                                m_rtcBackgroundCameraPendingDeviceId.clear();
                                emit matrixRtcBackgroundCameraActionFinished(
                                    roomId, false, QString(), message
                                );
                                stopRtcBackgroundCamera(roomId);
                                return;
                            }

                            m_rtcCamera->setViewfinderSettings(selectedSettings);
                            m_rtcCamera->setViewfinder(m_rtcVideoSurface);

                            qInfo() << "ASTRO_BACKGROUND_CAMERA: selected CPU viewfinder format"
                                    << "pixelFormat:"
                                    << static_cast<int>(selectedSettings.pixelFormat())
                                    << "resolution:" << selectedSettings.resolution()
                                    << "minimumFps:" << selectedSettings.minimumFrameRate()
                                    << "maximumFps:" << selectedSettings.maximumFrameRate()
                                    << "device:" << m_rtcBackgroundCameraPendingDeviceId;

                            qInfo() << "ASTRO_BACKGROUND_CAMERA: starting camera with negotiated viewfinder settings"
                                    << "device:" << m_rtcBackgroundCameraPendingDeviceId
                                    << "thread:" << QThread::currentThreadId();
                            m_rtcCamera->start();
                            return;
                        }

                        if (status == QCamera::ActiveStatus) {
                            const bool surfaceAccepted =
                                m_rtcVideoSurface &&
                                m_rtcVideoSurface->hasAcceptedFormat();
                            const QString activeDevice =
                                m_rtcBackgroundCameraPendingDeviceId;

                            qInfo() << "RTC native camera reached ActiveStatus;"
                                    << "viewfinder format accepted:" << surfaceAccepted
                                    << "surface active:"
                                    << (m_rtcVideoSurface &&
                                        m_rtcVideoSurface->isActive());

                            if (!surfaceAccepted) {
                                const QString message = QStringLiteral(
                                    "The camera became active, but its GL viewfinder surface was not accepted"
                                );
                                qWarning() << "ASTRO_BACKGROUND_CAMERA: native GL viewfinder"
                                           << "was not accepted before ActiveStatus"
                                           << "device:" << activeDevice;
                                m_rtcBackgroundCameraStartPending = false;
                                m_rtcBackgroundCameraPendingRoomId.clear();
                                m_rtcBackgroundCameraPendingDeviceId.clear();
                                emit matrixRtcBackgroundCameraActionFinished(
                                    roomId, false, QString(), message
                                );
                                stopRtcBackgroundCamera(roomId);
                                return;
                            }

                            m_rtcBackgroundCameraStartPending = false;
                            m_rtcBackgroundCameraPendingRoomId.clear();
                            m_rtcBackgroundCameraPendingDeviceId.clear();

                            qInfo() << "RTC native background camera is active:"
                                    << activeDevice;
                            emit matrixRtcBackgroundCameraActionFinished(
                                roomId, true, activeDevice, QString()
                            );
                        }
                    },
                    Qt::AutoConnection
                );

                qInfo() << "ASTRO_BACKGROUND_CAMERA: native camera status handler connected"
                        << "camera:" << m_rtcCamera
                        << "thread:" << QThread::currentThreadId();

                connect(
                    m_rtcCamera,
                    QOverload<QCamera::Error>::of(&QCamera::error),
                    this,
                    [this, roomId, cameraGuard, cameraGeneration](QCamera::Error cameraError) {
                        if (!cameraGuard || m_rtcCamera != cameraGuard.data() ||
                            m_rtcCameraGeneration != cameraGeneration ||
                            cameraError == QCamera::NoError)
                            return;

                        const QString message = m_rtcCamera->errorString();
                        qWarning() << "RTC background camera error:"
                                   << static_cast<int>(cameraError)
                                   << message;

                        m_rtcBackgroundCameraStartPending = false;
                        m_rtcBackgroundCameraPendingRoomId.clear();
                        m_rtcBackgroundCameraPendingDeviceId.clear();

                        bool unloadAlreadyPending = false;
                        {
                            QMutexLocker cleanupLocker(&m_rtcCameraFrameMutex);
                            unloadAlreadyPending =
                                m_rtcBackgroundCameraStopPending;
                        }

                        // Do not delete a camera from its error callback.
                        // The backend may still be unwinding a capture or
                        // unload operation. Route cleanup through the same
                        // UnloadedStatus completion path as normal teardown.
                        emit matrixRtcBackgroundCameraActionFinished(
                            roomId, false, QString(), message
                        );
                        if (!unloadAlreadyPending)
                            stopRtcBackgroundCamera(roomId);
                    },
                    Qt::QueuedConnection
                );

                qInfo() << "ASTRO_BACKGROUND_CAMERA: native camera error handler connected"
                        << "camera:" << m_rtcCamera
                        << "thread:" << QThread::currentThreadId();

                qInfo() << "ASTRO_BACKGROUND_CAMERA: loading native camera before format negotiation"
                        << "statusBefore:" << static_cast<int>(m_rtcCamera->status())
                        << "device:" << selectedDeviceId
                        << "thread:" << QThread::currentThreadId();
                m_rtcCamera->load();
                qInfo() << "ASTRO_BACKGROUND_CAMERA: asynchronous load state"
                        << "status:" << static_cast<int>(m_rtcCamera->status())
                        << "state:" << static_cast<int>(m_rtcCamera->state())
                        << "generation:" << cameraGeneration;
                qInfo() << "ASTRO_BACKGROUND_CAMERA: QCamera::load returned"
                        << "statusAfter:" << static_cast<int>(m_rtcCamera->status())
                        << "stateAfter:" << static_cast<int>(m_rtcCamera->state())
                        << "errorAfter:" << static_cast<int>(m_rtcCamera->error())
                        << "errorString:" << m_rtcCamera->errorString();

                // All startup completion is handled by the queued
                // statusChanged callback above. Keeping a single completion
                // path avoids reporting success before the viewfinder has
                // accepted a CPU-backed format, and avoids duplicate signals
                // when a backend changes status synchronously inside start().

                // Device availability only means that a service exists. It
                // does not mean that capture has started. Wait for ActiveStatus
                // and fail explicitly if the backend never activates.
                QTimer::singleShot(8000, this, [this, roomId, cameraGuard, cameraGeneration]() {
                    if (!cameraGuard || m_rtcCamera != cameraGuard.data() ||
                        m_rtcCameraGeneration != cameraGeneration ||
                        !m_rtcBackgroundCameraStartPending ||
                        m_rtcBackgroundCameraPendingRoomId != roomId)
                        return;

                    const QString message = m_rtcCamera
                        ? m_rtcCamera->errorString()
                        : tr("The native camera disappeared");
                    m_rtcBackgroundCameraStartPending = false;
                    m_rtcBackgroundCameraPendingRoomId.clear();
                    m_rtcBackgroundCameraPendingDeviceId.clear();

                    emit matrixRtcBackgroundCameraActionFinished(
                        roomId,
                        false,
                        QString(),
                        message.isEmpty()
                            ? QStringLiteral(
                                "The native camera did not become active within 8 seconds"
                              )
                            : message
                    );

                    // Timeout is not proof that the device has closed.
                    // Request unload and wait for UnloadedStatus instead of
                    // deleting QCamera while its backend may still be active.
                    stopRtcBackgroundCamera(roomId);
                });

                qInfo() << "RTC native background camera start requested; awaiting ActiveStatus:"
                        << selected.description() << selectedDeviceId;
            }
        }
    }

    if (recoverExistingCamera) {
        stopRtcBackgroundCamera(roomId);
        return;
    }

    if (!errorMessage.isEmpty()) {
        qWarning() << "ASTRO_BACKGROUND_CAMERA: native start rejected"
                   << "room:" << roomId
                   << "error:" << errorMessage
                   << "workerThread:" << QThread::currentThreadId();
        emit matrixRtcBackgroundCameraActionFinished(
            roomId, false, QString(), errorMessage
        );
    }
}


void StorageWorker::stopRtcBackgroundCamera(const QString &roomId)
{
    qInfo() << "ASTRO_BACKGROUND_CAMERA: native stop request received"
            << "room:" << roomId
            << "workerThread:" << QThread::currentThreadId()
            << "camera:" << m_rtcCamera
            << "cameraStatus:" << (m_rtcCamera
                ? static_cast<int>(m_rtcCamera->status()) : -1)
            << "cameraState:" << (m_rtcCamera
                ? static_cast<int>(m_rtcCamera->state()) : -1);

    QCamera *cameraToUnload = nullptr;
    bool alreadyStopped = false;

    {
        QMutexLocker locker(&m_rtcCameraFrameMutex);

        // Reject stale requests before touching a queued foreground restart.
        if (m_rtcCamera && !roomId.isEmpty() && roomId != m_rtcVideoRoomId) {
            qInfo() << "ASTRO_BACKGROUND_CAMERA: ignoring stale stop request"
                    << "room:" << roomId << "activeRoom:" << m_rtcVideoRoomId;
            return;
        }

        if (m_rtcBackgroundCameraStartPending &&
            (roomId.isEmpty() ||
             roomId == m_rtcBackgroundCameraPendingRoomId)) {
            m_rtcBackgroundCameraStartPending = false;
            m_rtcBackgroundCameraPendingRoomId.clear();
            m_rtcBackgroundCameraPendingDeviceId.clear();
        }

        if (m_rtcBackgroundCameraStopPending) {
            // Teardown takes precedence, but duplicate lifecycle stops must
            // not erase a foreground restart queued during this unload.
            if (m_rtcStopVideoAfterBackgroundUnload ||
                m_rtcStopAudioAfterBackgroundUnload) {
                m_rtcBackgroundCameraRestartAfterStop = false;
                m_rtcBackgroundCameraRestartRoomId.clear();
                m_rtcBackgroundCameraRestartDeviceId.clear();
            }
            qInfo() << "ASTRO_BACKGROUND_CAMERA: unload already pending;"
                    << "preserving restart intent:"
                    << m_rtcBackgroundCameraRestartAfterStop;
            return;
        }

        if (m_rtcStopVideoAfterBackgroundUnload ||
            m_rtcStopAudioAfterBackgroundUnload) {
            m_rtcBackgroundCameraRestartAfterStop = false;
            m_rtcBackgroundCameraRestartRoomId.clear();
            m_rtcBackgroundCameraRestartDeviceId.clear();
        }

        if (!m_rtcCamera) {
            alreadyStopped = true;
        } else {
            m_rtcBackgroundCameraStopPending = true;
            m_rtcBackgroundCameraStopRoomId =
                roomId.isEmpty() ? m_rtcVideoRoomId : roomId;
            m_rtcBackgroundCameraUnloadAttempts = 0;
            cameraToUnload = m_rtcCamera;
        }
    }

    if (alreadyStopped) {
        emit matrixRtcBackgroundCameraActionFinished(
            roomId, false, QString(), QString()
        );
        return;
    }

    if (!cameraToUnload)
        return;

    const quint64 cameraGeneration = m_rtcCameraGeneration;
    const QPointer<QCamera> cameraGuard(cameraToUnload);

    // QCamera::stop() only returns to LoadedState and keeps the device open.
    // unload() closes the device asynchronously. Keep the camera and its
    // viewfinder alive until the backend confirms UnloadedStatus.
    connect(
        cameraToUnload,
        &QCamera::statusChanged,
        this,
        [this, cameraGuard, cameraGeneration](QCamera::Status status) {
            if (!cameraGuard || cameraGuard.data() != m_rtcCamera ||
                cameraGeneration != m_rtcCameraGeneration ||
                !m_rtcBackgroundCameraStopPending ||
                status != QCamera::UnloadedStatus) {
                return;
            }
            finishRtcBackgroundCameraStop();
        },
        Qt::QueuedConnection
    );

    qInfo() << "RTC native background camera unloading:"
            << m_rtcBackgroundCameraStopRoomId
            << "current status:" << static_cast<int>(cameraToUnload->status());

    if (!cameraGuard || cameraGuard.data() != m_rtcCamera ||
        cameraGeneration != m_rtcCameraGeneration)
        return;
    cameraGuard->unload();

    // Some backends complete unload synchronously and may not emit another
    // statusChanged notification after the call returns.
    if (cameraGuard && cameraGuard.data() == m_rtcCamera &&
        cameraGeneration == m_rtcCameraGeneration &&
        cameraGuard->status() == QCamera::UnloadedStatus) {
        finishRtcBackgroundCameraStop();
    } else {
        QTimer::singleShot(4000, this, [this, cameraGuard, cameraGeneration]() {
            checkRtcBackgroundCameraUnload(cameraGuard, cameraGeneration);
        });
    }
}


void StorageWorker::checkRtcBackgroundCameraUnload(
    const QPointer<QCamera> &cameraGuard,
    quint64 cameraGeneration
)
{
    if (!cameraGuard || cameraGuard.data() != m_rtcCamera ||
        cameraGeneration != m_rtcCameraGeneration ||
        !m_rtcBackgroundCameraStopPending)
        return;

    if (cameraGuard->status() == QCamera::UnloadedStatus) {
        finishRtcBackgroundCameraStop();
        return;
    }

    if (m_rtcBackgroundCameraUnloadAttempts >= 3) {
        const QString failedRoom = m_rtcBackgroundCameraStopRoomId;
        const QString message = QStringLiteral(
            "The camera service did not release the camera after 3 unload retries"
        );
        qWarning() << "ASTRO_BACKGROUND_CAMERA: unload retries exhausted;"
                   << "retaining camera object for a later recovery attempt"
                   << "room:" << failedRoom
                   << "status:" << static_cast<int>(cameraGuard->status())
                   << "state:" << static_cast<int>(cameraGuard->state())
                   << "error:" << static_cast<int>(cameraGuard->error())
                   << "errorString:" << cameraGuard->errorString();
        m_rtcBackgroundCameraStopPending = false;
        m_rtcBackgroundCameraStopRoomId.clear();
        m_rtcBackgroundCameraUnloadAttempts = 0;
        emit matrixRtcBackgroundCameraActionFinished(
            failedRoom, false, QString(), message
        );
        return;
    }

    ++m_rtcBackgroundCameraUnloadAttempts;
    qWarning() << "ASTRO_BACKGROUND_CAMERA: retrying camera unload"
               << "attempt:" << m_rtcBackgroundCameraUnloadAttempts
               << "status:" << static_cast<int>(cameraGuard->status())
               << "state:" << static_cast<int>(cameraGuard->state());
    cameraGuard->stop();
    cameraGuard->unload();

    if (cameraGuard->status() == QCamera::UnloadedStatus) {
        finishRtcBackgroundCameraStop();
        return;
    }
    QTimer::singleShot(4000, this, [this, cameraGuard, cameraGeneration]() {
        checkRtcBackgroundCameraUnload(cameraGuard, cameraGeneration);
    });
}


void StorageWorker::finishRtcBackgroundCameraStop()
{
    // String identifiers
    QString stoppedRoomId;
    QString restartRoomId;
    QString restartDeviceId;
    QString startVideoRoomId;
    QString stopVideoRoomId;
    QString stopAudioRoomId;
    QString switchCameraRoomId;
    QString switchCameraDeviceId;

    // Boolean state
    bool restart = false;
    bool startVideoAfterUnload = false;
    bool stopAudioAfterUnload = false;
    bool stopVideoAfterUnload = false;
    bool switchCameraAfterUnload = false;

    // Numeric dimensions
    int startVideoHeight = 0;
    int startVideoWidth = 0;

    {
        QMutexLocker locker(&m_rtcCameraFrameMutex);

        if (!m_rtcBackgroundCameraStopPending ||
            !m_rtcCamera ||
            m_rtcCamera->status() != QCamera::UnloadedStatus) {
            return;
        }

        stoppedRoomId = m_rtcBackgroundCameraStopRoomId;
        if (m_rtcBackgroundCameraWatchdogTimer)
            m_rtcBackgroundCameraWatchdogTimer->stop();
        m_rtcCamera->setViewfinder(
            static_cast<QAbstractVideoSurface *>(nullptr)
        );
        delete m_rtcCamera;
        m_rtcCamera = nullptr;

        m_rtcBackgroundCameraStopPending = false;
        m_rtcBackgroundCameraStopRoomId.clear();
        m_rtcBackgroundCameraUnloadAttempts = 0;

        stopVideoAfterUnload = m_rtcStopVideoAfterBackgroundUnload;
        stopVideoRoomId = m_rtcStopVideoAfterBackgroundUnloadRoomId;
        m_rtcStopVideoAfterBackgroundUnload = false;
        m_rtcStopVideoAfterBackgroundUnloadRoomId.clear();

        stopAudioAfterUnload = m_rtcStopAudioAfterBackgroundUnload;
        stopAudioRoomId = m_rtcStopAudioAfterBackgroundUnloadRoomId;
        m_rtcStopAudioAfterBackgroundUnload = false;
        m_rtcStopAudioAfterBackgroundUnloadRoomId.clear();

        startVideoAfterUnload = m_rtcStartVideoAfterBackgroundUnload;
        startVideoRoomId = m_rtcStartVideoAfterBackgroundUnloadRoomId;
        startVideoWidth = m_rtcStartVideoAfterBackgroundUnloadWidth;
        startVideoHeight = m_rtcStartVideoAfterBackgroundUnloadHeight;
        m_rtcStartVideoAfterBackgroundUnload = false;
        m_rtcStartVideoAfterBackgroundUnloadRoomId.clear();
        m_rtcStartVideoAfterBackgroundUnloadWidth = 0;
        m_rtcStartVideoAfterBackgroundUnloadHeight = 0;

        switchCameraAfterUnload = m_rtcSwitchCameraAfterBackgroundUnload;
        switchCameraRoomId = m_rtcSwitchCameraAfterBackgroundUnloadRoomId;
        switchCameraDeviceId = m_rtcSwitchCameraAfterBackgroundUnloadDeviceId;
        m_rtcSwitchCameraAfterBackgroundUnload = false;
        m_rtcSwitchCameraAfterBackgroundUnloadRoomId.clear();
        m_rtcSwitchCameraAfterBackgroundUnloadDeviceId.clear();

        // Explicit call teardown always wins over a deferred camera action.
        if (stopVideoAfterUnload || stopAudioAfterUnload) {
            startVideoAfterUnload = false;
            switchCameraAfterUnload = false;
        }

        restart = m_rtcBackgroundCameraRestartAfterStop &&
                  !stopVideoAfterUnload &&
                  !stopAudioAfterUnload &&
                  !startVideoAfterUnload &&
                  !switchCameraAfterUnload;
        restartRoomId = m_rtcBackgroundCameraRestartRoomId;
        restartDeviceId = m_rtcBackgroundCameraRestartDeviceId;
        m_rtcBackgroundCameraRestartAfterStop = false;
        m_rtcBackgroundCameraRestartRoomId.clear();
        m_rtcBackgroundCameraRestartDeviceId.clear();

        qInfo() << "RTC native background camera fully unloaded:"
                << stoppedRoomId;
    }

    // Report release only after the camera backend has closed the device.
    emit matrixRtcBackgroundCameraActionFinished(
        stoppedRoomId, false, QString(), QString()
    );

    if (stopVideoAfterUnload || stopAudioAfterUnload) {
        QMetaObject::invokeMethod(
            this,
            [this, stopVideoAfterUnload, stopVideoRoomId,
             stopAudioAfterUnload, stopAudioRoomId]() {
                if (stopVideoAfterUnload)
                    stopRtcVideo(stopVideoRoomId);
                if (stopAudioAfterUnload)
                    stopRtcAudio(stopAudioRoomId);
            },
            Qt::QueuedConnection
        );
        return;
    }

    if (startVideoAfterUnload && !startVideoRoomId.isEmpty()) {
        QMetaObject::invokeMethod(
            this,
            [this, startVideoRoomId, startVideoWidth, startVideoHeight]() {
                startRtcVideo(startVideoRoomId, startVideoWidth, startVideoHeight);
            },
            Qt::QueuedConnection
        );
        return;
    }

    if (switchCameraAfterUnload &&
        !switchCameraRoomId.isEmpty() &&
        !switchCameraDeviceId.isEmpty()) {
        QMetaObject::invokeMethod(
            this,
            [this, switchCameraRoomId, switchCameraDeviceId]() {
                finishRtcCameraSwitch(switchCameraRoomId, switchCameraDeviceId);
            },
            Qt::QueuedConnection
        );
        return;
    }

    if (restart && !restartRoomId.isEmpty()) {
        QMetaObject::invokeMethod(
            this,
            [this, restartRoomId, restartDeviceId]() {
                startRtcBackgroundCamera(restartRoomId, restartDeviceId);
            },
            Qt::QueuedConnection
        );
    }
}


void StorageWorker::stopRtcVideo(const QString &roomId)
{
    // An explicit stop supersedes any queued start or device switch.
    m_rtcStartVideoAfterBackgroundUnload = false;
    m_rtcStartVideoAfterBackgroundUnloadRoomId.clear();
    m_rtcStartVideoAfterBackgroundUnloadWidth = 0;
    m_rtcStartVideoAfterBackgroundUnloadHeight = 0;
    m_rtcSwitchCameraAfterBackgroundUnload = false;
    m_rtcSwitchCameraAfterBackgroundUnloadRoomId.clear();
    m_rtcSwitchCameraAfterBackgroundUnloadDeviceId.clear();

    // Native QCamera unload is asynchronous. Do not let stopRtcCamera()
    // delete the QCamera while its backend still owns the capture device.
    if (m_rtcCamera &&
        (roomId.isEmpty() || roomId == m_rtcVideoRoomId)) {
        m_rtcStopVideoAfterBackgroundUnload = true;
        m_rtcStopVideoAfterBackgroundUnloadRoomId = roomId;
        stopRtcBackgroundCamera(roomId);
        return;
    }

    stopRtcCamera();
    m_rtcVideoWidth = 0;
    m_rtcVideoHeight = 0;
    if (!m_matrixClient || roomId.isEmpty()) {
        emit matrixRtcVideoActionFinished(
            roomId,
            !m_matrixClient
                ? tr("No active Matrix session")
                : tr("Room ID is empty")
        );
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    char *error = nullptr;
    const int32_t result = astro_matrix_stop_rtc_video(
        m_matrixClient, roomIdBytes.constData(), &error
    );

    QString errorMessage;
    if (error) {
        errorMessage = rustErrorToQString(error);
        astro_string_free(error);
    }
    if (result < 0 && errorMessage.isEmpty())
        errorMessage = tr("Could not stop LiveKit video");

    emit matrixRtcVideoActionFinished(roomId, errorMessage);
}



void StorageWorker::processRtcCameraFrame(const QVideoFrame &frame)
{
    // RtcCameraVideoFilter calls this directly from the Qt Quick render
    // thread, where the camera's GL texture context is current. Serialize
    // against stopRtcCamera() so the surface cannot be deleted mid-frame.
    QMutexLocker locker(&m_rtcCameraFrameMutex);
    if (m_rtcVideoSurface && frame.isValid())
        m_rtcVideoSurface->present(frame);
}


void StorageWorker::processRtcCameraImage(
    const QString &roomId,
    const QImage &image
)
{
    if (image.isNull() || roomId.isEmpty())
        return;

    static QAtomicInt loggedCameraImage{0};
    if (loggedCameraImage.testAndSetOrdered(0, 1)) {
        const QColor sample = image.pixelColor(image.width() / 2, image.height() / 2);
        qInfo() << "RTC camera QML image:"
                << "format:" << image.format()
                << "size:" << image.size()
                << "centre RGBA:"
                << sample.red() << sample.green()
                << sample.blue() << sample.alpha();
    }

    QMutexLocker locker(&m_rtcCameraFrameMutex);
    if (!m_rtcVideoSurface || roomId != m_rtcVideoRoomId)
        return;

    // The direct AAL preview callback supplies a CPU-backed QImage. This
    // avoids depending on Qt Quick's GL renderer for camera capture.
    const QVideoFrame frame(image);
    if (frame.isValid())
        m_rtcVideoSurface->present(frame);
}


void StorageWorker::switchRtcCamera(const QString &roomId)
{
    if (!m_matrixClient || roomId.isEmpty() ||
        !m_rtcCamera || !m_rtcVideoSurface ||
        m_rtcVideoRoomId != roomId) {
        emit matrixRtcVideoActionFinished(
            roomId,
            !m_matrixClient
                ? tr("No active Matrix session")
                : !m_rtcCamera
                    ? tr("Camera is not running")
                    : tr("Room ID is empty or camera belongs to another room")
        );
        return;
    }

    const QList<QCameraInfo> cameras = QCameraInfo::availableCameras();
    if (cameras.size() < 2) {
        emit matrixRtcVideoActionFinished(
            roomId,
            tr("Only one camera is available")
        );
        return;
    }

    const QString currentDevice = QCameraInfo(*m_rtcCamera).deviceName();
    const QCamera::Position currentPosition =
        QCameraInfo(*m_rtcCamera).position();

    QCameraInfo selected;
    for (const QCameraInfo &camera : cameras) {
        if (camera.deviceName() != currentDevice &&
            camera.position() != QCamera::UnspecifiedPosition &&
            currentPosition != QCamera::UnspecifiedPosition &&
            camera.position() != currentPosition) {
            selected = camera;
            break;
        }
    }

    if (selected.deviceName().isEmpty()) {
        for (int i = 0; i < cameras.size(); ++i) {
            if (cameras.at(i).deviceName() == currentDevice) {
                selected = cameras.at((i + 1) % cameras.size());
                break;
            }
        }
    }

    if (selected.deviceName().isEmpty() ||
        selected.deviceName() == currentDevice) {
        emit matrixRtcVideoActionFinished(
            roomId,
            tr("Could not find another camera device")
        );
        return;
    }

    // Retain the video surface and selected device, but release the old
    // physical camera asynchronously before constructing its replacement.
    m_rtcSwitchCameraAfterBackgroundUnload = true;
    m_rtcSwitchCameraAfterBackgroundUnloadRoomId = roomId;
    m_rtcSwitchCameraAfterBackgroundUnloadDeviceId = selected.deviceName();
    m_rtcStartVideoAfterBackgroundUnload = false;
    m_rtcStartVideoAfterBackgroundUnloadRoomId.clear();
    m_rtcStartVideoAfterBackgroundUnloadWidth = 0;
    m_rtcStartVideoAfterBackgroundUnloadHeight = 0;
    m_rtcBackgroundCameraRestartAfterStop = false;
    m_rtcBackgroundCameraRestartRoomId.clear();
    m_rtcBackgroundCameraRestartDeviceId.clear();

    qInfo() << "ASTRO_BACKGROUND_CAMERA: deferring camera switch until unload"
            << "room:" << roomId
            << "from:" << currentDevice
            << "to:" << selected.deviceName()
            << "status:" << static_cast<int>(m_rtcCamera->status());
    stopRtcBackgroundCamera(roomId);
}


void StorageWorker::finishRtcCameraSwitch(
    const QString &roomId,
    const QString &deviceId
)
{
    if (!m_matrixClient || roomId.isEmpty() ||
        !m_rtcVideoSurface || m_rtcVideoRoomId != roomId ||
        m_rtcCamera || m_rtcBackgroundCameraStopPending) {
        emit matrixRtcVideoActionFinished(
            roomId,
            tr("Camera could not be switched after releasing the previous device")
        );
        return;
    }

    QCameraInfo selected;
    for (const QCameraInfo &camera : QCameraInfo::availableCameras()) {
        if (camera.deviceName() == deviceId) {
            selected = camera;
            break;
        }
    }
    if (selected.deviceName().isEmpty()) {
        emit matrixRtcVideoActionFinished(
            roomId,
            tr("The selected camera is no longer available")
        );
        return;
    }

    if (m_rtcCameraOpenGLContext &&
        !makeRtcCameraOpenGLContextCurrent()) {
        emit matrixRtcVideoActionFinished(
            roomId,
            tr("Could not activate the camera OpenGL context")
        );
        return;
    }

    m_rtcCamera = new QCamera(selected, this);
    const quint64 cameraGeneration = ++m_rtcCameraGeneration;
    const QPointer<QCamera> cameraGuard(m_rtcCamera);
    connect(
        m_rtcCamera, &QCamera::statusChanged, this,
        [this, cameraGuard, cameraGeneration](QCamera::Status status) {
            if (!cameraGuard || m_rtcCamera != cameraGuard.data() ||
                m_rtcCameraGeneration != cameraGeneration)
                return;
            qInfo() << "ASTRO_BACKGROUND_CAMERA: switched camera status"
                    << static_cast<int>(status);
        }
    );
    connect(
        m_rtcCamera,
        QOverload<QCamera::Error>::of(&QCamera::error),
        this,
        [this, cameraGuard, cameraGeneration](QCamera::Error cameraError) {
            if (!cameraGuard || m_rtcCamera != cameraGuard.data() ||
                m_rtcCameraGeneration != cameraGeneration ||
                cameraError == QCamera::NoError)
                return;
            qWarning() << "ASTRO_BACKGROUND_CAMERA: switched camera error"
                       << static_cast<int>(cameraError)
                       << cameraGuard->errorString();
            stopRtcBackgroundCamera(m_rtcVideoRoomId);
        }
    );

    m_rtcCamera->setCaptureMode(QCamera::CaptureVideo);
    m_rtcCamera->setViewfinder(m_rtcVideoSurface);
    m_rtcCamera->start();

    const QString switchError = m_rtcCamera->isAvailable()
        ? QString()
        : tr("The selected camera is unavailable");
    if (!switchError.isEmpty()) {
        stopRtcBackgroundCamera(roomId);
    } else {
        qInfo() << "RTC switched camera to:"
                << selected.description()
                << selected.deviceName()
                << "position:" << selected.position();
    }
    emit matrixRtcVideoActionFinished(roomId, switchError);
}


void StorageWorker::pushRtcVideoFrame(
    const QString &roomId,
    int width,
    int height,
    const QByteArray &i420,
    bool nativeCameraFrame,
    bool localCameraFrame
)
{
    if (!m_matrixClient || roomId.isEmpty())
        return;

    if (localCameraFrame)
        emit matrixRtcLocalVideoFrame(roomId, width, height, i420);

    const QByteArray roomIdBytes = roomId.toUtf8();
    char *error = nullptr;

    const int32_t result = astro_matrix_push_rtc_video_frame(
        m_matrixClient,
        roomIdBytes.constData(),
        static_cast<uint32_t>(width),
        static_cast<uint32_t>(height),
        reinterpret_cast<const uint8_t *>(i420.constData()),
        static_cast<uint64_t>(i420.size()),
        &error
    );

    static QAtomicInt loggedCameraSubmissionError{0};
    if (error) {
        if (loggedCameraSubmissionError.testAndSetOrdered(0, 1)) {
            qWarning() << "RTC video frame submission failed:"
                       << rustErrorToQString(error)
                       << "frame:" << width << "x" << height;
        }
        astro_string_free(error);
    } else if (result < 0 &&
               loggedCameraSubmissionError.testAndSetOrdered(0, 1)) {
        qWarning() << "RTC video frame submission failed"
                   << "frame:" << width << "x" << height;
    } else if (nativeCameraFrame) {
        static QAtomicInt nativeSuccessfulSubmissions{0};
        const int submitted =
            nativeSuccessfulSubmissions.fetchAndAddRelaxed(1) + 1;
        if (submitted <= 3 || submitted % 30 == 0) {
            qInfo() << "ASTRO_RTC_CAMERA: native LiveKit frame submission succeeded"
                    << "frames:" << submitted
                    << "size:" << width << "x" << height
                    << "i420Bytes:" << i420.size()
                    << "result:" << result
                    << "room:" << roomId;
        }
    }
}

#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
void StorageWorker::startRtcScreenShare(
    const QString &roomId,
    int width,
    int height,
    bool includeDeviceAudio
)
{
    qInfo() << "ASTRO_SCREEN_SHARE: worker request received"
            << "matrixClient:" << (m_matrixClient != nullptr)
            << "roomIdEmpty:" << roomId.isEmpty()
            << "size:" << width << "x" << height;
    if (!m_rtcScreenShareStopPendingRoomId.isEmpty()) {
        emit matrixRtcScreenShareActionFinished(
            roomId,
            tr("Screen-share teardown is still in progress")
        );
        return;
    }
    if (!m_matrixClient || roomId.isEmpty()) {
        emit matrixRtcScreenShareActionFinished(roomId,
            !m_matrixClient ? tr("No active Matrix session")
                            : tr("Room ID is empty"));
        return;
    }
    if (m_rtcScreenShareTimer) {
        emit matrixRtcScreenShareActionFinished(
            roomId, tr("Screen sharing is already running"));
        return;
    }
    if (m_rtcScreenShareHelper &&
        m_rtcScreenShareHelper->state() != QProcess::Running) {
        m_rtcScreenShareHelper->deleteLater();
        m_rtcScreenShareHelper = nullptr;
    }

    // Each accepted start owns a unique generation. Any delayed callbacks
    // from a previous attempt become harmless, even when the same room starts
    // another share before an old timeout would otherwise fire.
    const quint64 generation = ++m_rtcScreenShareGeneration;
    qInfo() << "ASTRO_SCREEN_SHARE: starting capture session"
            << "generation:" << generation
            << "room:" << roomId;
    // width/height are retained as a caller hint for API compatibility.
    // The actual capture and LiveKit dimensions are selected from Mir below.
    const QByteArray roomIdBytes = roomId.toUtf8();
    auto failStart = [this, &roomId](const QString &message) {
        stopRtcScreenShareCapture(roomId);
        beginRtcScreenShareUnpublish(roomId, message);
    };

    // Publish the LiveKit audio track before opening PulseAudio capture.
    // Starting capture first can deliver readyRead before the sender exists;
    // the first rejected frame then tears down capture for the whole share.

    // Start the isolated capture process. It alone connects to Mir and owns
    // the screencast; this worker only consumes its framed stdout stream.
    m_rtcScreenShareRoomId = roomId;
    m_rtcScreenShareLastFrame.clear();
    m_rtcScreenShareLastFrameSent.invalidate();
    m_rtcScreenShareStartPending = true;
    m_rtcScreenShareResumePending = false;
    m_rtcScreenShareHelperHeaderReady = false;
    m_rtcScreenShareHelperBuffer.clear();
    m_rtcScreenShareIncludeDeviceAudio = includeDeviceAudio;
    m_rtcScreenShareStopping = false;
    m_rtcScreenShareTimer = new QTimer(this); // active-session marker

    // Reuse the paused helper and its existing Mir screencast. Re-publish the
    // LiveKit track with the dimensions negotiated by the original helper.
    if (m_rtcScreenShareHelper &&
        m_rtcScreenShareHelper->state() == QProcess::Running) {
        const bool retainedDimensionsValid =
            m_rtcScreenShareWidth >= 2 && m_rtcScreenShareHeight >= 2;
        if (retainedDimensionsValid) {
            char *publishError = nullptr;
            const int32_t publishResult = astro_matrix_start_rtc_screenshare(
                m_matrixClient, roomIdBytes.constData(),
                static_cast<uint32_t>(m_rtcScreenShareWidth),
                static_cast<uint32_t>(m_rtcScreenShareHeight),
                includeDeviceAudio ? 1 : 0, &publishError);
            QString error;
            if (publishError) {
                error = rustErrorToQString(publishError);
                astro_string_free(publishError);
            }
            if (publishResult < 0) {
                if (error.isEmpty())
                    error = tr("Could not republish the LiveKit screen-share track");
                failStart(error);
                return;
            }
            if (includeDeviceAudio) {
                QString audioError;
                if (!startRtcScreenShareAudioCapture(roomId, &audioError)) {
                    failStart(audioError.isEmpty()
                        ? tr("Could not start device audio capture")
                        : audioError);
                    return;
                }
            }
            m_rtcScreenShareStartPending = false;
            m_rtcScreenShareResumePending = true;
        } else {
            // Recover from an earlier interrupted/malformed stream by letting
            // the fresh helper header provide dimensions and publish the track.
            qWarning() << "ASTRO_SCREEN_SHARE: retained dimensions unavailable; renegotiating from helper header";
        }

        // The helper emits a fresh header on resume. The parser will
        // resynchronise past any final bytes queued by the previous session.
        m_rtcScreenShareHelperHeaderReady = false;
        m_rtcScreenSharePerfWindow.start();
        m_rtcScreenSharePerfFrames = 0;
        m_rtcScreenSharePerfMapUs = 0;
        m_rtcScreenSharePerfCompareUs = 0;
        m_rtcScreenSharePerfCopyConvertUs = 0;
        m_rtcScreenSharePerfSubmitUs = 0;

        const qint64 commandBytes = m_rtcScreenShareHelper->write("resume\n", 7);
        if (commandBytes != 7) {
            failStart(tr("Could not resume the retained Mir capture helper"));
            return;
        }
        qInfo() << "ASTRO_SCREEN_SHARE: reused retained Mir helper"
                << "resolution:" << m_rtcScreenShareWidth << "x" << m_rtcScreenShareHeight
                << "room:" << roomId;
        QTimer::singleShot(5000, this, [this, roomId, generation]() {
            if (generation != m_rtcScreenShareGeneration ||
                (!m_rtcScreenShareStartPending &&
                 !m_rtcScreenShareResumePending) ||
                m_rtcScreenShareRoomId != roomId)
                return;
            qWarning() << "ASTRO_SCREEN_SHARE: retained helper resume timed out"
                       << "helperState:" << (m_rtcScreenShareHelper
                           ? static_cast<int>(m_rtcScreenShareHelper->state()) : -1)
                       << "bufferedBytes:" << m_rtcScreenShareHelperBuffer.size();
            stopRtcScreenShareCapture(roomId);
            beginRtcScreenShareUnpublish(
                roomId, tr("Retained Mir helper did not deliver a resumed frame within 5 seconds"));
        });
        return;
    }

    m_rtcScreenShareHelper = new QProcess(this);
    m_rtcScreenShareHelper->setProcessChannelMode(QProcess::SeparateChannels);
    // QProcess does not expose QIODevice::setReadBufferSize() in the
    // Qt version shipped by Ubuntu Touch. readyReadStandardOutput drains the
    // pipe into the frame parser, which discards stale complete frames and
    // retains only an incomplete tail when conversion is busy.
    connect(m_rtcScreenShareHelper, &QProcess::readyReadStandardOutput,
            this, &StorageWorker::captureRtcScreenShareFrame);
    connect(m_rtcScreenShareHelper, &QProcess::readyReadStandardError,
            this, [this]() {
        const QByteArray diagnostic = m_rtcScreenShareHelper
            ? m_rtcScreenShareHelper->readAllStandardError() : QByteArray();
        if (!diagnostic.isEmpty())
            qInfo().noquote() << "ASTRO_SCREEN_SHARE_HELPER:" << QString::fromLocal8Bit(diagnostic).trimmed();
    });
    connect(m_rtcScreenShareHelper, &QProcess::errorOccurred,
            this, [this, roomId](QProcess::ProcessError error) {
        qWarning() << "ASTRO_SCREEN_SHARE_HELPER: process error"
                   << error
                   << (m_rtcScreenShareHelper
                       ? m_rtcScreenShareHelper->errorString() : QString());
        if (error == QProcess::FailedToStart &&
            m_rtcScreenShareRoomId == roomId) {
            stopRtcScreenShareCapture(roomId);
            beginRtcScreenShareUnpublish(
                roomId, tr("Could not start the isolated Mir capture helper"));
        }
    });
    connect(m_rtcScreenShareHelper,
            QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
            this, [this, roomId](int exitCode, QProcess::ExitStatus status) {
        QProcess *finished = m_rtcScreenShareHelper;
        m_rtcScreenShareHelper = nullptr;
        if (finished)
            finished->deleteLater();
        qInfo() << "ASTRO_SCREEN_SHARE_HELPER: exited"
                << "code:" << exitCode << "status:" << status;
        if (m_rtcScreenShareStopping) {
            m_rtcScreenShareStopping = false;
            emit rtcScreenShareMirCleanupFinished();
            return;
        }
        if (m_rtcScreenShareRoomId == roomId) {
            stopRtcScreenShareCapture(roomId);
            beginRtcScreenShareUnpublish(
                roomId, tr("The isolated Mir screen-capture process exited"));
        }
    });
    QString helperPath = QStringLiteral(
        "/opt/click.ubuntu.com/astro.madabu/current/astro-screenshare-helper");
    if (!QFileInfo::exists(helperPath))
        helperPath = QCoreApplication::applicationDirPath() +
            QStringLiteral("/astro-screenshare-helper");
    qInfo() << "ASTRO_SCREEN_SHARE: launching isolated Mir helper" << helperPath;
    m_rtcScreenShareHelper->start(helperPath, QStringList());

    QTimer::singleShot(5000, this, [this, roomId, generation]() {
        if (generation != m_rtcScreenShareGeneration ||
            !m_rtcScreenShareStartPending ||
            m_rtcScreenShareRoomId != roomId)
            return;
        qWarning() << "ASTRO_SCREEN_SHARE: helper startup timed out";
        stopRtcScreenShareCapture(roomId);
        beginRtcScreenShareUnpublish(
            roomId, tr("Mir helper did not deliver a screen frame within 5 seconds"));
    });
    qInfo() << "ASTRO_SCREEN_SHARE: isolated Mir helper startup requested";
}

#else
void StorageWorker::startRtcScreenShare(
    const QString &roomId,
    int width,
    int height,
    bool includeDeviceAudio
)
{
    Q_UNUSED(width);
    Q_UNUSED(height);
    Q_UNUSED(includeDeviceAudio);
    emit matrixRtcScreenShareActionFinished(
        roomId,
        tr("Screen sharing is not available in this desktop build")
    );
}
#endif

void StorageWorker::captureRtcScreenShareFrame()
{
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    if (!m_rtcScreenShareHelper || m_rtcScreenShareRoomId.isEmpty())
        return;
    m_rtcScreenShareHelperBuffer.append(
        m_rtcScreenShareHelper->readAllStandardOutput());

    // The helper starts with a 12-byte big-endian header: magic, width, height.
    if (!m_rtcScreenShareHelperHeaderReady) {
        if (m_rtcScreenShareHelperBuffer.size() < 12)
            return;
        // A paused helper may still have the tail of an old frame queued
        // in the pipe. Search for the fresh ASCR header sent on resume instead
        // of interpreting those stale bytes as a frame length.
        static const char headerMagic[] = {'A', 'S', 'C', 'R'};
        const int headerOffset = m_rtcScreenShareHelperBuffer.indexOf(
            QByteArray(headerMagic, sizeof(headerMagic)));
        if (headerOffset < 0) {
            if (m_rtcScreenShareHelperBuffer.size() > 3)
                m_rtcScreenShareHelperBuffer.remove(
                    0, m_rtcScreenShareHelperBuffer.size() - 3);
            return;
        }
        if (headerOffset > 0)
            m_rtcScreenShareHelperBuffer.remove(0, headerOffset);
        if (m_rtcScreenShareHelperBuffer.size() < 12)
            return;
        const auto *header = reinterpret_cast<const uchar *>(
            m_rtcScreenShareHelperBuffer.constData());
        const quint32 magic = qFromBigEndian<quint32>(header);
        const quint32 width = qFromBigEndian<quint32>(header + 4);
        const quint32 height = qFromBigEndian<quint32>(header + 8);
        m_rtcScreenShareHelperBuffer.remove(0, 12);
        if (magic != 0x41534352 || width < 2 || height < 2 ||
            (width & 1) || (height & 1) ||
            quint64(width) * height * 4 > 16 * 1024 * 1024) {
            const QString roomId = m_rtcScreenShareRoomId;
            stopRtcScreenShareCapture(roomId);
            beginRtcScreenShareUnpublish(
                roomId, tr("The Mir helper returned an invalid frame format"));
            return;
        }

        m_rtcScreenShareWidth = static_cast<int>(width);
        m_rtcScreenShareHeight = static_cast<int>(height);
        if (m_rtcScreenShareStartPending) {
            const QByteArray roomBytes = m_rtcScreenShareRoomId.toUtf8();
            char *publishError = nullptr;
            const int32_t publishResult = astro_matrix_start_rtc_screenshare(
                m_matrixClient, roomBytes.constData(), width, height,
                m_rtcScreenShareIncludeDeviceAudio ? 1 : 0, &publishError);
            QString error;
            if (publishError) {
                error = rustErrorToQString(publishError);
                astro_string_free(publishError);
            }
            if (publishResult < 0) {
                if (error.isEmpty())
                    error = tr("Could not publish the LiveKit screen-share track");
                const QString roomId = m_rtcScreenShareRoomId;
                stopRtcScreenShareCapture(roomId);
                beginRtcScreenShareUnpublish(roomId, error);
                return;
            }
            if (m_rtcScreenShareIncludeDeviceAudio) {
                QString audioError;
                if (!startRtcScreenShareAudioCapture(
                        m_rtcScreenShareRoomId, &audioError)) {
                    const QString roomId = m_rtcScreenShareRoomId;
                    stopRtcScreenShareCapture(roomId);
                    beginRtcScreenShareUnpublish(
                        roomId,
                        audioError.isEmpty()
                            ? tr("Could not start device audio capture")
                            : audioError);
                    return;
                }
            }
        }
        m_rtcScreenShareHelperHeaderReady = true;
        m_rtcScreenSharePerfWindow.start();
        m_rtcScreenSharePerfFrames = 0;
        m_rtcScreenSharePerfMapUs = 0;
        m_rtcScreenSharePerfCompareUs = 0;
        m_rtcScreenSharePerfCopyConvertUs = 0;
        m_rtcScreenSharePerfSubmitUs = 0;
        qInfo() << "ASTRO_SCREEN_SHARE: helper connected"
                << "resolution:" << width << "x" << height;
    }

    const int width = m_rtcScreenShareWidth;
    const int height = m_rtcScreenShareHeight;
    const quint32 expectedBytes = static_cast<quint32>(width * height * 4);
    // Drain every complete frame currently available, but process only the
    // newest one. Replaying stale frames after a slow conversion adds latency
    // instead of helping; preserve an incomplete tail for the next read.
    int consumedBytes = 0;
    int newestFrameOffset = -1;
    while (m_rtcScreenShareHelperBuffer.size() - consumedBytes >= 4) {
        const uchar *lengthData = reinterpret_cast<const uchar *>(
            m_rtcScreenShareHelperBuffer.constData() + consumedBytes);
        const quint32 frameBytes = qFromBigEndian<quint32>(lengthData);
        if (frameBytes != expectedBytes) {
            const QString roomId = m_rtcScreenShareRoomId;
            stopRtcScreenShareCapture(roomId);
            beginRtcScreenShareUnpublish(
                roomId, tr("The Mir helper sent a malformed frame"));
            return;
        }
        const int completeFrameBytes = 4 + static_cast<int>(frameBytes);
        if (m_rtcScreenShareHelperBuffer.size() - consumedBytes < completeFrameBytes)
            break;
        newestFrameOffset = consumedBytes + 4;
        consumedBytes += completeFrameBytes;
    }

    if (newestFrameOffset < 0)
        return;

    // Do not copy a frame that cannot be converted yet. Keep only the
    // incomplete tail in the parser buffer, then transfer ownership of the
    // completed-frame storage directly to the conversion task.
    if (!m_rtcScreenShareConversionPending.testAndSetOrdered(0, 1)) {
        m_rtcScreenShareHelperBuffer.remove(0, consumedBytes);
        return;
    }

    QByteArray trailingBytes;
    if (consumedBytes < m_rtcScreenShareHelperBuffer.size()) {
        trailingBytes = m_rtcScreenShareHelperBuffer.mid(consumedBytes);
    }
    auto rgbaBuffer = std::make_shared<QByteArray>();
    rgbaBuffer->swap(m_rtcScreenShareHelperBuffer);
    m_rtcScreenShareHelperBuffer = std::move(trailingBytes);

    const QString roomId = m_rtcScreenShareRoomId;
    const quint64 generation = m_rtcScreenShareGeneration;
    const qsizetype rgbaFrameOffset = newestFrameOffset;
    StorageWorker *worker = this;
    QRunnable *task = QRunnable::create(
        [worker, roomId, generation, width, height, rgbaBuffer, rgbaFrameOffset]() {
            auto frameOwner = std::make_shared<ScreenShareI420FrameOwner>();
            uint8_t *planeY = nullptr, *planeU = nullptr, *planeV = nullptr;
            uint32_t strideY = 0, strideU = 0, strideV = 0;
            char *frameError = nullptr;
            const int32_t createResult =
                astro_matrix_create_rtc_screenshare_frame(
                    static_cast<uint32_t>(width),
                    static_cast<uint32_t>(height),
                    &frameOwner->frame, &planeY, &strideY,
                    &planeU, &strideU, &planeV, &strideV,
                    &frameError);
            QString allocationFailure;
            if (frameError) {
                allocationFailure = rustErrorToQString(frameError);
                astro_string_free(frameError);
            } else if (createResult < 0 || !frameOwner->frame ||
                       !planeY || !planeU || !planeV ||
                       strideY < static_cast<uint32_t>(width) ||
                       strideU < static_cast<uint32_t>(width / 2) ||
                       strideV < static_cast<uint32_t>(width / 2)) {
                allocationFailure = tr("Could not allocate a LiveKit I420 screen frame");
            }

            const bool converted = allocationFailure.isEmpty() &&
                mirRgbaFrameToI420(
                    reinterpret_cast<const uchar *>(
                        rgbaBuffer->constData() + rgbaFrameOffset),
                    width * 4, width, height,
                    planeY, static_cast<int>(strideY),
                    planeU, static_cast<int>(strideU),
                    planeV, static_cast<int>(strideV));

            const bool queued = QMetaObject::invokeMethod(
                worker,
                [worker, roomId, generation, frameOwner, converted, allocationFailure]() {
                    auto releasePending = [worker]() {
                        worker->m_rtcScreenShareConversionPending.storeRelease(0);
                    };
                    if (generation != worker->m_rtcScreenShareGeneration ||
                        worker->m_rtcScreenShareRoomId != roomId ||
                        !worker->m_matrixClient) {
                        releasePending();
                        return;
                    }
                    auto failFrame = [worker, roomId, &releasePending](
                        const QString &message) {
                        worker->stopRtcScreenShareCapture(roomId);
                        worker->beginRtcScreenShareUnpublish(roomId, message);
                        releasePending();
                    };
                    if (!allocationFailure.isEmpty()) {
                        failFrame(allocationFailure);
                        return;
                    }
                    if (!converted) {
                        failFrame(tr("Could not convert the Mir frame to I420"));
                        return;
                    }

                    const QByteArray roomBytes = roomId.toUtf8();
                    char *submitError = nullptr;
                    AstroRtcI420Frame *submittedFrame = frameOwner->frame;
                    frameOwner->frame = nullptr; // submit consumes the frame on success and failure
                    const int32_t pushResult =
                        astro_matrix_submit_rtc_screenshare_frame(
                            worker->m_matrixClient, roomBytes.constData(),
                            submittedFrame, &submitError);
                    QString failure;
                    if (submitError) {
                        failure = rustErrorToQString(submitError);
                        astro_string_free(submitError);
                    } else if (pushResult < 0) {
                        failure = tr("LiveKit rejected the screen-share frame");
                    }
                    if (!failure.isEmpty()) {
                        failFrame(failure);
                        return;
                    }
                    ++worker->m_rtcScreenSharePerfFrames;
                    worker->m_rtcScreenShareLastFrameSent.restart();
                    if (worker->m_rtcScreenShareStartPending ||
                        worker->m_rtcScreenShareResumePending) {
                        worker->m_rtcScreenShareStartPending = false;
                        worker->m_rtcScreenShareResumePending = false;
                        emit worker->matrixRtcScreenShareActionFinished(
                            roomId, QString());
                    }
                    releasePending();
                },
                Qt::QueuedConnection);
            if (!queued)
                worker->m_rtcScreenShareConversionPending.storeRelease(0);
        });
    if (!task) {
        m_rtcScreenShareConversionPending.storeRelease(0);
        return;
    }
    m_rtcScreenShareConversionPool.start(task);
#endif
}

#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
void StorageWorker::stopRtcScreenShare(const QString &roomId)
{
    qInfo() << "ASTRO_SCREEN_SHARE_STOP: worker received request"
            << "thread:" << quintptr(QThread::currentThreadId())
            << "captureActive:" << (m_rtcScreenShareTimer != nullptr)
            << "helperActive:" << (m_rtcScreenShareHelper != nullptr);

    if (!m_rtcScreenShareStopPendingRoomId.isEmpty()) {
        if (m_rtcScreenShareStopPendingRoomId == roomId)
            return;
        emit matrixRtcScreenShareActionFinished(
            roomId,
            tr("Another screen-share teardown is already running")
        );
        return;
    }

    if (m_rtcScreenShareTimer && m_rtcScreenShareRoomId != roomId) {
        emit matrixRtcScreenShareActionFinished(
            roomId,
            tr("Screen sharing is active in another room")
        );
        return;
    }

    if (!m_matrixClient || roomId.isEmpty()) {
        emit matrixRtcScreenShareActionFinished(
            roomId,
            !m_matrixClient ? tr("No active Matrix session")
                            : tr("Room ID is empty")
        );
        return;
    }

    // Invalidate queued capture/timeout callbacks before stopping producers.
    ++m_rtcScreenShareGeneration;
    qInfo() << "ASTRO_SCREEN_SHARE_STOP: invalidated capture generation"
            << "generation:" << m_rtcScreenShareGeneration;

    // Stop frame/audio producers first. Record each synchronous stage so a
    // device-side stall can be attributed to audio shutdown, timer shutdown,
    // or the later LiveKit FFI request.
    QElapsedTimer stopStageTimer;
    stopStageTimer.start();
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    if (m_rtcScreenShareAudioTimer) {
        qInfo() << "ASTRO_SCREEN_SHARE_STOP: stopping selective audio timer";
        m_rtcScreenShareAudioTimer->stop();
        m_rtcScreenShareAudioTimer->deleteLater();
        m_rtcScreenShareAudioTimer = nullptr;
    }
    if (m_rtcScreenShareAudioCapture) {
        m_rtcScreenShareAudioCapture->stop();
        m_rtcScreenShareAudioCapture.reset();
        qInfo() << "ASTRO_SCREEN_SHARE_STOP: selective PulseAudio capture stopped"
                << "elapsedMs:" << stopStageTimer.restart();
    }
#endif
    m_rtcScreenShareAudioBuffer.clear();
    m_rtcScreenShareAudioRoomId.clear();

    if (m_rtcScreenShareTimer) {
        qInfo() << "ASTRO_SCREEN_SHARE_STOP: stopping capture timer";
        m_rtcScreenShareTimer->stop();
        qInfo() << "ASTRO_SCREEN_SHARE_STOP: capture timer stopped"
                << "elapsedMs:" << stopStageTimer.restart();
        m_rtcScreenShareTimer->deleteLater();
        m_rtcScreenShareTimer = nullptr;
    }

    // Stop capture now; Mir resource release is deferred until Astro backgrounds.
    qInfo() << "ASTRO_SCREEN_SHARE_STOP: stopping capture; Mir cleanup may be deferred"
            << "room:" << roomId;
    releaseRtcScreenShareMirConnection(roomId);
    m_rtcScreenShareRoomId.clear();
    // Keep the negotiated dimensions with the retained Mir helper so a later
    // share can republish without creating or releasing another Mir session.
    m_rtcScreenShareLastFrame.clear();
    m_rtcScreenShareLastFrameSent.invalidate();
    m_rtcScreenShareStartPending = false;

    // LiveKit unpublish proceeds independently of Mir cleanup.
    beginRtcScreenShareUnpublish(roomId, QString());
}

#else
void StorageWorker::stopRtcScreenShare(const QString &roomId)
{
    emit matrixRtcScreenShareActionFinished(
        roomId,
        tr("Screen sharing is not available in this desktop build")
    );
}
#endif



void StorageWorker::beginRtcScreenShareUnpublish(
    const QString &roomId,
    const QString &completionError
)
{
    if (roomId.isEmpty()) {
        emit matrixRtcScreenShareActionFinished(
            roomId, tr("Room ID is empty")
        );
        return;
    }

    if (!m_rtcScreenShareStopPendingRoomId.isEmpty()) {
        if (m_rtcScreenShareStopPendingRoomId == roomId) {
            qInfo() << "ASTRO_SCREEN_SHARE_STOP: duplicate unpublish ignored"
                    << "room:" << roomId;
            return;
        }
        emit matrixRtcScreenShareActionFinished(
            roomId,
            tr("Another screen-share teardown is already running")
        );
        return;
    }

    m_rtcScreenShareStopPendingRoomId = roomId;
    m_rtcScreenShareStopCompletionError = completionError;
    m_rtcScreenShareUnpublishStarted = true;
    m_rtcScreenShareUnpublishFinished = false;

    if (!m_matrixClient) {
        if (m_rtcScreenShareStopCompletionError.isEmpty())
            m_rtcScreenShareStopCompletionError =
                tr("No active Matrix session");
        m_rtcScreenShareUnpublishFinished = true;
        pollRtcScreenShareStop();
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    char *error = nullptr;
    QElapsedTimer unpublishRequestTimer;
    unpublishRequestTimer.start();
    qInfo() << "ASTRO_SCREEN_SHARE_STOP: requesting LiveKit unpublish"
            << "room:" << roomId;
    const int32_t result = astro_matrix_stop_rtc_screenshare(
        m_matrixClient, roomIdBytes.constData(), &error
    );
    qInfo() << "ASTRO_SCREEN_SHARE_STOP: LiveKit unpublish request returned"
            << "result:" << result
            << "elapsedMs:" << unpublishRequestTimer.elapsed();

    if (error) {
        const QString ffiError = rustErrorToQString(error);
        astro_string_free(error);
        if (!ffiError.isEmpty()) {
            if (!m_rtcScreenShareStopCompletionError.isEmpty())
                m_rtcScreenShareStopCompletionError += QStringLiteral("; ");
            m_rtcScreenShareStopCompletionError += ffiError;
        }
    }

    if (result <= 0) {
        if (result < 0 && m_rtcScreenShareStopCompletionError.isEmpty())
            m_rtcScreenShareStopCompletionError =
                tr("Could not start LiveKit screen-share teardown");
        m_rtcScreenShareUnpublishFinished = true;
        pollRtcScreenShareStop();
        return;
    }

    if (m_rtcScreenShareStopPollTimer)
        m_rtcScreenShareStopPollTimer->start();
    qInfo() << "ASTRO_SCREEN_SHARE_STOP: LiveKit unpublish running asynchronously"
            << "room:" << roomId;
}


void StorageWorker::pollRtcScreenShareStop()
{
    // LiveKit unpublish and Mir resource release are independent
    // asynchronous stages; the Mir completion flag is checked before a new
    // capture can reuse its handles.
    if (m_rtcScreenShareStopPendingRoomId.isEmpty()) {
        if (m_rtcScreenShareStopPollTimer)
            m_rtcScreenShareStopPollTimer->stop();
        return;
    }

    const QString roomId = m_rtcScreenShareStopPendingRoomId;
    if (!m_rtcScreenShareUnpublishFinished) {
        if (!m_matrixClient) {
            if (!m_rtcScreenShareStopCompletionError.isEmpty())
                m_rtcScreenShareStopCompletionError += QStringLiteral("; ");
            m_rtcScreenShareStopCompletionError +=
                tr("Matrix session closed during screen-share teardown");
            m_rtcScreenShareUnpublishFinished = true;
        } else {
            const QByteArray roomIdBytes = roomId.toUtf8();
            char *error = nullptr;
            const int32_t result = astro_matrix_poll_rtc_screenshare_stop(
                m_matrixClient, roomIdBytes.constData(), &error
            );

            if (error) {
                const QString ffiError = rustErrorToQString(error);
                astro_string_free(error);
                if (!ffiError.isEmpty()) {
                    if (!m_rtcScreenShareStopCompletionError.isEmpty())
                        m_rtcScreenShareStopCompletionError += QStringLiteral("; ");
                    m_rtcScreenShareStopCompletionError += ffiError;
                }
            }

            if (result > 0)
                return;

            if (result < 0 &&
                m_rtcScreenShareStopCompletionError.isEmpty()) {
                m_rtcScreenShareStopCompletionError =
                    tr("Could not finish LiveKit screen-share teardown");
            }
            m_rtcScreenShareUnpublishFinished = true;
            qInfo() << "ASTRO_SCREEN_SHARE_STOP: LiveKit unpublish completed"
                    << "result:" << result
                    << "error:" << m_rtcScreenShareStopCompletionError;
        }
    }

    if (!m_rtcScreenShareUnpublishFinished) {
        return;
    }

    const QString completionError = m_rtcScreenShareStopCompletionError;
    m_rtcScreenShareStopPendingRoomId.clear();
    m_rtcScreenShareStopCompletionError.clear();
    m_rtcScreenShareUnpublishStarted = false;
    m_rtcScreenShareUnpublishFinished = false;

    qInfo() << "ASTRO_SCREEN_SHARE_STOP: full teardown completed"
            << "room:" << roomId
            << "error:" << completionError;
    emit matrixRtcScreenShareActionFinished(roomId, completionError);

    if (m_rtcScreenShareStopPollTimer)
        m_rtcScreenShareStopPollTimer->stop();
}

bool StorageWorker::startRtcScreenShareAudioCapture(
    const QString &roomId,
    QString *error
)
{
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    m_rtcScreenShareAudioCapture.reset(new PulseAudioScreenShareCapture);
    if (!m_rtcScreenShareAudioCapture->start(error)) {
        m_rtcScreenShareAudioCapture.reset();
        return false;
    }

    m_rtcScreenShareAudioRoomId = roomId;
    m_rtcScreenShareAudioBuffer.clear();
    m_rtcScreenShareAudioDiagnosticBytes = 0;
    m_rtcScreenShareAudioDiagnosticFrames = 0;
    m_rtcScreenShareAudioDiagnosticSquares = 0.0L;
    m_rtcScreenShareAudioDiagnosticSamples = 0;
    m_rtcScreenShareAudioDiagnosticsTimer.start();

    m_rtcScreenShareAudioTimer = new QTimer(this);
    // Application audio is packetized into 10 ms PCM frames. Avoid the
    // coalescing permitted by Qt's default coarse timer under light load.
    m_rtcScreenShareAudioTimer->setTimerType(Qt::PreciseTimer);
    m_rtcScreenShareAudioTimer->setInterval(10);
    connect(m_rtcScreenShareAudioTimer, &QTimer::timeout,
            this, &StorageWorker::captureRtcScreenShareAudio);
    m_rtcScreenShareAudioTimer->start();

    qInfo() << "ASTRO_SCREEN_SHARE_AUDIO: selective PulseAudio capture started"
            << "monitoredStreams:" << m_rtcScreenShareAudioCapture->monitoredStreamCount()
            << "format: 48 kHz stereo S16LE";
    return true;
#else
    if (error) *error = tr("Selective PulseAudio screen-share capture is available only on Ubuntu Touch");
    return false;
#endif
}


void StorageWorker::captureRtcScreenShareAudio()
{
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    if (!m_rtcScreenShareAudioCapture || !m_matrixClient || m_rtcScreenShareAudioRoomId.isEmpty())
        return;

    const QByteArray incoming = m_rtcScreenShareAudioCapture->takeFrame();
    if (incoming.isEmpty())
        return;

    m_rtcScreenShareAudioDiagnosticBytes += static_cast<quint64>(incoming.size());
    m_rtcScreenShareAudioBuffer.append(incoming);

    // PulseAudio converts each monitored application stream to 48 kHz stereo S16LE.
    constexpr int outputSampleCount = 960;
    constexpr int frameBytes = outputSampleCount * int(sizeof(qint16));
    while (m_rtcScreenShareAudioBuffer.size() >= frameBytes) {
        QVector<qint16> samples(outputSampleCount);
        std::memcpy(samples.data(), m_rtcScreenShareAudioBuffer.constData(),
                    static_cast<size_t>(frameBytes));
        m_rtcScreenShareAudioBuffer.remove(0, frameBytes);

        const qreal gain = m_rtcScreenShareAudioGain;
        if (!qFuzzyCompare(gain, 1.0)) {
            for (qint16 &sample : samples) {
                const qreal amplified = std::round(static_cast<qreal>(sample) * gain);
                sample = static_cast<qint16>(qBound<qreal>(-32768.0, amplified, 32767.0));
            }
        }

        long double frameSquares = 0.0L;
        for (int i = 0; i < outputSampleCount; ++i) {
            const long double sample = samples[i];
            frameSquares += sample * sample;
        }
        m_rtcScreenShareAudioDiagnosticSquares += frameSquares;
        m_rtcScreenShareAudioDiagnosticSamples += outputSampleCount;

        // Estimate the age of this 10 ms frame from PCM still queued in
        // our accumulator. PulseAudio supplies 48 kHz stereo S16LE, or
        // 192,000 bytes per second. Include this frame as it is the oldest
        // audio currently being submitted; later buffered frames follow it.
        constexpr qint64 screenShareAudioBytesPerSecond = 48000LL * 2 * sizeof(qint16);
        const qint64 queuedAudioBytes =
            static_cast<qint64>(m_rtcScreenShareAudioBuffer.size()) + frameBytes;
        const int captureDelayMs = qBound(
            0,
            static_cast<int>(std::llround(
                static_cast<double>(queuedAudioBytes) * 1000.0 /
                static_cast<double>(screenShareAudioBytesPerSecond)
            )),
            500
        );

        const QByteArray roomBytes = m_rtcScreenShareAudioRoomId.toUtf8();
        char *error = nullptr;
        const int32_t result = astro_matrix_push_rtc_screenshare_audio_frame(
            m_matrixClient, roomBytes.constData(),
            reinterpret_cast<const int16_t *>(samples.constData()),
            static_cast<uint64_t>(samples.size()), captureDelayMs, &error
        );
        if (error || result < 0) {
            const QString message = error ? rustErrorToQString(error)
                : tr("LiveKit rejected a screen-share audio frame");
            if (error) astro_string_free(error);
            qWarning() << "ASTRO_SCREEN_SHARE_AUDIO: capture stopped:" << message;
            if (m_rtcScreenShareAudioTimer) {
                m_rtcScreenShareAudioTimer->stop();
                m_rtcScreenShareAudioTimer->deleteLater();
                m_rtcScreenShareAudioTimer = nullptr;
            }
            m_rtcScreenShareAudioCapture.reset();
            m_rtcScreenShareAudioBuffer.clear();
            m_rtcScreenShareAudioRoomId.clear();
            return;
        }
        ++m_rtcScreenShareAudioDiagnosticFrames;
    }

    if (m_rtcScreenShareAudioDiagnosticsTimer.isValid() && m_rtcScreenShareAudioDiagnosticsTimer.elapsed() >= 1000) {
        const double rms = m_rtcScreenShareAudioDiagnosticSamples > 0
            ? std::sqrt(static_cast<double>(m_rtcScreenShareAudioDiagnosticSquares / m_rtcScreenShareAudioDiagnosticSamples))
            : 0.0;
        qInfo() << "ASTRO_SCREEN_SHARE_AUDIO: selective capture stats"
                << "inputBytes:" << m_rtcScreenShareAudioDiagnosticBytes
                << "submittedFrames:" << m_rtcScreenShareAudioDiagnosticFrames
                << "rms:" << rms
                << "bufferedBytes:" << m_rtcScreenShareAudioBuffer.size()
                << "monitoredStreams:" << m_rtcScreenShareAudioCapture->monitoredStreamCount();
        m_rtcScreenShareAudioDiagnosticBytes = 0;
        m_rtcScreenShareAudioDiagnosticFrames = 0;
        m_rtcScreenShareAudioDiagnosticSquares = 0.0L;
        m_rtcScreenShareAudioDiagnosticSamples = 0;
        m_rtcScreenShareAudioDiagnosticsTimer.restart();
    }
#endif
}

void StorageWorker::setApplicationActive(bool active)
{
    if (m_applicationActive == active)
        return;
    m_applicationActive = active;
    qInfo() << "ASTRO_SCREEN_SHARE_STOP: application active state changed"
            << "active:" << active;
    if (!m_rtcScreenShareDeferredReleaseTimer ||
        m_rtcScreenShareDeferredReleaseRoomId.isEmpty())
        return;
    m_rtcScreenShareDeferredReleaseTimer->stop();
    if (!active) {
        // Wait for Lomiri's background transition to finish before releasing
        // Mir's screencast and connection handles.
        m_rtcScreenShareDeferredReleaseTimer->start(5000);
        qInfo() << "ASTRO_SCREEN_SHARE_STOP: Mir cleanup scheduled in 5 seconds";
    }
}

void StorageWorker::releaseRtcScreenShareMirConnection(
    const QString &roomId, bool force)
{
    Q_UNUSED(roomId);
    Q_UNUSED(force);
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    if (m_rtcScreenShareDeferredReleaseTimer)
        m_rtcScreenShareDeferredReleaseTimer->stop();
    m_rtcScreenShareDeferredReleaseRoomId.clear();
    m_rtcScreenShareHelperBuffer.clear();
    m_rtcScreenShareHelperHeaderReady = false;

    if (!m_rtcScreenShareHelper) {
        m_rtcScreenShareStopping = false;
        emit rtcScreenShareMirCleanupFinished();
        return;
    }
    if (m_rtcScreenShareHelper->state() == QProcess::NotRunning) {
        QProcess *finished = m_rtcScreenShareHelper;
        m_rtcScreenShareHelper = nullptr;
        finished->deleteLater();
        m_rtcScreenShareStopping = false;
        emit rtcScreenShareMirCleanupFinished();
        return;
    }

    if (force) {
        // This path is reserved for final application/worker teardown. Unlike
        // normal Stop, it is safe to let the helper release its Mir handles.
        // Disconnect callbacks before the blocking wait so they cannot mutate
        // the worker's helper pointer while this shutdown path is in progress.
        QProcess *helper = m_rtcScreenShareHelper;
        m_rtcScreenShareStopping = true;
        QObject::disconnect(helper, nullptr, this, nullptr);
        qInfo() << "ASTRO_SCREEN_SHARE_STOP: final helper shutdown requested";

        const qint64 commandBytes = helper->write("stop\n", 5);
        helper->closeWriteChannel();
        if (commandBytes != 5) {
            qWarning() << "ASTRO_SCREEN_SHARE_STOP: could not queue helper stop command"
                       << "writtenBytes:" << commandBytes;
        }

        // Wait for the helper's event loop to process "stop", then for its
        // explicit Mir release calls to complete before destroying QProcess.
        if (commandBytes == 5 && helper->waitForFinished(5000)) {
            qInfo() << "ASTRO_SCREEN_SHARE_STOP: helper exited gracefully; Mir cleanup completed"
                    << "exitCode:" << helper->exitCode()
                    << "exitStatus:" << helper->exitStatus();
        } else {
            qWarning() << "ASTRO_SCREEN_SHARE_STOP: graceful helper shutdown timed out or failed; forcing termination";
            helper->kill();
            if (!helper->waitForFinished(1500)) {
                qCritical() << "ASTRO_SCREEN_SHARE_STOP: helper did not confirm termination";
            } else {
                qWarning() << "ASTRO_SCREEN_SHARE_STOP: helper was force-terminated; OS will reclaim its Mir resources";
            }
        }

        m_rtcScreenShareHelper = nullptr;
        m_rtcScreenShareStopping = false;
        delete helper;
        emit rtcScreenShareMirCleanupFinished();
        return;
    }

    // Normal Stop: halt capture and LiveKit publication, but keep Mir's
    // screencast/connection alive. Prior device tests showed releasing these
    // handles during the foreground transition can stop QtUbuntu rendering.
    qInfo() << "ASTRO_SCREEN_SHARE_STOP: pausing helper capture; retaining Mir handles";
    const qint64 commandBytes = m_rtcScreenShareHelper->write("pause\n", 6);
    if (commandBytes != 6) {
        qWarning() << "ASTRO_SCREEN_SHARE_STOP: could not pause helper capture"
                   << "writtenBytes:" << commandBytes;
        return;
    }
    m_rtcScreenShareStopping = false;
    emit rtcScreenShareMirCleanupFinished();
#endif
}

void StorageWorker::stopRtcScreenShareCapture(const QString &releaseRoomId, bool forceMirRelease)
{
    // Also invalidate the startup timeout and any already-queued frame tick.
    ++m_rtcScreenShareGeneration;
    qInfo() << "ASTRO_SCREEN_SHARE_STOP: invalidated capture generation"
            << "generation:" << m_rtcScreenShareGeneration;

#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    if (m_rtcScreenShareAudioTimer) {
        m_rtcScreenShareAudioTimer->stop();
        m_rtcScreenShareAudioTimer->deleteLater();
        m_rtcScreenShareAudioTimer = nullptr;
    }
    m_rtcScreenShareAudioCapture.reset();
#endif
    m_rtcScreenShareAudioBuffer.clear();
    m_rtcScreenShareAudioRoomId.clear();

    if (m_rtcScreenShareTimer) {
        m_rtcScreenShareTimer->stop();
        m_rtcScreenShareTimer->deleteLater();
        m_rtcScreenShareTimer = nullptr;
        qInfo() << "ASTRO_SCREEN_SHARE_STOP: capture timer stopped";
    }
    const QString roomId = !releaseRoomId.isEmpty()
        ? releaseRoomId : m_rtcScreenShareRoomId;
    releaseRtcScreenShareMirConnection(roomId, forceMirRelease);
    m_rtcScreenShareRoomId.clear();
    m_rtcScreenShareWidth = 0;
    m_rtcScreenShareHeight = 0;
    m_rtcScreenShareLastFrame.clear();
    m_rtcScreenShareLastFrameSent.invalidate();
    m_rtcScreenShareStartPending = false;
    m_rtcScreenShareResumePending = false;
}


void StorageWorker::stopRtcAudio(const QString &roomId)
{
    // Ending the call supersedes any queued camera start or device switch.
    m_rtcStartVideoAfterBackgroundUnload = false;
    m_rtcStartVideoAfterBackgroundUnloadRoomId.clear();
    m_rtcStartVideoAfterBackgroundUnloadWidth = 0;
    m_rtcStartVideoAfterBackgroundUnloadHeight = 0;
    m_rtcSwitchCameraAfterBackgroundUnload = false;
    m_rtcSwitchCameraAfterBackgroundUnloadRoomId.clear();
    m_rtcSwitchCameraAfterBackgroundUnloadDeviceId.clear();

    // A call can be ended while the background QCamera is still unloading
    // after the app returns to the foreground. Defer the audio teardown until
    // QCamera reports UnloadedStatus, just as we do for video teardown.
    if (m_rtcCamera &&
        (roomId.isEmpty() || roomId == m_rtcVideoRoomId)) {
        m_rtcStopAudioAfterBackgroundUnload = true;
        m_rtcStopAudioAfterBackgroundUnloadRoomId = roomId;
        stopRtcBackgroundCamera(roomId);
        return;
    }

    if (m_rtcMicrophoneInput && m_rtcMicrophoneRoomId == roomId) {
        m_rtcMicrophoneInput->stop();
        m_rtcMicrophoneInput->deleteLater();
        m_rtcMicrophoneInput = nullptr;
    }
    m_rtcMicrophoneDevice = nullptr;
    m_rtcMicrophoneBuffer.clear();
    m_rtcMicrophoneRoomId.clear();
    m_rtcLastCaptureDelayMs = 0;

    if ((m_rtcScreenShareTimer &&
         m_rtcScreenShareRoomId == roomId) ||
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
        (m_rtcScreenShareAudioCapture &&
         m_rtcScreenShareAudioRoomId == roomId)
#else
        false
#endif
        ) {
        stopRtcScreenShareCapture();
    }
    stopRtcCamera();
    if (!m_matrixClient || roomId.isEmpty()) {
        emit matrixRtcAudioActionFinished(
            roomId,
            !m_matrixClient
                ? tr("No active Matrix session")
                : tr("Room ID is empty")
        );
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    char *error = nullptr;
    const int32_t result = astro_matrix_stop_rtc_audio(
        m_matrixClient, roomIdBytes.constData(), &error
    );

    QString errorMessage;
    if (error) {
        errorMessage = rustErrorToQString(error);
        astro_string_free(error);
    }
    if (result < 0 && errorMessage.isEmpty())
        errorMessage = tr("Could not stop LiveKit audio");

    if (result >= 0 && errorMessage.isEmpty()) {
        if (m_rtcAudioRoomId == roomId)
            m_rtcAudioRoomId.clear();
        // No remote media queues remain active after the LiveKit audio
        // session ends. Stop both pollers rather than waking the worker while
        // Astro is idle. Deferred camera teardown reaches this point only
        // after the camera has finished unloading.
        if (m_rtcAudioPollTimer)
            m_rtcAudioPollTimer->stop();
        if (m_rtcVideoPollTimer)
            m_rtcVideoPollTimer->stop();

        // Drop buffered samples from the call that just ended so they cannot
        // leak into the next call's playback.
        m_rtcRemoteAudioPending.clear();
        m_rtcRemoteAudioReferencePending.clear();
        m_rtcEchoReferenceFramesSubmitted = 0;
        m_rtcLateEchoReferenceFrames = 0;
        m_rtcMicrophoneFramesProcessed = 0;
        m_rtcLastRenderDelayMs = 0;
        m_rtcLastCaptureDelayMs = 0;
        m_rtcEchoReferenceDiagnosticsTimer.invalidate();
        m_rtcEchoCancellationEnabled = true;
        m_rtcAutomaticMicrophoneGainEnabled = false;
        if (m_rtcRemoteAudioOutput)
            m_rtcRemoteAudioOutput->reset();

        const QJsonObject disconnectedEvent{
            { QStringLiteral("room_id"), roomId },
            { QStringLiteral("type"), QStringLiteral("disconnected") }
        };
        const QJsonObject payload{
            { QStringLiteral("events"), QJsonArray{disconnectedEvent} }
        };
        emit matrixRtcAudioEventsUpdated(
            QString::fromUtf8(
                QJsonDocument(payload).toJson(QJsonDocument::Compact)
            )
        );
    }

    emit matrixRtcAudioActionFinished(roomId, errorMessage);
}


void StorageWorker::setRtcMicrophoneDevice(const QString &deviceName)
{
    m_rtcMicrophoneDeviceName = deviceName.trimmed();
    qInfo() << "ASTRO_MICROPHONE_DEVICE: selected input"
            << (m_rtcMicrophoneDeviceName.isEmpty() ? QStringLiteral("system default") : m_rtcMicrophoneDeviceName);
}


void StorageWorker::setRtcMicrophoneGain(qreal gain)
{
    if (!std::isfinite(gain)) return;
    m_rtcMicrophoneGain = qBound<qreal>(0.0, gain, 1.5);
    qInfo() << "ASTRO_MICROPHONE: input gain updated" << m_rtcMicrophoneGain;
}

void StorageWorker::setRtcScreenShareAudioGain(qreal gain)
{
    if (!std::isfinite(gain))
        return;
    m_rtcScreenShareAudioGain = qBound<qreal>(0.0, gain, 3.0);
    qInfo() << "ASTRO_SCREEN_SHARE_AUDIO: outgoing gain updated"
            << m_rtcScreenShareAudioGain;
}


void StorageWorker::captureRtcMicrophoneAudio()
{
    if (!m_rtcMicrophoneDevice || !m_matrixClient || m_rtcMicrophoneRoomId.isEmpty()) return;
    m_rtcMicrophoneBuffer.append(m_rtcMicrophoneDevice->readAll());
    const int samplesPerChannel = m_rtcMicrophoneSampleRate / 100;
    const int sampleCount = samplesPerChannel * m_rtcMicrophoneChannels;
    const int frameBytes = sampleCount * static_cast<int>(sizeof(qint16));
    const qint64 microphoneBytesPerSecond =
        static_cast<qint64>(m_rtcMicrophoneSampleRate) *
        m_rtcMicrophoneChannels * static_cast<int>(sizeof(qint16));
    while (m_rtcMicrophoneBuffer.size() >= frameBytes) {
        QElapsedTimer frameProcessingTimer;
        frameProcessingTimer.start();
        QVector<qint16> samples(sampleCount);
        std::memcpy(samples.data(), m_rtcMicrophoneBuffer.constData(), static_cast<size_t>(frameBytes));
        m_rtcMicrophoneBuffer.remove(0, frameBytes);

        const qreal gain = m_rtcAutomaticMicrophoneGainEnabled ? 1.0 : m_rtcMicrophoneGain;
        if (gain <= 0.0) samples.fill(0);
        else if (!qFuzzyCompare(gain, 1.0)) {
            for (qint16 &sample : samples) {
                const qreal amplified = std::round(static_cast<qreal>(sample) * gain);
                sample = static_cast<qint16>(qBound<qreal>(-32768.0, amplified, 32767.0));
            }
        }
        // Estimate the age of the first sample of this 10 ms frame at the
        // point it enters the Rust/APM path. Include later frames still queued in our
        // accumulator and bytes waiting in Qt's input device. The Rust side
        // adds its own resampling/dispatch time before calling ProcessStream.
        const qint64 deviceQueuedBytes = m_rtcMicrophoneDevice
            ? qMax<qint64>(0, m_rtcMicrophoneDevice->bytesAvailable())
            : 0;
        const qint64 captureAgeBytes =
            static_cast<qint64>(m_rtcMicrophoneBuffer.size()) +
            deviceQueuedBytes + frameBytes;
        const int captureQueueDelayMs = microphoneBytesPerSecond > 0
            ? static_cast<int>(std::llround(
                static_cast<double>(captureAgeBytes) * 1000.0 /
                static_cast<double>(microphoneBytesPerSecond)
            ))
            : 0;
        const int captureDelayMs = qBound(
            0, captureQueueDelayMs +
                static_cast<int>(frameProcessingTimer.elapsed()), 500
        );
        m_rtcLastCaptureDelayMs = captureDelayMs;

        const QByteArray roomBytes = m_rtcMicrophoneRoomId.toUtf8();
        char *error = nullptr;
        const int32_t result = astro_matrix_push_rtc_microphone_audio_frame(
            m_matrixClient, roomBytes.constData(),
            reinterpret_cast<const int16_t *>(samples.constData()),
            static_cast<uint64_t>(samples.size()), captureDelayMs, &error
        );
        if (error || result < 0) {
            const QString message = error ? rustErrorToQString(error) : tr("LiveKit rejected microphone audio");
            if (error) astro_string_free(error);
            qWarning() << "ASTRO_MICROPHONE: capture stopped:" << message
                       << "captureDelayMs:" << captureDelayMs
                       << "pendingBytes:" << m_rtcMicrophoneBuffer.size()
                       << "deviceQueuedBytes:" << deviceQueuedBytes;
            if (m_rtcMicrophoneInput) {
                m_rtcMicrophoneInput->stop();
                m_rtcMicrophoneInput->deleteLater();
                m_rtcMicrophoneInput = nullptr;
            }
            m_rtcMicrophoneDevice = nullptr;
            m_rtcMicrophoneBuffer.clear();
            m_rtcMicrophoneRoomId.clear();
            return;
        }

        ++m_rtcMicrophoneFramesProcessed;
        if (!m_rtcEchoReferenceDiagnosticsTimer.isValid())
            m_rtcEchoReferenceDiagnosticsTimer.start();
        if (m_rtcEchoReferenceDiagnosticsTimer.elapsed() >= 5000) {
            const int estimatedTotalDelayMs = qBound(
                0, m_rtcLastRenderDelayMs + m_rtcLastCaptureDelayMs, 500);
            qInfo() << "ASTRO RTC AEC: stream timing"
                    << "room:" << m_rtcAudioRoomId
                    << "reverseFrames:" << m_rtcEchoReferenceFramesSubmitted
                    << "lateReverseFrames:" << m_rtcLateEchoReferenceFrames
                    << "forwardFrames:" << m_rtcMicrophoneFramesProcessed
                    << "renderDelayMs:" << m_rtcLastRenderDelayMs
                    << "captureDelayMs:" << m_rtcLastCaptureDelayMs
                    << "estimatedTotalDelayMs:" << estimatedTotalDelayMs
                    << "inputBufferBytes:" << (m_rtcMicrophoneInput
                        ? m_rtcMicrophoneInput->bufferSize() : 0)
                    << "inputPeriodBytes:" << (m_rtcMicrophoneInput
                        ? m_rtcMicrophoneInput->periodSize() : 0)
                    << "inputState:" << (m_rtcMicrophoneInput
                        ? m_rtcMicrophoneInput->state() : QAudio::StoppedState)
                    << "inputProcessedUs:" << (m_rtcMicrophoneInput
                        ? m_rtcMicrophoneInput->processedUSecs() : 0)
                    << "inputElapsedUs:" << (m_rtcMicrophoneInput
                        ? m_rtcMicrophoneInput->elapsedUSecs() : 0)
                    << "outputProcessedUs:" << (m_rtcRemoteAudioOutput
                        ? m_rtcRemoteAudioOutput->processedUSecs() : 0)
                    << "outputElapsedUs:" << (m_rtcRemoteAudioOutput
                        ? m_rtcRemoteAudioOutput->elapsedUSecs() : 0)
                    << "outputQueuedMs:" << (m_rtcRemoteAudioOutput &&
                        m_rtcRemoteAudioOutput->format().sampleRate() > 0
                        ? (qMax<qint64>(0,
                            static_cast<qint64>(m_rtcRemoteAudioOutput->bufferSize()) -
                            m_rtcRemoteAudioOutput->bytesFree()) * 1000 /
                            (static_cast<qint64>(m_rtcRemoteAudioOutput->format().sampleRate()) *
                             m_rtcRemoteAudioOutput->format().channelCount() * 2))
                        : 0)
                    << "note: estimates exclude unreported hardware latency";
            m_rtcEchoReferenceFramesSubmitted = 0;
            m_rtcLateEchoReferenceFrames = 0;
            m_rtcMicrophoneFramesProcessed = 0;
            m_rtcEchoReferenceDiagnosticsTimer.restart();
        }
    }
}


void StorageWorker::setRtcAudioMuted(const QString &roomId, bool muted)
{
    if (!m_matrixClient || roomId.isEmpty()) {
        emit matrixRtcAudioActionFinished(
            roomId,
            !m_matrixClient
                ? tr("No active Matrix session")
                : tr("Room ID is empty")
        );
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    char *error = nullptr;
    const int32_t result = astro_matrix_set_rtc_audio_muted(
        m_matrixClient, roomIdBytes.constData(), muted ? 1 : 0, &error
    );

    QString errorMessage;
    if (error) {
        errorMessage = rustErrorToQString(error);
        astro_string_free(error);
    }
    if (result < 0 && errorMessage.isEmpty())
        errorMessage = tr("Could not change LiveKit microphone mute state");

    emit matrixRtcAudioActionFinished(roomId, errorMessage);
}


void StorageWorker::stopRtcCamera()
{
    QMutexLocker frameLocker(&m_rtcCameraFrameMutex);
    ++m_rtcCameraGeneration;


    if (m_rtcCamera) {
        m_rtcCamera->stop();
    }

    if (m_rtcCamera) {
        m_rtcCamera->setViewfinder(
            static_cast<QAbstractVideoSurface *>(nullptr)
        );
    }

    if (m_rtcVideoSurface) {
        delete m_rtcVideoSurface;
        m_rtcVideoSurface = nullptr;
    }
    m_rtcVideoRoomId.clear();

    if (m_rtcCamera) {
        delete m_rtcCamera;
        m_rtcCamera = nullptr;
    }

    releaseRtcCameraOpenGLContext();
}


void StorageWorker::setRtcAllowUnverifiedDevices(bool enabled)
{
    astro_matrix_set_rtc_allow_unverified_devices(enabled ? 1 : 0);
    qInfo() << "ASTRO_RTC_E2EE: allow unverified devices" << enabled;
}
