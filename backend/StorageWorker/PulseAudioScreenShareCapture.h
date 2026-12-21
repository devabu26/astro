#pragma once

#include <QByteArray>
#include <QElapsedTimer>
#include <QString>

#include <memory>

struct pa_threaded_mainloop;
struct pa_context;

class PulseAudioScreenShareCapture
{
public:
    PulseAudioScreenShareCapture();
    ~PulseAudioScreenShareCapture();

    PulseAudioScreenShareCapture(const PulseAudioScreenShareCapture &) = delete;
    PulseAudioScreenShareCapture &operator=(const PulseAudioScreenShareCapture &) = delete;

    bool start(QString *error);
    void stop();
    QByteArray takeFrame();
    int monitoredStreamCount() const;

private:
    struct Impl;
    std::unique_ptr<Impl> m_impl;
};
