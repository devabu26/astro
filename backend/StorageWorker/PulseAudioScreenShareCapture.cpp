#include "PulseAudioScreenShareCapture.h"

#include <pulse/pulseaudio.h>
#include <pulse/introspect.h>
#include <pulse/thread-mainloop.h>

#include <algorithm>
#include <cstdint>
#include <chrono>
#include <deque>
#include <array>
#include <cmath>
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

    using Clock = std::chrono::steady_clock;
    struct QueuedFrame { std::array<int16_t, kSamplesPerFrame> samples{}; Clock::time_point capturedAt; };
    struct Stream
    {
        Impl *owner = nullptr;
        uint32_t index = PA_INVALID_INDEX;
        uint32_t sink = PA_INVALID_INDEX;
        pa_stream *handle = nullptr;
        QByteArray pendingBytes;
        std::deque<QueuedFrame> frames;
        bool failed = false;
    };

    pa_threaded_mainloop *mainloop = nullptr;
    pa_context *context = nullptr;
    std::map<uint32_t, std::unique_ptr<Stream>> streams;
    std::map<uint32_t, std::string> monitorSources;
    std::set<uint32_t> seenStreams;
    bool running = false;
    bool refreshInProgress = false;
    bool refreshAgain = false;
    float limiterGain = 1.0f;

    static void contextStateCallback(pa_context *context, void *userdata)
    {
        auto *self = static_cast<Impl *>(userdata);
        if (pa_context_get_state(context) == PA_CONTEXT_FAILED ||
            pa_context_get_state(context) == PA_CONTEXT_TERMINATED) {
            self->running = false;
        }
        pa_threaded_mainloop_signal(self->mainloop, 0);
    }

    static void sinkInfoCallback(
        pa_context *, const pa_sink_info *info, int eol, void *userdata)
    {
        auto *self = static_cast<Impl *>(userdata);
        if (eol == 0 && info && info->monitor_source_name)
            self->monitorSources[info->index] = info->monitor_source_name;
        if (eol < 0) {
            self->finishRefresh();
        } else if (eol > 0) {
            self->beginSinkInputQuery();
        }
    }

    static void sinkInputInfoCallback(
        pa_context *, const pa_sink_input_info *info, int eol, void *userdata)
    {
        auto *self = static_cast<Impl *>(userdata);
        if (eol == 0 && info)
            self->addSinkInput(info);
        if (eol < 0) {
            self->finishRefresh();
        } else if (eol > 0) {
            for (auto it = self->streams.begin(); it != self->streams.end();) {
                if (self->seenStreams.find(it->first) == self->seenStreams.end()) {
                    const uint32_t index = it->first;
                    ++it;
                    self->removeStream(index);
                } else {
                    ++it;
                }
            }
            self->finishRefresh();
        }
    }

    static void subscriptionCallback(
        pa_context *, pa_subscription_event_type_t event, uint32_t,
        void *userdata)
    {
        auto *self = static_cast<Impl *>(userdata);
        const pa_subscription_event_type_t facility =
            static_cast<pa_subscription_event_type_t>(
                event & PA_SUBSCRIPTION_EVENT_FACILITY_MASK);
        if (facility == PA_SUBSCRIPTION_EVENT_SINK ||
            facility == PA_SUBSCRIPTION_EVENT_SINK_INPUT)
            self->requestRefresh();
    }

    static void subscriptionSuccessCallback(
        pa_context *, int success, void *userdata)
    {
        auto *self = static_cast<Impl *>(userdata);
        if (success)
            self->requestRefresh();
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
                if (data) state->pendingBytes.append(static_cast<const char *>(data), static_cast<int>(alignedLength));
                else state->pendingBytes.append(QByteArray(static_cast<int>(alignedLength), '\0'));
                const int completeFrames = state->pendingBytes.size() / kFrameBytes;
                auto frameTime = Clock::now() -
                    std::chrono::milliseconds(10 * std::max(0, completeFrames - 1));
                while (state->pendingBytes.size() >= kFrameBytes) {
                    QueuedFrame queued;
                    std::memcpy(queued.samples.data(), state->pendingBytes.constData(), kFrameBytes);
                    queued.capturedAt = frameTime;
                    frameTime += std::chrono::milliseconds(10);
                    state->frames.push_back(std::move(queued));
                    state->pendingBytes.remove(0, kFrameBytes);
                    while (state->frames.size() > 12) state->frames.pop_front();
                }
            }
            pa_stream_drop(stream);


        }
    }

    void finishRefresh()
    {
        refreshInProgress = false;
        if (refreshAgain) {
            refreshAgain = false;
            requestRefresh();
        }
    }

    void beginSinkInputQuery()
    {
        seenStreams.clear();
        pa_operation *operation = pa_context_get_sink_input_info_list(
            context, &Impl::sinkInputInfoCallback, this);
        if (operation)
            pa_operation_unref(operation);
        else
            finishRefresh();
    }

    void requestRefresh()
    {
        if (!running || !context ||
            pa_context_get_state(context) != PA_CONTEXT_READY)
            return;
        if (refreshInProgress) {
            refreshAgain = true;
            return;
        }

        refreshInProgress = true;
        monitorSources.clear();
        pa_operation *operation = pa_context_get_sink_info_list(
            context, &Impl::sinkInfoCallback, this);
        if (operation)
            pa_operation_unref(operation);
        else
            finishRefresh();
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

        pa_context_set_subscribe_callback(
            context, &Impl::subscriptionCallback, this);
        pa_operation *subscription = pa_context_subscribe(
            context,
            static_cast<pa_subscription_mask_t>(
                PA_SUBSCRIPTION_MASK_SINK | PA_SUBSCRIPTION_MASK_SINK_INPUT),
            &Impl::subscriptionSuccessCallback, this);
        if (!subscription) {
            if (error) *error = QStringLiteral("Could not subscribe to PulseAudio playback changes");
            pa_threaded_mainloop_unlock(mainloop);
            stop();
            return false;
        }
        pa_operation_unref(subscription);

        running = true;
        requestRefresh();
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
        if (!running || !mainloop) return QByteArray();
        pa_threaded_mainloop_lock(mainloop);
        if (streams.empty()) { pa_threaded_mainloop_unlock(mainloop); return QByteArray(); }

        constexpr auto kJitterDelay = std::chrono::milliseconds(20);
        constexpr auto kMaxFrameAge = std::chrono::milliseconds(30);
        const auto target = Clock::now() - kJitterDelay;
        int32_t mixed[kSamplesPerFrame] = {};
        int activeStreams = 0;
        for (auto &entry : streams) {
            Stream &stream = *entry.second;
            if (stream.failed) continue;
            while (!stream.frames.empty() && stream.frames.front().capturedAt < target - kMaxFrameAge)
                stream.frames.pop_front();
            if (stream.frames.empty() || stream.frames.front().capturedAt > target) continue;
            while (stream.frames.size() > 1 && stream.frames[1].capturedAt <= target)
                stream.frames.pop_front();
            const auto &queued = stream.frames.front();
            for (int i = 0; i < kSamplesPerFrame; ++i) mixed[i] += queued.samples[i];
            stream.frames.pop_front();
            ++activeStreams;
        }
        if (!activeStreams) { pa_threaded_mainloop_unlock(mainloop); return QByteArray(); }

        int32_t peak = 0;
        for (int i = 0; i < kSamplesPerFrame; ++i) peak = std::max(peak, std::abs(mixed[i]));
        const float targetGain = peak > 30000 ? 30000.0f / static_cast<float>(peak) : 1.0f;
        if (targetGain < limiterGain) limiterGain = targetGain;
        else limiterGain += (targetGain - limiterGain) * 0.12f;

        QByteArray outputFrame(kFrameBytes, Qt::Uninitialized);
        auto *output = reinterpret_cast<int16_t *>(outputFrame.data());
        for (int i = 0; i < kSamplesPerFrame; ++i) {
            const float value = mixed[i] * limiterGain;
            output[i] = static_cast<int16_t>(std::max(-32768.0f, std::min(32767.0f, value)));
        }
        pa_threaded_mainloop_unlock(mainloop);
        return outputFrame;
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
