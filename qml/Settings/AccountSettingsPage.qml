import QtQuick 2.7
import Lomiri.Components 1.3

Item {
    id: root
    property var backend
    property var themeManager

    readonly property color primaryText: themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color secondaryText: themeManager ? themeManager.values["text.secondary"] : "#A8B7C5"
    readonly property color surfaceColor: themeManager ? themeManager.values["background.surface"] : "#1b2935"

    Column {
        anchors.fill: parent
        spacing: units.gu(2)

        Rectangle {
            width: parent.width
            height: units.gu(15)
            radius: units.gu(2)
            color: root.surfaceColor

            Column {
                anchors.fill: parent
                anchors.margins: units.gu(2)
                spacing: units.gu(1)

                Label {
                    text: qsTranslate("AccountSettingsPage", "Matrix session")
                    color: root.primaryText
                    fontSize: "large"
                }
                Label {
                    width: parent.width
                    text: qsTranslate("AccountSettingsPage", "Manage your signed-in Matrix session here. Profile details such as your display name, avatar, pronouns and description are now in Profile.")
                    color: root.secondaryText
                    wrapMode: Text.WordWrap
                }
                Button {
                    text: qsTranslate("AccountSettingsPage", "Log out of Matrix")
                    color: UbuntuColors.orange
                    onClicked: {
                        if (root.backend)
                            root.backend.logoutMatrix()
                    }
                }
            }
        }

        Label {
            width: parent.width
            text: qsTranslate("AccountSettingsPage", "Logging out ends your current Matrix session. Your encrypted local storage remains available.")
            color: root.secondaryText
            wrapMode: Text.WordWrap
        }
    }
}
