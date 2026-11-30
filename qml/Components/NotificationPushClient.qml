import QtQuick 2.7

// Platform-neutral facade. The Ubuntu push module is loaded only by the
// Ubuntu Touch build, so native Linux does not need Ubuntu.PushNotifications.
Item {
    id: root

    signal notificationReceived(string payload)
    signal pushTokenAvailable(string token)

    property bool desktopBuild:
        typeof astroDesktopBuild !== "undefined" && astroDesktopBuild

    Loader {
        id: pushLoader
        active: !root.desktopBuild
        source: active ? "UbuntuPushClient.qml" : ""
    }

    Connections {
        target: pushLoader.item

        onPushTokenAvailable: {
            root.pushTokenAvailable(token)
        }

        onNotificationReceived: {
            root.notificationReceived(payload)
        }
    }

    function clearPersistent(tags) {
        if (pushLoader.item)
            pushLoader.item.clearPersistent(tags)
    }
}
