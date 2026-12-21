#include <QCoreApplication>
#include <QTimer>
#include <QSocketNotifier>
#include <QDebug>
#include <QtEndian>
#include <QByteArray>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <unistd.h>

#include <mir_toolkit/mir_client_library.h>
#include <mir_toolkit/mir_screencast.h>
#include <mir_toolkit/mir_buffer_stream.h>

namespace {
static bool writeAll(const void *data, size_t size)
{
    const char *p = static_cast<const char *>(data);
    while (size) {
        const ssize_t n = ::write(STDOUT_FILENO, p, size);
        if (n <= 0) return false;
        p += n;
        size -= static_cast<size_t>(n);
    }
    return true;
}
static void writeU32(quint32 value)
{
    const quint32 be = qToBigEndian(value);
    writeAll(&be, sizeof(be));
}
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    const QByteArray socket = QStringLiteral("/run/user/%1/mir_socket")
        .arg(static_cast<qulonglong>(getuid())).toLocal8Bit();
    MirConnection *connection = mir_connect_sync(socket.constData(), "Astro Screen Share Helper");
    if (!connection || !mir_connection_is_valid(connection)) {
        qCritical() << "Mir helper connection failed";
        return 2;
    }

    MirDisplayConfig *config = mir_connection_create_display_configuration(connection);
    if (!config || mir_display_config_get_num_outputs(config) == 0) {
        if (config) mir_display_config_release(config);
        return 3;
    }
    const MirOutput *output = mir_display_config_get_output(config, 0);
    const MirOutputMode *mode = output ? mir_output_get_current_mode(output) : nullptr;
    if (!output || !mode) {
        mir_display_config_release(config);
        return 4;
    }
    const MirRectangle region{
        mir_output_get_position_x(output), mir_output_get_position_y(output),
        static_cast<unsigned int>(mir_output_mode_get_width(mode)),
        static_cast<unsigned int>(mir_output_mode_get_height(mode))
    };
    mir_display_config_release(config);

    const int sourceWidth = static_cast<int>(region.width);
    const int sourceHeight = static_cast<int>(region.height);
    if (sourceWidth < 2 || sourceHeight < 2) return 5;
    const double pixels = static_cast<double>(sourceWidth) * sourceHeight;
    const double scale = std::min(1.0, std::min(
        1280.0 / std::max(sourceWidth, sourceHeight),
        std::sqrt(921600.0 / pixels)));
    const int width = std::max(2, static_cast<int>(sourceWidth * scale) & ~1);
    const int height = std::max(2, static_cast<int>(sourceHeight * scale) & ~1);

    MirScreencastSpec *spec = mir_create_screencast_spec(connection);
    if (!spec) return 6;
    mir_screencast_spec_set_width(spec, static_cast<unsigned int>(width));
    mir_screencast_spec_set_height(spec, static_cast<unsigned int>(height));
    mir_screencast_spec_set_pixel_format(spec, mir_pixel_format_abgr_8888);
    mir_screencast_spec_set_capture_region(spec, &region);
    MirScreencast *cast = mir_screencast_create_sync(spec);
    mir_screencast_spec_release(spec);
    if (!mir_screencast_is_valid(cast)) return 7;
    MirBufferStream *stream = mir_screencast_get_buffer_stream(cast);
    if (!stream || !mir_buffer_stream_is_valid(stream)) return 8;

    // Header: magic 'ASCR', width, height. Frames: byte length then tightly
    // packed top-down ABGR/RGBA bytes (the consumer converts to I420).
    const quint32 header[] = {
        qToBigEndian(quint32(0x41534352)),
        qToBigEndian(quint32(width)),
        qToBigEndian(quint32(height))
    };
    if (!writeAll(header, sizeof(header))) return 9;
    const int rowBytes = width * 4;
    QByteArray frame(rowBytes * height, Qt::Uninitialized);
    QTimer timer;
    timer.setTimerType(Qt::PreciseTimer);
    timer.setInterval(33); // ~30 FPS; precise timers avoid early capture ticks.

    // "pause" stops frame production but deliberately retains the Mir
    // screencast and connection. "stop" is reserved for final process cleanup.
    QSocketNotifier stopNotifier(STDIN_FILENO, QSocketNotifier::Read);
    QObject::connect(&stopNotifier, &QSocketNotifier::activated, &app,
                     [&app, &timer, &header]() {
        char command[32] = {};
        const ssize_t count = ::read(STDIN_FILENO, command, sizeof(command));
        const QByteArray request(command, static_cast<int>(count > 0 ? count : 0));
        if (request.contains("pause")) {
            timer.stop();
            qInfo() << "ASTRO_SCREEN_SHARE_HELPER: capture paused; Mir handles retained";
        }
        // Process both commands if QProcess coalesces a fast Stop/Start pair
        // into one stdin read. Their order in the request is pause then resume.
        if (request.contains("resume")) {
            if (!writeAll(header, sizeof(header))) {
                qWarning() << "ASTRO_SCREEN_SHARE_HELPER: could not write resume header";
                app.quit();
                return;
            }
            timer.start();
            qInfo() << "ASTRO_SCREEN_SHARE_HELPER: capture resumed; Mir handles reused";
        }
        if (count <= 0 || request.contains("stop"))
            app.quit();
    });
    QObject::connect(&timer, &QTimer::timeout, &app, [&]() {
        MirGraphicsRegion mapped{};
        if (!mir_buffer_stream_get_graphics_region(stream, &mapped)) return;
        if (!mapped.vaddr || mapped.width < static_cast<unsigned int>(width) ||
            mapped.height < static_cast<unsigned int>(height) ||
            mapped.stride < rowBytes) {
            mir_buffer_stream_swap_buffers_sync(stream);
            QCoreApplication::exit(10);
            return;
        }
        for (int y = 0; y < height; ++y) {
            const char *src = reinterpret_cast<const char *>(mapped.vaddr) +
                y * mapped.stride;
            std::memcpy(frame.data() + y * rowBytes, src, rowBytes);
        }
        mir_buffer_stream_swap_buffers_sync(stream);
        writeU32(static_cast<quint32>(frame.size()));
        if (!writeAll(frame.constData(), static_cast<size_t>(frame.size())))
            QCoreApplication::exit(11);
    });
    timer.start();
    const int result = app.exec();

    // These releases happen only in the helper process. Its exit is the
    // final ownership boundary; Astro's QtUbuntu process never releases Mir.
    mir_screencast_release_sync(cast);
    mir_connection_release(connection);
    return result;
}
