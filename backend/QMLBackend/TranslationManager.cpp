#include "TranslationManager.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QLocale>
#include <QQmlEngine>
#include <QUrl>
#include <QDebug>
#include <QVariantMap>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>

TranslationManager::TranslationManager(QObject *parent)
    : QObject(parent)
{
}

TranslationManager::~TranslationManager()
{
    if (m_translatorInstalled && QCoreApplication::instance())
        QCoreApplication::removeTranslator(&m_translator);
}

QString TranslationManager::activeLanguage() const
{
    return m_activeLanguage;
}

QVariantList TranslationManager::languageOptions() const
{
    return m_languageOptions;
}

void TranslationManager::rebuildLanguageOptions(
    const QString &translationsDirectory)
{
    QVariantMap progressByLanguage;
    QFile progressFile(QDir(translationsDirectory).filePath(
        QStringLiteral("translation-progress.json")));
    if (progressFile.open(QIODevice::ReadOnly)) {
        const QJsonDocument progressDocument =
            QJsonDocument::fromJson(progressFile.readAll());
        if (progressDocument.isObject()) {
            const QJsonObject progressObject = progressDocument.object();
            for (auto it = progressObject.constBegin();
                 it != progressObject.constEnd(); ++it) {
                const QJsonObject entry = it.value().toObject();
                progressByLanguage.insert(it.key(), QVariantMap{
                    {QStringLiteral("percent"), entry.value(QStringLiteral("percent")).toInt()},
                    {QStringLiteral("translated"), entry.value(QStringLiteral("translated")).toInt()},
                    {QStringLiteral("total"), entry.value(QStringLiteral("total")).toInt()}
                });
            }
        }
    }

    QVariantList options;

    QVariantMap systemOption;
    systemOption.insert(QStringLiteral("code"), QString());
    systemOption.insert(QStringLiteral("label"), tr("System default"));
    options.append(systemOption);

    QVariantMap englishOption;
    englishOption.insert(QStringLiteral("code"), QStringLiteral("en"));
    englishOption.insert(QStringLiteral("label"), tr("English"));
    englishOption.insert(QStringLiteral("percent"), 100);
    options.append(englishOption);

    const QDir directory(translationsDirectory);
    const QStringList catalogues = directory.entryList(
        QStringList() << QStringLiteral("qml_*.qm"),
        QDir::Files,
        QDir::Name
    );

    for (const QString &fileName : catalogues) {
        QString code = fileName;
        code.remove(QStringLiteral("qml_"));
        code.chop(3); // .qm
        if (code.isEmpty() || code == QStringLiteral("en"))
            continue;

        const QLocale locale(code);
        if (locale.language() == QLocale::C)
            continue;

        QVariantMap option;
        option.insert(QStringLiteral("code"), code);

        QString label = locale.nativeLanguageName();
        if (label.isEmpty())
            label = code;
        if (locale.country() != QLocale::AnyCountry) {
            const QString country = QLocale::countryToString(locale.country());
            if (!country.isEmpty())
                label += QStringLiteral(" (") + country + QLatin1Char(')');
        }
        option.insert(QStringLiteral("percent"),
                       progressByLanguage.value(code).toMap()
                           .value(QStringLiteral("percent"), 0));
        const int percent = option.value(QStringLiteral("percent")).toInt();
        if (percent < 100)
            label += QStringLiteral(" (%1%)").arg(percent);
        option.insert(QStringLiteral("label"), label);
        options.append(option);
    }

    m_languageOptions = options;
    emit languageOptionsChanged();
}

bool TranslationManager::setLanguage(
    const QString &language,
    const QString &translationsDirectory)
{
    QString directory = QUrl(translationsDirectory).toLocalFile();
    if (directory.isEmpty())
        directory = translationsDirectory;
    directory = QDir::cleanPath(directory);

    rebuildLanguageOptions(directory);

    if (m_translatorInstalled) {
        QCoreApplication::removeTranslator(&m_translator);
        m_translatorInstalled = false;
    }

    const QLocale locale = language.isEmpty()
        ? QLocale::system()
        : QLocale(language);

    bool loaded = false;
    const QString localeName = locale.name();
    if (locale.language() != QLocale::English) {
        loaded = m_translator.load(
            QStringLiteral("qml_") + localeName,
            directory
        );

        // A language-specific catalogue may not exist. Fall back to the
        // language-wide catalogue (for example fr_FR -> fr).
        if (!loaded && localeName.contains(QLatin1Char('_'))) {
            const QString languageCode = localeName.section(
                QLatin1Char('_'), 0, 0
            );
            loaded = m_translator.load(
                QStringLiteral("qml_") + languageCode,
                directory
            );
        }
    }

    if (loaded && QCoreApplication::instance()) {
        QCoreApplication::installTranslator(&m_translator);
        m_translatorInstalled = true;
    }

    const QString requestedLanguage = language.isEmpty()
        ? QStringLiteral("system")
        : language;
    const bool changed = m_activeLanguage != requestedLanguage;
    m_activeLanguage = requestedLanguage;

    if (QQmlEngine *engine = qmlEngine(this))
        engine->retranslate();

    if (changed)
        emit languageChanged();

    qInfo() << "ASTRO_I18N: requested language" << m_activeLanguage
            << "resolved locale" << locale.name()
            << "catalogue loaded" << loaded
            << "directory" << directory;

    return language.isEmpty()
        || language == QStringLiteral("en")
        || loaded;
}
