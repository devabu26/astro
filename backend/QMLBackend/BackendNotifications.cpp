#include "Backend.h"

#include <QDebug>

// Push-notification settings forwarded to the StorageWorker.

void Backend::setPushToken(const QString &token)
{
    
    if (token.isEmpty()) {
        return;
    }

    emit requestSetPushToken(token);
}

void Backend::setPushNotificationsEnabled(bool enabled)
{
    
    emit requestSetPushNotificationsEnabled(enabled);
}

void Backend::setPushPrivacyLevel(const QString &privacyLevel)
{
    
    if (privacyLevel != "sender_room"
        && privacyLevel != "full_message"
        && privacyLevel != "private") {
        qWarning() << "ASTRO: Invalid notification privacy level";
        return;
    }

    emit requestSetPushPrivacyLevel(privacyLevel);
}
