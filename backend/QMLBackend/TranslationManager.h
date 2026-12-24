#pragma once

#include <QObject>
#include <QTranslator>
#include <QVariantList>

class TranslationManager : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString activeLanguage READ activeLanguage NOTIFY languageChanged)
    Q_PROPERTY(QVariantList languageOptions READ languageOptions NOTIFY languageOptionsChanged)

public:
    explicit TranslationManager(QObject *parent = nullptr);
    ~TranslationManager() override;

    QString activeLanguage() const;
    QVariantList languageOptions() const;

    Q_INVOKABLE bool setLanguage(const QString &language,
                                 const QString &translationsDirectory);

signals:
    void languageChanged();
    void languageOptionsChanged();

private:
    void rebuildLanguageOptions(const QString &translationsDirectory);

    QString m_activeLanguage = QStringLiteral("system");
    QVariantList m_languageOptions;
    QTranslator m_translator;
    QString m_activeCatalogue;
    bool m_translatorInstalled = false;
};
