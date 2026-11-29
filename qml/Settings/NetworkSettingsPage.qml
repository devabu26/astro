import QtQuick 2.7
import Lomiri.Components 1.3

Item {
    id: root

    property var backend
    property var themeManager

    readonly property color mainText:
        themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color mutedText:
        themeManager ? themeManager.values["text.secondary"] : "#A8B7C5"
    readonly property string fontFamily:
        themeManager ? themeManager.values["text.font_family"] : "Ubuntu"

    readonly property int selectedPolicyIndex: {
        if (!backend)
            return 0
        if (backend.mobileDataPolicy === "restrict_background")
            return 1
        if (backend.mobileDataPolicy === "block_all")
            return 2
        return 0
    }

    readonly property string connectionDescription: {
        if (!backend)
            return "Connection status unavailable"
        switch (backend.networkConnectionType) {
        case "802-11-wireless":
            return "Connected over Wi-Fi"
        case "802-3-ethernet":
            return "Connected over wired Ethernet"
        case "gsm":
        case "cdma":
            return "Connected over mobile data"
        default:
            return "Connection type unknown"
        }
    }

    implicitHeight: contentColumn.implicitHeight
    height: implicitHeight

    Column {
        id: contentColumn
        width: root.width
        spacing: units.gu(1.5)

        Text {
            width: parent.width
            text: "Mobile data usage"
            color: root.mainText
            font.family: root.fontFamily
            font.bold: true
            font.pixelSize: units.gu(2)
        }

        Text {
            width: parent.width
            text: root.connectionDescription
            color: root.mutedText
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.5)
            wrapMode: Text.WordWrap
        }

        OptionSelector {
            id: mobileDataSelector
            width: parent.width
            text: "When Astro is using mobile data"
            model: [
                "Allow all network usage",
                "Restrict background usage",
                "Block all mobile-data usage"
            ]
            selectedIndex: root.selectedPolicyIndex
            containerHeight: itemHeight * 3

            onDelegateClicked: {
                if (!root.backend)
                    return
                var policies = [
                    "allow_all",
                    "restrict_background",
                    "block_all"
                ]
                if (index >= 0 && index < policies.length)
                    root.backend.setMobileDataPolicy(policies[index])
            }
        }

        Text {
            width: parent.width
            text: "Allow all: Astro may sync, send and receive messages, make calls and download media over mobile data."
            color: root.mutedText
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.4)
            wrapMode: Text.WordWrap
        }

        Text {
            width: parent.width
            text: "Restrict background usage: continuous synchronisation pauses when Astro is in the background and resumes while it is open. Deliberate actions such as opening rooms, sending messages and starting calls remain available. Automatic media downloads stay restricted over mobile data."
            color: root.mutedText
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.4)
            wrapMode: Text.WordWrap
        }

        Text {
            width: parent.width
            text: "Block all: Astro blocks new Matrix requests and stops active RTC media when mobile data is active. Requests already in progress may take a moment to finish. Wi-Fi and wired connections are unaffected. If the connection type cannot be identified, restrictive policies are applied conservatively."
            color: root.mutedText
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.4)
            wrapMode: Text.WordWrap
        }

        Text {
            width: parent.width
            text: "Push notifications are delivered by the operating system and your push provider. Astro cannot control whether those services use mobile data."
            color: root.mutedText
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.3)
            wrapMode: Text.WordWrap
        }
    }
}
