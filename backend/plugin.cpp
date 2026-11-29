#include "plugin.h"
#include "Backend.h"
#include "RtcVideoItem.h"
#include "RtcCameraVideoFilter.h"
#include "ThemeManager.h"

#include <QtQml/qqml.h>
#include <QtCore/QtGlobal>
#include <QFontDatabase>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QStandardPaths>
#include <QDebug>

namespace {

void registerBundledTinosFonts()
{
    const QString sourceDirectory =
        QDir(QCoreApplication::applicationDirPath()).filePath(
            QStringLiteral("assets/fonts/tinos")
        );
    const QString cacheDirectory =
        QDir(QStandardPaths::writableLocation(QStandardPaths::CacheLocation))
            .filePath(QStringLiteral("fonts/tinos"));

    QDir cache;
    if (!cache.mkpath(cacheDirectory)) {
        qWarning() << "ASTRO_FONTS: cannot create Tinos cache directory"
                   << cacheDirectory;
        return;
    }

    const QStringList styles = {
        QStringLiteral("Tinos-Regular"),
        QStringLiteral("Tinos-Bold"),
        QStringLiteral("Tinos-Italic"),
        QStringLiteral("Tinos-BoldItalic")
    };

    for (const QString &style : styles) {
        QFile source(QDir(sourceDirectory).filePath(style + QStringLiteral(".ttf.b64")));
        if (!source.open(QIODevice::ReadOnly | QIODevice::Text)) {
            qWarning() << "ASTRO_FONTS: bundled Tinos font is missing"
                       << source.fileName() << source.errorString();
            continue;
        }

        const QByteArray fontData = QByteArray::fromBase64(source.readAll());
        source.close();
        if (fontData.isEmpty()) {
            qWarning() << "ASTRO_FONTS: bundled Tinos font is empty" << style;
            continue;
        }

        const QString fontPath =
            QDir(cacheDirectory).filePath(style + QStringLiteral(".ttf"));
        QFile cached(fontPath);
        if (!cached.open(QIODevice::WriteOnly)) {
            qWarning() << "ASTRO_FONTS: cannot write cached font"
                       << fontPath << cached.errorString();
            continue;
        }
        if (cached.write(fontData) != fontData.size()) {
            qWarning() << "ASTRO_FONTS: incomplete font cache write" << fontPath;
            cached.close();
            cached.remove();
            continue;
        }
        cached.close();

        const int fontId = QFontDatabase::addApplicationFont(fontPath);
        if (fontId < 0) {
            qWarning() << "ASTRO_FONTS: Qt could not register" << fontPath;
            continue;
        }

        qInfo() << "ASTRO_FONTS: registered bundled font"
                << style << QFontDatabase::applicationFontFamilies(fontId);
    }
}

} // namespace


void AstroBackendPlugin::registerTypes(const char *uri)
{
    Q_ASSERT(QLatin1String(uri) == QLatin1String("Astro.Backend"));

    registerBundledTinosFonts();

    qmlRegisterType<ThemeManager>(
        uri,
        1,
        0,
        "ThemeManager"
    );

    qmlRegisterType<Backend>(
        uri,
        1,
        0,
        "Backend"
    );

    qmlRegisterType<RtcVideoItem>(
        uri,
        1,
        0,
        "RtcVideoItem"
    );

    qmlRegisterType<RtcCameraVideoFilter>(
        uri,
        1,
        0,
        "RtcCameraVideoFilter"
    );
}