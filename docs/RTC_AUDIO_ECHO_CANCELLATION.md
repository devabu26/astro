# RTC audio processing and echo cancellation

## Signal path

Astro uses one LiveKit/WebRTC Audio Processing Module (APM) per active call.
The Qt capture path supplies 10 ms microphone frames to `process_stream()`.
The Qt playback path supplies the same accepted remote-speaker PCM to
`process_reverse_stream()`, one 10 ms frame per 10 ms audio-poll tick. This keeps
APM's reverse stream advancing at playback cadence instead of analysing a
large queued batch in one callback.

WebRTC defines the stream delay as:

```text
delay_ms =
    (time speaker sample is rendered - time reverse frame is analysed)
  + (time microphone frame is processed - time microphone sample is captured)
```

The delay must be set immediately before processing the corresponding
microphone frame. It is not simply the number of bytes currently queued for
speaker playback.

## Current estimates

The native Qt path estimates the two components separately:

- **Render component:** signed position of the first unanalysed reference
  sample relative to the Qt output queue at the time APM analyses it. A
  negative value is retained and counted when the device has already rendered
  that sample before APM receives it. Only one pending reverse frame is
  analysed on each 10 ms tick.
- **Capture component:** age of the first sample in the microphone frame,
  estimated from later samples still waiting in the Qt input device and the
  native capture accumulator. Time spent preparing the frame is included.
- Rust combines the two components, clamps the final APM value to the supported
  0–500 ms range, and calls `set_stream_delay_ms()` immediately before
  `process_stream()`.

The requested microphone buffer is 20 ms for both mono and stereo formats.
Qt may choose a different actual buffer size; the actual buffer and period
sizes are logged.

## Important limitation

Qt 5's `QAudioInput` and `QAudioOutput` APIs expose processed/elapsed time,
buffer sizes, available bytes and period sizes, but do not provide reliable
per-frame hardware capture and render timestamps or a complete hardware
latency measurement. Therefore the values above are software-queue estimates,
not a claim that the complete hardware latency is known. Driver, PulseAudio,
device and acoustic-path latency may remain unmeasured.

Do not compensate for this unknown latency by blindly adding a fixed number.
Measure it on the target audio route (or use a backend that exposes reliable
hardware timestamps) before adding a platform-specific offset.

## Diagnostics

Every five seconds during microphone capture Astro emits an
`ASTRO RTC AEC: stream timing` line containing the native timing estimates,
and Rust emits an `ASTRO RTC AEC: APM delay applied` line with the final value
actually passed to WebRTC. The diagnostics contain:

- reverse/reference frames successfully analysed, including how many were already late (the first reference sample had reached the output device before APM analysed it);
- forward/microphone frames processed;
- latest signed render and capture estimates, plus their combined value;
- Qt input buffer and period sizes and input/output processed/elapsed clocks;
- output queue estimate and device state/error.

A high late-reverse-frame count means the playback queue is too shallow or the Qt worker is feeding APM too late; this should be addressed before tuning the delay offset. A zero reverse-frame count while remote audio is audible points to a broken
speaker-reference path. A zero forward-frame count means capture/APM processing
is not progressing. Repeated reference or microphone processing errors should
be investigated before tuning delay values. Rust also logs sustained LiveKit
microphone sender-queue drops; these indicate outgoing audio back-pressure,
which is separate from APM cancellation but can otherwise be mistaken for it.

## Device validation procedure

1. Use a quiet room and a repeatable far-end speech or test signal. Keep the
   microphone and speaker positions and output volume fixed.
2. Record a baseline with AEC disabled, then repeat with AEC enabled. Avoid
   changing noise suppression, high-pass filtering or automatic gain between
   the two runs.
3. Confirm that both forward and reverse frame counts increase continuously.
   Save the timing diagnostics and note the selected input/output devices,
   actual formats, buffer sizes and audio route (earpiece, loudspeaker or
   headset).
4. Repeat on the Fairphone's earpiece, loudspeaker and a wired/Bluetooth
   headset where available. AEC is most demanding on the loudspeaker route.
5. Compare residual echo and inspect whether the combined delay estimate is
   stable. If cancellation remains ineffective, measure physical render and
   capture latency with an external loopback/reference recording before
   introducing a device-specific offset.
6. Test mute/unmute, audio-processing setting changes, route changes and call
   teardown/restart to ensure stale reference frames or timing state do not
   leak between sessions.

## Safety and performance

The AEC reference contains remote call audio only and is kept in the existing
per-call processing path. The new timing state is reset when audio processing
options change or the call ends. No plaintext audio is persisted by these
diagnostics.
