#include "PulseAudioScreenShareCapture.h"

#include <pulse/pulseaudio.h>
#include <pulse/introspect.h>
#include <pulse/thread-mainloop.h>

#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <vector>
#include <unistd.h>

struct PulseAudioScreenShareCapture::Impl
{
    static constexpr int kSamplesPerFrame = 480 * 2;
    static constexpr int kFrameBytes = kSamplesPerFrame * int(sizeof(int16_t));
    static constexpr int kMaxBufferedBytes = kFrameBytes * 12;
    static constexpr int kMaxBufferedStreamAgeMs = 30;

    struct Stream
    {
        Impl *owner = nullptr;
        uint32_t index = PA_INVALID_INDEX;
        uint32_t sink = PA_INVALID_INDEX;
        pa_stream *handle = nullptr;
        QByteArray bytes;
        QElapsedTimer readyTimer;
        bool failed = false;
    };

    pa_threaded_mainloop *mainloop = nullptr;
    pa_context *context = nullptr;
    std::map<uint32_t, std::unique_ptr<Stream>> streams;
    std::map<uint32_t, std::string> monitorSources;
    std::set<uint32_t> seenStreams;
    QElapsedTimer refreshTimer;
    bool running = false;
    bool queryFailed = false;

    static void contextStateCallback(pa_context *context, void *userdata)
    {
        auto *self = static_cast<Impl *>(userdata);
        if (pa_context_get_state(context) == PA_CONTEXT_FAILED ||
            pa_context_get_state(context) == PA_CONTEXT_TERMINATED) {
            self->queryFailed = true;
        }
        pa_threaded_mainloop_signal(self->mainloop, 0);
    }

    static void sinkInfoCallback(
        pa_context *, const pa_sink_info *info, int eol, void *userdata)
    {
        auto *self = static_cast<Impl *>(userdata);
        if (eol < 0) {
            self->queryFailed = true;
        } else if (info) {
            if (info->monitor_source_name) {
                self->monitorSources[info->index] = info->monitor_source_name;
            }
        }
        if (eol != 0)
            pa_threaded_mainloop_signal(self->mainloop, 0);
    }

    static void sinkInputInfoCallback(
        pa_context *, const pa_sink_input_info *info, int eol, void *userdata)
    {
        auto *self = static_cast<Impl *>(userdata);
        if (eol < 0) {
            self->queryFailed = true;
        } else if (info) {
            self->addSinkInput(info);
        }
        if (eol != 0)
            pa_threaded_mainloop_signal(self->mainloop, 0);
    }

    static void streamStateCallback(pa_stream *stream, void *userdata)
    {
        auto *state = static_cast<Stream *>(userdata);
        const pa_stream_state_t streamState = pa_stream_get_state(stream);
        if (streamState == PA_STREAM_FAILED ||
            streamState == PA_STREAM_TERMINATED) {
            state->failed = true;
        }
        pa_threaded_mainloop_signal(state->owner->mainloop, 0);
    }

    static void streamReadCallback(pa_stream *stream, size_t, void *userdata)
    {
        auto *state = static_cast<Stream *>(userdata);
        for (;;) {
            const size_t readable = pa_stream_readable_size(stream);
            if (readable == 0)
                break;
            if (readable == static_cast<size_t>(-1)) {
                state->failed = true;
                break;
            }

            const void *data = nullptr;
            size_t length = 0;
            if (pa_stream_peek(stream, &data, &length) < 0) {
                state->failed = true;
                break;
            }
            if (length == 0) {
                pa_stream_drop(stream);
                break;
            }

            const size_t alignedLength = length & ~size_t(3);
            if (alignedLength > 0) {
                if (data) {
                    state->bytes.append(
                        static_cast<const char *>(data),
                        static_cast<int>(alignedLength)
                    );
                } else {
                    state->bytes.append(
                        QByteArray(static_cast<int>(alignedLength), '\0')
                    );
                }
            }
            pa_stream_drop(stream);

            if (!state->readyTimer.isValid() && !state->bytes.isEmpty())
                state->readyTimer.start();

            if (state->bytes.size() > kMaxBufferedBytes) {
                int excess = state->bytes.size() - kMaxBufferedBytes;
                excess = (excess + 3) & ~3;
                state->bytes.remove(0, excess);
                if (!state->bytes.isEmpty())
                    state->readyTimer.restart();
                else
                    state->readyTimer.invalidate();
            }
        }
    }

    bool waitFor(pa_operation *operation)
    {
        if (!operation)
            return false;
        while (pa_operation_get_state(operation) == PA_OPERATION_RUNNING)
            pa_threaded_mainloop_wait(mainloop);
        pa_operation_unref(operation);
        return !queryFailed;
    }

    void removeStream(uint32_t index)
    {
        auto it = streams.find(index);
        if (it == streams.end())
            return;
        Stream *state = it->second.get();
        if (state->handle) {
            pa_stream_set_state_callback(state->handle, nullptr, nullptr);
            pa_stream_set_read_callback(state->handle, nullptr, nullptr);
            pa_stream_disconnect(state->handle);
            pa_stream_unref(state->handle);
            state->handle = nullptr;
        }
        streams.erase(it);
    }

    void addSinkInput(const pa_sink_input_info *info)
    {
        const char *processIdText = info->proplist
            ? pa_proplist_gets(info->proplist, PA_PROP_APPLICATION_PROCESS_ID)
            : nullptr;
        if (processIdText) {
            char *end = nullptr;
            const long processId = std::strtol(processIdText, &end, 10);
            if (end != processIdText && processId == static_cast<long>(getpid()))
                return;
        }

        if (info->corked)
            return;

        const auto source = monitorSources.find(info->sink);
        if (source == monitorSources.end() || source->second.empty())
            return;

        auto existing = streams.find(info->index);
        if (existing != streams.end() && existing->second->sink == info->sink &&
            !existing->second->failed) {
            seenStreams.insert(info->index);
            return;
        }
        if (existing != streams.end())
            removeStream(info->index);

        pa_sample_spec sampleSpec;
        sampleSpec.format = PA_SAMPLE_S16LE;
        sampleSpec.rate = 48000;
        sampleSpec.channels = 2;

        std::unique_ptr<Stream> state(new Stream);
        state->owner = this;
        state->index = info->index;
        state->sink = info->sink;
        state->handle = pa_stream_new(
            context, "Astro selective screen-share capture", &sampleSpec, nullptr
        );
        if (!state->handle)
            return;

        pa_stream_set_state_callback(
            state->handle, &Impl::streamStateCallback, state.get()
        );
        pa_stream_set_read_callback(
            state->handle, &Impl::streamReadCallback, state.get()
        );

        pa_buffer_attr bufferAttributes;
        bufferAttributes.maxlength = static_cast<uint32_t>(
            pa_usec_to_bytes(120000, &sampleSpec)
        );
        bufferAttributes.tlength = static_cast<uint32_t>(-1);
        bufferAttributes.prebuf = static_cast<uint32_t>(-1);
        bufferAttributes.minreq = static_cast<uint32_t>(-1);
        bufferAttributes.fragsize = static_cast<uint32_t>(
            pa_usec_to_bytes(10000, &sampleSpec)
        );

        if (pa_stream_set_monitor_stream(state->handle, info->index) < 0 ||
            pa_stream_connect_record(
                state->handle,
                source->second.c_str(),
                &bufferAttributes,
                PA_STREAM_ADJUST_LATENCY
            ) < 0) {
            pa_stream_set_state_callback(state->handle, nullptr, nullptr);
            pa_stream_set_read_callback(state->handle, nullptr, nullptr);
            pa_stream_disconnect(state->handle);
            pa_stream_unref(state->handle);
            return;
        }

        seenStreams.insert(info->index);
        streams.emplace(info->index, std::move(state));
    }

    bool refresh()
    {
        if (!context || pa_context_get_state(context) != PA_CONTEXT_READY)
            return false;

        queryFailed = false;
        monitorSources.clear();
        pa_operation *sinkOperation = pa_context_get_sink_info_list(
            context, &Impl::sinkInfoCallback, this
        );
        if (!waitFor(sinkOperation))
            return false;

        seenStreams.clear();
        pa_operation *inputOperation = pa_context_get_sink_input_info_list(
            context, &Impl::sinkInputInfoCallback, this
        );
        if (!waitFor(inputOperation))
            return false;

        for (auto it = streams.begin(); it != streams.end();) {
            if (seenStreams.find(it->first) == seenStreams.end()) {
                const uint32_t index = it->first;
                ++it;
                removeStream(index);
            } else {
                ++it;
            }
        }
        refreshTimer.restart();
        return true;
    }

    bool start(QString *error)
    {
        mainloop = pa_threaded_mainloop_new();
        if (!mainloop) {
            if (error) *error = QStringLiteral("Could not create the PulseAudio mainloop");
            return false;
        }

        context = pa_context_new(
            pa_threaded_mainloop_get_api(mainloop), "Astro screen-share capture"
        );
        if (!context) {
            if (error) *error = QStringLiteral("Could not create the PulseAudio context");
            pa_threaded_mainloop_free(mainloop);
            mainloop = nullptr;
            return false;
        }

        pa_context_set_state_callback(context, &Impl::contextStateCallback, this);
        if (pa_threaded_mainloop_start(mainloop) < 0) {
            if (error) *error = QStringLiteral("Could not start the PulseAudio mainloop");
            pa_context_unref(context);
            context = nullptr;
            pa_threaded_mainloop_free(mainloop);
            mainloop = nullptr;
            return false;
        }

        pa_threaded_mainloop_lock(mainloop);
        if (pa_context_connect(context, nullptr, PA_CONTEXT_NOFLAGS, nullptr) < 0) {
            if (error) *error = QStringLiteral("Could not connect to the PulseAudio server");
            pa_threaded_mainloop_unlock(mainloop);
            stop();
            return false;
        }

        while (pa_context_get_state(context) != PA_CONTEXT_READY &&
               pa_context_get_state(context) != PA_CONTEXT_FAILED &&
               pa_context_get_state(context) != PA_CONTEXT_TERMINATED) {
            pa_threaded_mainloop_wait(mainloop);
        }

        if (pa_context_get_state(context) != PA_CONTEXT_READY) {
            if (error) *error = QStringLiteral("PulseAudio connection did not become ready");
            pa_threaded_mainloop_unlock(mainloop);
            stop();
            return false;
        }

        if (!refresh()) {
            if (error) *error = QStringLiteral("Could not enumerate PulseAudio playback streams");
            pa_threaded_mainloop_unlock(mainloop);
            stop();
            return false;
        }

        running = true;
        pa_threaded_mainloop_unlock(mainloop);
        return true;
    }

    void stop()
    {
        if (!mainloop)
            return;

        pa_threaded_mainloop_lock(mainloop);
        while (!streams.empty())
            removeStream(streams.begin()->first);
        if (context) {
            pa_context_set_state_callback(context, nullptr, nullptr);
            pa_context_disconnect(context);
        }
        pa_threaded_mainloop_unlock(mainloop);

        pa_threaded_mainloop_stop(mainloop);
        if (context) {
            pa_context_unref(context);
            context = nullptr;
        }
        pa_threaded_mainloop_free(mainloop);
        mainloop = nullptr;
        running = false;
    }

    QByteArray takeFrame()
    {
        if (!running || !mainloop)
            return QByteArray();

        pa_threaded_mainloop_lock(mainloop);
        // Refresh discovery less often: PulseAudio introspection waits for
        // callbacks and should not run on every 10 ms audio-capture tick.
        if (!refreshTimer.isValid() || refreshTimer.elapsed() >= 5000) {
            if (!refresh())
                refreshTimer.restart();
        }

        if (streams.empty()) {
            pa_threaded_mainloop_unlock(mainloop);
            return QByteArray();
        }

        // Mix each stream's next 10 ms chunk independently. PulseAudio
        // callbacks for streams on the same sink can still arrive at slightly
        // different times; waiting for every stream here would turn one late
        // callback into a gap in the entire outgoing audio track. Bound each
        // stream's own backlog instead, dropping only chunks that have become
        // too old to mix sensibly with the current interval.
        std::map<uint32_t, std::vector<Stream *>> sinkGroups;
        for (auto &entry : streams) {
            Stream &stream = *entry.second;
            if (!stream.failed)
                sinkGroups[stream.sink].push_back(&stream);
        }

        int32_t mixed[kSamplesPerFrame] = {};
        bool haveSamples = false;
        for (auto &group : sinkGroups) {
            for (Stream *stream : group.second) {
                if (stream->bytes.size() < kFrameBytes) {
                    if (stream->readyTimer.isValid() &&
                        stream->readyTimer.elapsed() > kMaxBufferedStreamAgeMs) {
                        stream->bytes.clear();
                        stream->readyTimer.invalidate();
                    }
                    continue;
                }

                if (stream->readyTimer.isValid() &&
                    stream->readyTimer.elapsed() > kMaxBufferedStreamAgeMs) {
                    // Discard one stale chunk; do not let old audio from a
                    // delayed stream be mixed into a much newer interval.
                    stream->bytes.remove(0, kFrameBytes);
                    if (!stream->bytes.isEmpty())
                        stream->readyTimer.restart();
                    else
                        stream->readyTimer.invalidate();
                    continue;
                }

                haveSamples = true;
                const auto *samples = reinterpret_cast<const int16_t *>(
                    stream->bytes.constData()
                );
                for (int i = 0; i < kSamplesPerFrame; ++i)
                    mixed[i] += samples[i];
                stream->bytes.remove(0, kFrameBytes);
                if (!stream->bytes.isEmpty())
                    stream->readyTimer.restart();
                else
                    stream->readyTimer.invalidate();
            }
        }
        if (!haveSamples) {
            pa_threaded_mainloop_unlock(mainloop);
            return QByteArray();
        }

        QByteArray frame(kFrameBytes, Qt::Uninitialized);
        auto *output = reinterpret_cast<int16_t *>(frame.data());
        for (int i = 0; i < kSamplesPerFrame; ++i) {
            output[i] = static_cast<int16_t>(
                std::max<int32_t>(-32768, std::min<int32_t>(32767, mixed[i]))
            );
        }
        pa_threaded_mainloop_unlock(mainloop);
        return frame;
    }

    int monitoredStreamCount()
    {
        if (!mainloop)
            return 0;
        pa_threaded_mainloop_lock(mainloop);
        const int count = static_cast<int>(streams.size());
        pa_threaded_mainloop_unlock(mainloop);
        return count;
    }
};

PulseAudioScreenShareCapture::PulseAudioScreenShareCapture()
    : m_impl(new Impl)
{
}

PulseAudioScreenShareCapture::~PulseAudioScreenShareCapture()
{
    stop();
}

bool PulseAudioScreenShareCapture::start(QString *error)
{
    return m_impl->start(error);
}

void PulseAudioScreenShareCapture::stop()
{
    m_impl->stop();
}

QByteArray PulseAudioScreenShareCapture::takeFrame()
{
    return m_impl->takeFrame();
}

int PulseAudioScreenShareCapture::monitoredStreamCount()
{
    return m_impl->monitoredStreamCount();
}
