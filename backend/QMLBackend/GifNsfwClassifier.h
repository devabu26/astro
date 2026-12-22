#pragma once

#include <QString>

struct GifNsfwResult
{
    enum Status { Safe, Unsafe, Unknown };
    Status status = Unknown;
    float score = 0.0f;
    QString error;
};

class GifNsfwClassifier
{
public:
    // Samples at most eight frames from animated GIFs or MP4/GIFV videos and
    // returns the highest unsafe probability using the bundled ONNX model.
    // The caller must run this on a worker thread.
    static GifNsfwResult classify(const QString &filePath);
};
