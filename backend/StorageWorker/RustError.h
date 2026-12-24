#pragma once

#include <QString>

// Converts an error allocated by the Rust FFI into a Qt-localised message.
// Accepts both the structured JSON envelope and legacy plain-text errors so
// callers can be migrated independently without breaking older producers.
QString rustErrorToQString(
    const char *error,
    const QString &fallback = QString()
);
