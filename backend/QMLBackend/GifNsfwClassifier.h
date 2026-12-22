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
    // Samples at most eight frames from animated GIFs and returns the highest
    // unsafe probability. MP4/GIFV classification is temporarily bypassed
    // while a Qt Multimedia frame-sampling implementation is evaluated.
    // The caller must run this on a worker thread.
    static GifNsfwResult classify(const QString &filePath);
};
