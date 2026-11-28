#include "plugin.h"
#include "Backend.h"
#include "RtcVideoItem.h"
#include "RtcCameraVideoFilter.h"
#include "ThemeManager.h"

#include <QtQml/qqml.h>
#include <QtCore/QtGlobal>

void AstroBackendPlugin::registerTypes(const char *uri)
{
    Q_ASSERT(QLatin1String(uri) == QLatin1String("Astro.Backend"));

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