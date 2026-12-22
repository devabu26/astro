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
    // Samples at most eight frames from GIF or MP4/GIFV and returns the highest
    // unsafe probability. Video decoding is performed locally with FFmpeg.
    // The caller must run this on a worker thread.
    static GifNsfwResult classify(const QString &filePath);
};
