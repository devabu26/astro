import QtQuick 2.7
import Qt.labs.settings 1.0
import Lomiri.Components 1.3

Flickable {
    id: root

    property var searchManager

    contentWidth: width
    contentHeight: contentColumn.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds


    // Colour values
    readonly property color accentColor: root.themeManager ? root.themeManager.values["components.accent"] : "#A78BFA"
    readonly property color pageColor: root.themeManager ? root.themeManager.values["background.page"] : "#101820"
    readonly property color panelColor: root.themeManager ? root.themeManager.values["header.background"] : "#1B2935"
    readonly property color primaryText: root.themeManager ? root.themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color raisedColor: root.themeManager ? root.themeManager.values["background.surface_raised"] : "#223342"
    readonly property color secondaryText: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"

    // Object and collection references
    property var backend
    property var notificationPreferences
    property var themeManager
    property var privacyOptions: [


        {
            value: "sender_room",
            title: qsTranslate("NotificationSettingsPage", "Sender and room only"),
            description: qsTranslate("NotificationSettingsPage", "Show who sent the message and which room it belongs to. Message contents are not included.")
        },
        {
            value: "full_message",
            title: qsTranslate("NotificationSettingsPage", "Full message preview"),
            description: qsTranslate("NotificationSettingsPage", "Show the sender, room and message text in the notification.")
        },
        {
            value: "private",
            title: qsTranslate("NotificationSettingsPage", "Private"),
            description: qsTranslate("NotificationSettingsPage", "Show a generic new-message notification without sender or room details.")
        }
    ]

    Column {
        id: contentColumn
        width: root.width
        spacing: units.gu(2)

        Text {
            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
            width: parent.width
            text: qsTranslate("NotificationSettingsPage", "Notification delivery")
            color: root.primaryText
            font.pixelSize: units.gu(2.2)
            font.bold: true
            wrapMode: Text.WordWrap
        }

        SearchableSetting {
            width: parent.width
            searchManager: root.searchManager
            registerDefinition: false
            settingId: "notifications.push"
            Rectangle {
            width: parent.width
            height: pushContent.height + units.gu(3)
            radius: units.gu(1)
            color: root.panelColor
            border.width: units.dp(1)
            border.color: root.themeManager ? root.themeManager.values["settings.card_border"] : "#344653"

            Column {
                id: pushContent
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: units.gu(1.5)
                spacing: units.gu(0.6)

                Row {
                    width: parent.width
                    spacing: units.gu(1)

                    Column {
                        width: parent.width - pushSwitch.width - units.gu(1)
                        spacing: units.gu(0.3)

                        Text {
                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                            width: parent.width
                            text: qsTranslate("NotificationSettingsPage", "Push notifications")
                            color: root.primaryText
                            font.pixelSize: units.gu(1.8)
                            font.bold: true
                            wrapMode: Text.WordWrap
                        }

                        Text {
                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                            width: parent.width
                            text: qsTranslate("NotificationSettingsPage", "Allow the Matrix server to send notifications through the Ubuntu push service, including when Astro is in the background or closed.")
                            color: root.secondaryText
                            font.pixelSize: units.gu(1.5)
                            wrapMode: Text.WordWrap
                        }
                    }

                    Switch {
                        id: pushSwitch
                        checked: root.notificationPreferences.pushNotificationsEnabled

                        onCheckedChanged: {
                            if (root.notificationPreferences
                                    && checked !== root.notificationPreferences.pushNotificationsEnabled) {
                                root.notificationPreferences.pushNotificationsEnabled = checked

                                if (root.backend)
                                    root.backend.setPushNotificationsEnabled(checked)
                            }
                        }
                    }
                }
            }
        
            }
        }

        SearchableSetting {
            width: parent.width
            searchManager: root.searchManager
            registerDefinition: false
            settingId: "notifications.banners"
            Rectangle {
            width: parent.width
            height: bannerContent.height + units.gu(3)
            radius: units.gu(1)
            color: root.panelColor
            border.width: units.dp(1)
            border.color: root.themeManager ? root.themeManager.values["settings.card_border"] : "#344653"

            Column {
                id: bannerContent
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: units.gu(1.5)
                spacing: units.gu(0.6)

                Row {
                    width: parent.width
                    spacing: units.gu(1)

                    Column {
                        width: parent.width - bannerSwitch.width - units.gu(1)
                        spacing: units.gu(0.3)

                        Text {
                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                            width: parent.width
                            text: qsTranslate("NotificationSettingsPage", "Banner notifications")
                            color: root.primaryText
                            font.pixelSize: units.gu(1.8)
                            font.bold: true
                            wrapMode: Text.WordWrap
                        }

                        Text {
                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                            width: parent.width
                            text: qsTranslate("NotificationSettingsPage", "Show notification banners inside Astro while you are using the app.")
                            color: root.secondaryText
                            font.pixelSize: units.gu(1.5)
                            wrapMode: Text.WordWrap
                        }
                    }

                    Switch {
                        id: bannerSwitch
                        checked: root.notificationPreferences.bannerNotificationsEnabled

                        onCheckedChanged: {
                            if (root.notificationPreferences
                                    && checked !== root.notificationPreferences.bannerNotificationsEnabled) {
                                root.notificationPreferences.bannerNotificationsEnabled = checked
                            }
                        }
                    }
                }
            }
        
            }
        }

        Text {
            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
            width: parent.width
            text: qsTranslate("NotificationSettingsPage", "These controls are independent: Turning them off does not stop Astro from syncing or prevent messages from arriving.")
            color: root.secondaryText
            font.pixelSize: units.gu(1.5)
            wrapMode: Text.WordWrap
        }

        Text {
            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
            width: parent.width
            text: qsTranslate("NotificationSettingsPage", "Incoming call notifications")
            color: root.primaryText
            font.pixelSize: units.gu(2.2)
            font.bold: true
            wrapMode: Text.WordWrap
        }

        SearchableSetting {
            width: parent.width
            searchManager: root.searchManager
            registerDefinition: false
            settingId: "notifications.callerName"
            Rectangle {
            width: parent.width
            height: callerNameContent.height + units.gu(3)
            radius: units.gu(1)
            color: root.panelColor
            border.width: units.dp(1)
            border.color: root.themeManager ? root.themeManager.values["settings.card_border"] : "#344653"

            Column {
                id: callerNameContent
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: units.gu(1.5)
                spacing: units.gu(0.6)

                Row {
                    width: parent.width
                    spacing: units.gu(1)

                    Column {
                        width: parent.width - callerNameSwitch.width - units.gu(1)
                        spacing: units.gu(0.3)

                        Text {
                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                            width: parent.width
                            text: qsTranslate("NotificationSettingsPage", "Show caller name")
                            color: root.primaryText
                            font.pixelSize: units.gu(1.8)
                            font.bold: true
                            wrapMode: Text.WordWrap
                        }

                        Text {
                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                            width: parent.width
                            text: qsTranslate("NotificationSettingsPage", "Include the verified caller's Matrix display name in incoming-call push notifications. Room names and message contents are never included.")
                            color: root.secondaryText
                            font.pixelSize: units.gu(1.5)
                            wrapMode: Text.WordWrap
                        }
                    }

                    Switch {
                        id: callerNameSwitch
                        checked: root.notificationPreferences.showCallerNameInCallNotifications

                        onCheckedChanged: {
                            if (root.notificationPreferences
                                    && checked !== root.notificationPreferences.showCallerNameInCallNotifications) {
                                root.notificationPreferences.showCallerNameInCallNotifications = checked
                                if (root.backend)
                                    root.backend.setPushShowCallerName(checked)
                            }
                        }
                    }
                }
            }
        
            }
        }

        Text {
            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
            width: parent.width
            text: qsTranslate("NotificationSettingsPage", "Notification privacy")
            color: root.primaryText
            font.pixelSize: units.gu(2.2)
            font.bold: true
            wrapMode: Text.WordWrap
        }

        Text {
            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
            width: parent.width
            text: qsTranslate("NotificationSettingsPage", "Choose how much information Astro includes in message notifications. This controls the information intended for push notifications as well as notification previews.")
            color: root.secondaryText
            font.pixelSize: units.gu(1.6)
            wrapMode: Text.WordWrap
        }

        SearchableSetting {
            width: parent.width
            searchManager: root.searchManager
            registerDefinition: false
            settingId: "notifications.privacy"
            Repeater {
            model: root.privacyOptions

            delegate: Rectangle {
                width: contentColumn.width
                height: optionContent.height + units.gu(3)
                radius: units.gu(1)
                color: root.notificationPreferences.privacyLevel === modelData.value
                       ? root.raisedColor : root.panelColor

                border.width: root.notificationPreferences.privacyLevel === modelData.value
                              ? units.dp(2) : units.dp(1)
                border.color: root.notificationPreferences.privacyLevel === modelData.value
                              ? root.accentColor : root.themeManager ? root.themeManager.values["settings.card_border"] : "#344653"

                Column {
                    id: optionContent
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: units.gu(1.5)
                    spacing: units.gu(0.7)

                    Row {
                        width: parent.width
                        spacing: units.gu(1)

                        Text {
                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                            width: parent.width - selectedIndicator.width - units.gu(1)
                            text: modelData.title
                            color: root.primaryText
                            font.pixelSize: units.gu(1.8)
                            font.bold: true
                            wrapMode: Text.WordWrap
                        }

                        Text {
                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                            id: selectedIndicator
                            text: root.notificationPreferences.privacyLevel === modelData.value
                                  ? "✓" : ""
                            color: root.accentColor
                            font.pixelSize: units.gu(2)
                            font.bold: true
                        }
                    }

                    Text {
                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                        width: parent.width
                        text: modelData.description
                        color: root.secondaryText
                        font.pixelSize: units.gu(1.5)
                        wrapMode: Text.WordWrap
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        root.notificationPreferences.privacyLevel = modelData.value
                      if (root.backend)
                          root.backend.setPushPrivacyLevel(modelData.value)
                    }
                }
            }
        
            }
        }

        Rectangle {
            width: parent.width
            height: privacyNote.height + units.gu(3)
            radius: units.gu(1)
            color: root.themeManager ? root.themeManager.values["settings.card_background"] : "#192630"

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                id: privacyNote
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: units.gu(1.5)

                text: qsTranslate("NotificationSettingsPage", "Privacy note: Room IDs and sender information are metadata, but they can still reveal who you communicate with. Full message previews may expose private conversations on your lock screen or to the push service.")
                color: root.secondaryText
                font.pixelSize: units.gu(1.4)
                wrapMode: Text.WordWrap
            }
        }
    }
}
