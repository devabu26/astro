import QtQuick 2.7
import Lomiri.Components 1.3

Item {
    id: root
    property var backend
    property var themeManager
    property var accounts: []
    property string activeAccountId: ""
    property string accountError: ""
    property string pendingRemovalAccountId: ""

    readonly property color primaryText: themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color secondaryText: themeManager ? themeManager.values["text.secondary"] : "#A8B7C5"
    readonly property color surfaceColor: themeManager ? themeManager.values["background.surface"] : "#1b2935"

    function refreshAccounts() {
        if (backend)
            backend.refreshMatrixAccounts()
    }

    Connections {
        target: root.backend
        function onMatrixAccountsRetrieved(json, error) {
            if (error) {
                root.accountError = error
                return
            }
            try {
                var result = JSON.parse(json)
                root.accounts = result.account_ids || []
                root.activeAccountId = result.active_account_id || ""
                root.accountError = ""
            } catch (e) {
                root.accountError = qsTranslate("AccountSettingsPage", "Could not read account list.")
            }
        }
        function onMatrixActiveAccountChanged(accountId, error) {
            if (error) {
                root.accountError = error
                return
            }
            root.activeAccountId = accountId
            root.refreshAccounts()
        }
        function onMatrixLoginSucceeded() {
            root.refreshAccounts()
        }
        function onMatrixSessionRestored(restored) {
            root.refreshAccounts()
        }
    }

    Component.onCompleted: refreshAccounts()

    Flickable {
        anchors.fill: parent
        contentHeight: contentColumn.height
        clip: true

        Column {
            id: contentColumn
            width: parent.width
            spacing: units.gu(2)

            Rectangle {
                width: parent.width
                height: units.gu(11)
                radius: units.gu(2)
                color: root.surfaceColor
                Column {
                    anchors.fill: parent
                    anchors.margins: units.gu(2)
                    spacing: units.gu(1)
                    Label {
                        text: qsTranslate("AccountSettingsPage", "Matrix accounts")
                        color: root.primaryText
                        fontSize: "large"
                    }
                    Label {
                        width: parent.width
                        text: qsTranslate("AccountSettingsPage", "Add multiple Matrix accounts and switch between their separate sessions. Profile details remain in Profile settings.")
                        color: root.secondaryText
                        wrapMode: Text.WordWrap
                    }
                }
            }

            Label {
                text: qsTranslate("AccountSettingsPage", "Signed-in accounts")
                color: root.primaryText
                fontSize: "large"
            }

            Repeater {
                model: root.accounts
                delegate: Rectangle {
                    width: contentColumn.width
                    height: units.gu(8)
                    radius: units.gu(1)
                    color: root.surfaceColor
                    property string accountId: modelData
                    Row {
                        anchors.fill: parent
                        anchors.margins: units.gu(1)
                        spacing: units.gu(1)
                        Column {
                            width: parent.width - units.gu(18)
                            anchors.verticalCenter: parent.verticalCenter
                            Label {
                                width: parent.width
                                text: accountId
                                color: root.primaryText
                                elide: Text.ElideMiddle
                            }
                            Label {
                                text: accountId === root.activeAccountId
                                    ? qsTranslate("AccountSettingsPage", "Active account")
                                    : qsTranslate("AccountSettingsPage", "Saved account")
                                color: root.secondaryText
                                fontSize: "small"
                            }
                        }
                        Button {
                            text: accountId === root.activeAccountId
                                ? qsTranslate("AccountSettingsPage", "Active")
                                : qsTranslate("AccountSettingsPage", "Switch")
                            enabled: accountId !== root.activeAccountId
                            anchors.verticalCenter: parent.verticalCenter
                            onClicked: root.backend.switchMatrixAccount(accountId)
                        }
                        Button {
                            text: qsTranslate("AccountSettingsPage", "Remove")
                            color: UbuntuColors.red
                            anchors.verticalCenter: parent.verticalCenter
                            onClicked: {
                                root.pendingRemovalAccountId = accountId
                                removeAccountDialog.show()
                            }
                        }
                    }
                }
            }

            Label {
                width: parent.width
                visible: root.accounts.length === 0
                text: qsTranslate("AccountSettingsPage", "No Matrix accounts are currently registered.")
                color: root.secondaryText
                wrapMode: Text.WordWrap
            }

            Rectangle {
                width: parent.width
                height: units.gu(31)
                radius: units.gu(2)
                color: root.surfaceColor
                Column {
                    anchors.fill: parent
                    anchors.margins: units.gu(2)
                    spacing: units.gu(1)
                    Label {
                        text: qsTranslate("AccountSettingsPage", "Add an account")
                        color: root.primaryText
                        fontSize: "large"
                    }
                    TextField {
                        id: homeserverField
                        width: parent.width
                        placeholderText: qsTranslate("AccountSettingsPage", "Homeserver (e.g. https://matrix.org)")
                    }
                    TextField {
                        id: usernameField
                        width: parent.width
                        placeholderText: qsTranslate("AccountSettingsPage", "Username or Matrix ID")
                    }
                    TextField {
                        id: passwordField
                        width: parent.width
                        placeholderText: qsTranslate("AccountSettingsPage", "Password")
                        echoMode: TextInput.Password
                    }
                    Button {
                        text: qsTranslate("AccountSettingsPage", "Sign in and add account")
                        color: UbuntuColors.blue
                        enabled: homeserverField.text.length > 0 && usernameField.text.length > 0 && passwordField.text.length > 0
                        onClicked: {
                            root.backend.addMatrixAccount(homeserverField.text, usernameField.text, passwordField.text)
                            passwordField.text = ""
                        }
                    }
                }
            }

            Label {
                width: parent.width
                visible: root.accountError.length > 0
                text: root.accountError
                color: UbuntuColors.red
                wrapMode: Text.WordWrap
            }

            Label {
                width: parent.width
                text: qsTranslate("AccountSettingsPage", "Removing an account signs it out on the homeserver and deletes its locally stored Astro session data. Other devices remain signed in.")
                color: root.secondaryText
                wrapMode: Text.WordWrap
            }
        }
    }
    
    Rectangle {
        anchors.fill: parent
        visible: root.pendingRemovalAccountId.length > 0
        color: "#99000000"
        z: 100

        MouseArea {
            anchors.fill: parent
        }

        Rectangle {
            width: Math.min(parent.width - units.gu(6), units.gu(44))
            height: units.gu(30)
            anchors.centerIn: parent
            radius: units.gu(2)
            color: root.surfaceColor
            border.color: root.secondaryText
            border.width: 1

            Column {
                anchors.fill: parent
                anchors.margins: units.gu(3)
                spacing: units.gu(2)

                Label {
                    width: parent.width
                    text: qsTranslate("AccountSettingsPage", "Sign out and remove account?")
                    color: root.primaryText
                    fontSize: "large"
                    wrapMode: Text.WordWrap
                }

                Label {
                    width: parent.width
                    text: qsTranslate("AccountSettingsPage", "Astro will sign this device out of the Matrix account and delete its locally stored session data. Other devices will remain signed in.")
                    color: root.secondaryText
                    wrapMode: Text.WordWrap
                }

                Item {
                    width: parent.width
                    height: units.gu(1)
                }

                Button {
                    width: parent.width
                    text: qsTranslate("AccountSettingsPage", "Cancel")
                    onClicked: root.pendingRemovalAccountId = ""
                }

                Button {
                    width: parent.width
                    text: qsTranslate("AccountSettingsPage", "Sign out and remove")
                    color: UbuntuColors.red
                    onClicked: {
                        var accountId = root.pendingRemovalAccountId
                        root.pendingRemovalAccountId = ""
                        if (root.backend && accountId.length > 0)
                            root.backend.removeMatrixAccount(accountId)
                    }
                }
            }
        }
    }
}
