#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QUrl>
#include <QTranslator>
#include <QLocale>
#include <QWindow>
#include <QQmlContext>

#include "DesktopUnits.h"

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    QCoreApplication::setApplicationName(QStringLiteral("astro"));
    QGuiApplication::setApplicationDisplayName(QStringLiteral("Astro"));
    QGuiApplication::setDesktopFileName(QStringLiteral("astro"));
    QCoreApplication::setOrganizationName(QStringLiteral("Astro"));

    // Load the QML catalogue before constructing the engine so qsTr() calls
    // in the first component pass already use the selected system locale.
    QTranslator qmlTranslator;
    const QString translationsDir = QDir::cleanPath(
        QCoreApplication::applicationDirPath()
        + QStringLiteral("/../@CMAKE_INSTALL_DATADIR@/astro/qml/i18n")
    );
    if (qmlTranslator.load(QLocale(), QStringLiteral("qml"),
                           QStringLiteral("_"), translationsDir)) {
        app.installTranslator(&qmlTranslator);
        qInfo() << "Astro: loaded QML translations for"
                << QLocale().name();
    }

    // Set the native desktop window icon as well as the .desktop launcher
    // icon. The installed scalable icon lives in the standard hicolor theme.
    const QString iconPath = QDir::cleanPath(
        QCoreApplication::applicationDirPath()
        + QStringLiteral("/../@CMAKE_INSTALL_DATADIR@/icons/hicolor/scalable/apps/astro.svg")
    );
    const QIcon astroIcon = QFileInfo::exists(iconPath)
        ? QIcon(iconPath)
        : QIcon::fromTheme(QStringLiteral("astro"));
    app.setWindowIcon(astroIcon);
    qInfo() << "Astro: desktop icon path:" << iconPath
            << "exists:" << QFileInfo::exists(iconPath)
            << "isNull:" << astroIcon.isNull();

    const QString appDir = QCoreApplication::applicationDirPath();
    const QString qmlDir = QDir::cleanPath(
        appDir + QStringLiteral("/../@CMAKE_INSTALL_DATADIR@/astro/qml")
    );
    const QString qtImportDir = QDir::cleanPath(
        appDir + QStringLiteral("/../@CMAKE_INSTALL_LIBDIR@/qt5/qml")
    );

    QQmlApplicationEngine engine;
    engine.addImportPath(qtImportDir);
    engine.addImportPath(QDir::cleanPath(
        appDir + QStringLiteral("/../@CMAKE_INSTALL_DATADIR@/astro/qml/desktop-compat")
    ));

    DesktopUnits desktopUnits;
    engine.rootContext()->setContextProperty(QStringLiteral("units"), &desktopUnits);
    engine.rootContext()->setContextProperty(QStringLiteral("astroDesktopBuild"), true);

    const QString mainQml = qmlDir + QStringLiteral("/Main.qml");
    if (!QFileInfo::exists(mainQml)) {
        qCritical() << "Astro: QML entry point not found:" << mainQml;
        return 1;
    }

    engine.load(QUrl::fromLocalFile(mainQml));
    if (engine.rootObjects().isEmpty()) {
        qCritical() << "Astro: could not load the application interface";
        return 1;
    }

    // Explicitly apply the icon to the actual Qt Quick window. Some desktop
    // shells do not pick up the application default icon for QQuickWindow.
    for (QObject *object : engine.rootObjects()) {
        if (QWindow *window = qobject_cast<QWindow *>(object)) {
            window->setIcon(astroIcon);
        }
    }

    return app.exec();
}
