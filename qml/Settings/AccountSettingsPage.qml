import QtQuick 2.7
import Lomiri.Components 1.3
import Qt.labs.settings 1.0

Item {
    id: root
    property var backend
    property var themeManager
    property var accounts: []
    property var authenticationStates: ({})
    property string activeAccountId: ""
    property string primaryAccountId: ""
    property string pendingPrimaryAccountId: ""
    property string accountError: ""
    property string reauthenticationError: ""
    property string pendingRemovalAccountId: ""
    property bool addAccountExpanded: false
    property bool addingAccount: false
    property var accountProfiles: ({})
    property var pendingProfileAccountIds: []

    readonly property color primaryText: themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color secondaryText: themeManager ? themeManager.values["text.secondary"] : "#A8B7C5"
    readonly property color surfaceColor: themeManager ? themeManager.values["background.surface"] : "#1b2935"

    Settings {
        id: accountSettings
        category: "AstroMatrixAccounts"
        property string primaryAccountId: ""
        property string accountProfilesJson: "{}"
        // "last" follows the last active account; "primary" always starts
        // with the account designated by the user's PRIMARY section.
        property string startupAccountMode: "last"
    }



    function loadAccountProfiles() {
        try {
            var parsed = JSON.parse(accountSettings.accountProfilesJson || "{}")
            root.accountProfiles = parsed && typeof parsed === "object" ? parsed : ({})
        } catch (e) {
            root.accountProfiles = ({})
        }
    }


    function pruneAccountProfiles(registeredIds) {
        var updated = {}
        for (var key in root.accountProfiles) {
            if (registeredIds.indexOf(key) >= 0)
                updated[key] = root.accountProfiles[key]
        }
        root.accountProfiles = updated
        accountSettings.accountProfilesJson = JSON.stringify(updated)
    }

    function profileFor(accountId) {
        return root.accountProfiles[accountId] || ({})
    }

    function saveProfile(accountId, profile) {
        if (!accountId || !profile)
            return
        var updated = {}
        for (var key in root.accountProfiles)
            updated[key] = root.accountProfiles[key]
        updated[accountId] = profile
        root.accountProfiles = updated
        accountSettings.accountProfilesJson = JSON.stringify(updated)
    }

    function requestActiveAccountProfile() {
        if (root.backend && root.activeAccountId) {
            var pending = root.pendingProfileAccountIds.slice(0)
            pending.push(root.activeAccountId)
            root.pendingProfileAccountIds = pending
            root.backend.refreshMatrixAccountProfile()
        }
    }

    function updateActiveAccountProfile(accountId, json, error) {
        if (!accountId || error || !json)
            return
        try {
            var profile = JSON.parse(json)
            var previous = root.profileFor(accountId)
            var next = {
                user_id: profile.user_id || previous.user_id || "",
                display_name: profile.display_name || "",
                avatar_url: profile.avatar_url || "",
                avatar_data: previous.avatar_url === (profile.avatar_url || "")
                    ? (previous.avatar_data || "") : ""
            }
            root.saveProfile(accountId, next)
            if (next.avatar_url && !next.avatar_data && root.backend)
                root.backend.requestSenderAvatar("account-list-avatar:" + accountId, next.avatar_url)
        } catch (e) {
            console.warn("ASTRO_ACCOUNTS: could not parse account profile", e)
        }
    }

    function updateAccountAvatar(requestKey, dataUrl) {
        var prefix = "account-list-avatar:"
        if (requestKey.indexOf(prefix) !== 0 || !dataUrl)
            return
        var accountId = requestKey.substring(prefix.length)
        var profile = root.profileFor(accountId)
        if (!profile.avatar_url)
            return
        root.saveProfile(accountId, {
            user_id: profile.user_id || "",
            display_name: profile.display_name || "",
            avatar_url: profile.avatar_url,
            avatar_data: dataUrl
        })
    }

    function refreshAccounts() {
        if (!backend) {
            console.warn("ASTRO_ACCOUNTS: backend is not assigned to AccountSettingsPage")
            return
        }
        console.info("ASTRO_ACCOUNTS: requesting registered account list")
        backend.refreshMatrixAccounts()
    }

    Connections {
        target: root.backend
        function onMatrixAccountsRetrieved(json, error) {
            console.info("ASTRO_ACCOUNTS: account list response", json, error)
            if (error) {
                root.accountError = error
                return
            }
            try {
                var result = JSON.parse(json)
                root.accounts = result.account_ids || []
                root.authenticationStates = result.authentication_states || ({})
                root.pruneAccountProfiles(root.accounts)
                root.activeAccountId = result.active_account_id || ""
                if (root.accounts.indexOf(accountSettings.primaryAccountId) >= 0) {
                    root.primaryAccountId = accountSettings.primaryAccountId
                } else {
                    root.primaryAccountId = root.activeAccountId || (root.accounts.length ? root.accounts[0] : "")
                    accountSettings.primaryAccountId = root.primaryAccountId
                }
                root.accountError = ""
                if (root.pendingProfileAccountIds.length === 0 && !root.profileFor(root.activeAccountId).user_id)
                    root.requestActiveAccountProfile()
                if (Number(root.authenticationStates[root.activeAccountId] || 0) === 0)
                    root.reauthenticationError = ""
            } catch (e) {
                root.accountError = qsTranslate("AccountSettingsPage", "Could not read account list.")
            }
        }
        function onMatrixActiveAccountChanged(accountId, error) {
            if (error) {
                root.accountError = error
                root.addingAccount = false
                root.pendingPrimaryAccountId = ""
                return
            }
            if (root.pendingPrimaryAccountId === accountId) {
                accountSettings.primaryAccountId = accountId
                root.primaryAccountId = accountId
                root.pendingPrimaryAccountId = ""
            }
            root.activeAccountId = accountId
            root.requestActiveAccountProfile()
            if (root.addingAccount) {
                root.addingAccount = false
                root.addAccountExpanded = false
                usernameField.text = ""
                passwordField.text = ""
            }
            root.refreshAccounts()
        }
        function onMatrixAccountReauthenticationFinished(accountId, error) {
            if (error) {
                root.reauthenticationError = error
                return
            }
            root.reauthenticationError = ""
            root.accountError = ""
            root.refreshAccounts()
        }
        function onMatrixLoginSucceeded() {
            root.refreshAccounts()
        }
        function onMatrixSessionRestored(restored) {
            root.refreshAccounts()
        }
        function onMatrixAccountProfileRetrieved(json, error) {
            var pending = root.pendingProfileAccountIds.slice(0)
            var accountId = pending.length ? pending.shift() : root.activeAccountId
            root.pendingProfileAccountIds = pending
            root.updateActiveAccountProfile(accountId, json, error)
        }
        function onSenderAvatarRetrieved(requestKey, dataUrl) {
            root.updateAccountAvatar(requestKey, dataUrl)
        }

    }

    // SettingsPage injects the backend after the Loader creates this page.
    // Refresh again when that happens, otherwise the initial request is skipped.
    Timer {
        id: reauthenticationPollTimer
        interval: 3000
        repeat: true
        running: root.backend !== null && root.backend !== undefined
        onTriggered: root.refreshAccounts()
    }

    onBackendChanged: refreshAccounts()
    Component.onCompleted: {
        loadAccountProfiles()
        refreshAccounts()
    }

    Flickable {
        anchors.fill: parent
        contentHeight: contentColumn.implicitHeight
        clip: true

        Column {
            id: contentColumn
            width: parent.width
            spacing: units.gu(2)

            Row {
                width: parent.width
                height: units.gu(6)
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTranslate("AccountSettingsPage", "Signed-in accounts")
                    color: root.primaryText
                    fontSize: "large"
                }
                Item { width: units.gu(1); height: 1 }
                Button {
                    anchors.verticalCenter: parent.verticalCenter
                    width: units.gu(5)
                    height: units.gu(5)
                    text: "+"
                    color: root.themeManager
                        ? root.themeManager.values["settings.button_primary"] : "#8069C4"
                    onClicked: {
                        root.addAccountExpanded = !root.addAccountExpanded
                        root.accountError = ""
                    }
                }
            }

            Label {
                width: parent.width
                text: qsTranslate("AccountSettingsPage", "Start Astro with")
                color: root.primaryText
                font.bold: true
            }

            Row {
                width: parent.width
                spacing: units.gu(1)

                Repeater {
                    model: [
                        { label: qsTranslate("AccountSettingsPage", "Primary account"), mode: "primary" },
                        { label: qsTranslate("AccountSettingsPage", "Last used account"), mode: "last" }
                    ]

                    delegate: Rectangle {
                        width: (parent.width - units.gu(1)) / 2
                        height: units.gu(5)
                        radius: units.gu(1)
                        color: accountSettings.startupAccountMode === modelData.mode
                            ? (root.themeManager ? root.themeManager.values["settings.button_primary"] : "#8069C4")
                            : root.surfaceColor
                        border.width: units.dp(1)
                        border.color: accountSettings.startupAccountMode === modelData.mode
                            ? (root.themeManager ? root.themeManager.values["components.accent"] : "#8069C4")
                            : (root.themeManager ? root.themeManager.values["background.border"] : root.secondaryText)

                        Label {
                            anchors.fill: parent
                            anchors.margins: units.gu(0.5)
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            wrapMode: Text.WordWrap
                            text: modelData.label
                            color: accountSettings.startupAccountMode === modelData.mode
                                ? (root.themeManager ? root.themeManager.values["components.accent_text"] : "#FFFFFF")
                                : root.primaryText
                            font.bold: accountSettings.startupAccountMode === modelData.mode
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: accountSettings.startupAccountMode = modelData.mode
                        }
                    }
                }
            }

            Label {
                width: parent.width
                wrapMode: Text.WordWrap
                text: accountSettings.startupAccountMode === "primary"
                    ? qsTranslate("AccountSettingsPage", "Astro will open your PRIMARY account each time it starts.")
                    : qsTranslate("AccountSettingsPage", "Astro will reopen the account you were using when you last closed it.")
                color: root.secondaryText
                fontSize: "small"
            }

            Label {
                width: parent.width
                text: qsTranslate("AccountSettingsPage", "PRIMARY")
                color: root.primaryText
                fontSize: "large"
                font.bold: true
            }

            Repeater {
                model: root.accounts.filter(function(id) { return id === root.primaryAccountId })
                delegate: Rectangle {
                    width: contentColumn.width
                    height: units.gu(8)
                    radius: units.gu(1)
                    color: root.surfaceColor
                    border.width: accountId === root.activeAccountId ? units.dp(2) : 0
                    border.color: root.themeManager ? root.themeManager.values["components.accent"] : "#8069C4"
                    property string accountId: modelData

                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (root.backend && accountId !== root.activeAccountId)
                                root.backend.switchMatrixAccount(accountId)
                        }
                    }

                    Row {
                        anchors.fill: parent
                        anchors.margins: units.gu(1)
                        spacing: units.gu(1)

                        Rectangle {
                            width: units.gu(6)
                            height: width
                            radius: width / 2
                            anchors.verticalCenter: parent.verticalCenter
                            color: root.themeManager ? root.themeManager.values["components.accent"] : "#8069C4"
                            clip: true
                            Image {
                                anchors.fill: parent
                                source: root.profileFor(accountId).avatar_data || ""
                                fillMode: Image.PreserveAspectCrop
                                visible: source !== ""
                                asynchronous: true
                            }
                            Text {
                                anchors.centerIn: parent
                                text: {
                                    var profile = root.profileFor(accountId)
                                    var name = profile.display_name || profile.user_id || accountId
                                    return name.length ? name.charAt(0).toUpperCase() : "?"
                                }
                                color: root.themeManager ? root.themeManager.values["components.accent_text"] : "#FFFFFF"
                                font.pixelSize: units.gu(2.5)
                                font.bold: true
                                visible: !root.profileFor(accountId).avatar_data
                            }
                        }

                        Column {
                            width: parent.width - units.gu(17)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: units.gu(0.2)
                            Label {
                                width: parent.width
                                text: root.profileFor(accountId).display_name || root.profileFor(accountId).user_id || accountId
                                color: root.primaryText
                                elide: Text.ElideMiddle
                            }
                            Label {
                                width: parent.width
                                visible: !!root.profileFor(accountId).user_id && root.profileFor(accountId).user_id !== root.profileFor(accountId).display_name
                                text: root.profileFor(accountId).user_id || ""
                                color: root.secondaryText
                                fontSize: "x-small"
                                elide: Text.ElideMiddle
                            }
                        }

                        Label {
                            text: qsTranslate("AccountSettingsPage", "ACTIVE")
                            visible: accountId === root.activeAccountId
                            color: root.themeManager ? root.themeManager.values["components.accent"] : "#8069C4"
                            fontSize: "x-small"
                            font.bold: true
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Label {
                            text: qsTranslate("AccountSettingsPage", "EXPIRED")
                            visible: Number(root.authenticationStates[accountId] || 0) > 0
                            color: "#D99A35"
                            fontSize: "x-small"
                            font.bold: true
                            anchors.verticalCenter: parent.verticalCenter
                        }


                        Label {
                            text: "🗑️"
                            fontSize: "large"
                            anchors.verticalCenter: parent.verticalCenter
                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    root.pendingRemovalAccountId = accountId

                                }
                            }
                        }
                    }
                }
            }

            Label {
                width: parent.width
                text: qsTranslate("AccountSettingsPage", "OTHER")
                color: root.primaryText
                fontSize: "large"
                font.bold: true
                visible: root.accounts.some(function(id) { return id !== root.primaryAccountId })
            }

            Repeater {
                model: root.accounts.filter(function(id) { return id !== root.primaryAccountId })
                delegate: Rectangle {
                    width: contentColumn.width
                    height: units.gu(8)
                    radius: units.gu(1)
                    color: root.surfaceColor
                    border.width: accountId === root.activeAccountId ? units.dp(2) : 0
                    border.color: root.themeManager ? root.themeManager.values["components.accent"] : "#8069C4"
                    property string accountId: modelData

                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (root.backend)
                                root.backend.switchMatrixAccount(accountId)
                        }
                    }

                    Row {
                        anchors.fill: parent
                        anchors.margins: units.gu(1)
                        spacing: units.gu(1)

                        Rectangle {
                            width: units.gu(6)
                            height: width
                            radius: width / 2
                            anchors.verticalCenter: parent.verticalCenter
                            color: root.themeManager ? root.themeManager.values["components.accent"] : "#8069C4"
                            clip: true
                            Image {
                                anchors.fill: parent
                                source: root.profileFor(accountId).avatar_data || ""
                                fillMode: Image.PreserveAspectCrop
                                visible: source !== ""
                                asynchronous: true
                            }
                            Text {
                                anchors.centerIn: parent
                                text: {
                                    var profile = root.profileFor(accountId)
                                    var name = profile.display_name || profile.user_id || accountId
                                    return name.length ? name.charAt(0).toUpperCase() : "?"
                                }
                                color: root.themeManager ? root.themeManager.values["components.accent_text"] : "#FFFFFF"
                                font.pixelSize: units.gu(2.5)
                                font.bold: true
                                visible: !root.profileFor(accountId).avatar_data
                            }
                        }

                        Column {
                            width: parent.width - units.gu(23)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: units.gu(0.2)
                            Label {
                                width: parent.width
                                text: root.profileFor(accountId).display_name || root.profileFor(accountId).user_id || accountId
                                color: root.primaryText
                                elide: Text.ElideMiddle
                            }
                            Label {
                                width: parent.width
                                visible: !!root.profileFor(accountId).user_id && root.profileFor(accountId).user_id !== root.profileFor(accountId).display_name
                                text: root.profileFor(accountId).user_id || ""
                                color: root.secondaryText
                                fontSize: "x-small"
                                elide: Text.ElideMiddle
                            }
                        }

                        Label {
                            text: qsTranslate("AccountSettingsPage", "ACTIVE")
                            visible: accountId === root.activeAccountId
                            color: root.themeManager ? root.themeManager.values["components.accent"] : "#8069C4"
                            fontSize: "x-small"
                            font.bold: true
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Label {
                            text: "⭐"
                            fontSize: "large"
                            anchors.verticalCenter: parent.verticalCenter
                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    root.pendingPrimaryAccountId = accountId
                                    if (root.backend)
                                        root.backend.switchMatrixAccount(accountId)
                                }
                            }
                        }

                        Label {
                            text: "🗑️"
                            fontSize: "large"
                            anchors.verticalCenter: parent.verticalCenter
                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    root.pendingRemovalAccountId = accountId

                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                width: parent.width
                visible: Number(root.authenticationStates[root.activeAccountId] || 0) > 0
                height: visible ? recoveryColumn.implicitHeight + units.gu(4) : 0
                radius: units.gu(2)
                color: root.surfaceColor
                border.width: units.dp(1)
                border.color: "#D99A35"

                Column {
                    id: recoveryColumn
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: units.gu(2)
                    spacing: units.gu(1)

                    Label {
                        width: parent.width
                        text: qsTranslate("AccountSettingsPage", "Matrix session expired")
                        color: root.primaryText
                        fontSize: "large"
                    }
                    Label {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        color: root.secondaryText
                        text: Number(root.authenticationStates[root.activeAccountId] || 0) === 1
                            ? qsTranslate("AccountSettingsPage", "The homeserver requires you to sign in again. Astro will keep this device ID and its encryption keys.")
                            : qsTranslate("AccountSettingsPage", "The homeserver invalidated this device session. Astro will create a new device and will not reuse the old device’s encryption keys. Some encrypted history may need recovery from another verified device.")
                    }
                    TextField {
                        id: reauthenticationPasswordField
                        width: parent.width
                        placeholderText: qsTranslate("AccountSettingsPage", "Matrix account password")
                        echoMode: TextInput.Password
                    }
                    Button {
                        width: parent.width
                        text: qsTranslate("AccountSettingsPage", "Sign in again")
                        color: root.themeManager
                            ? root.themeManager.values["settings.button_primary"] : "#8069C4"
                        enabled: reauthenticationPasswordField.text.length > 0
                            && root.activeAccountId.length > 0
                        onClicked: {
                            root.accountError = ""
                            root.reauthenticationError = ""
                            root.backend.reauthenticateMatrixAccount(
                                root.activeAccountId,
                                reauthenticationPasswordField.text
                            )
                            reauthenticationPasswordField.text = ""
                        }
                    }
                    Label {
                        width: parent.width
                        visible: root.reauthenticationError.length > 0
                        text: root.reauthenticationError
                        color: "#D9534F"
                        wrapMode: Text.WordWrap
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
                visible: root.addAccountExpanded
                height: visible ? units.gu(27) : 0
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
                        id: usernameField
                        width: parent.width
                        placeholderText: qsTranslate("AccountSettingsPage", "username:homeserver.org")
                    }
                    TextField {
                        id: passwordField
                        width: parent.width
                        placeholderText: qsTranslate("AccountSettingsPage", "Password")
                        echoMode: TextInput.Password
                    }
                    Button {
                        text: qsTranslate("AccountSettingsPage", "Sign in and add account")
                        color: root.themeManager
                            ? root.themeManager.values["settings.button_primary"] : "#8069C4"
                        enabled: usernameField.text.indexOf(":") > 0 && usernameField.text.lastIndexOf(":") < usernameField.text.length - 1 && passwordField.text.length > 0
                        onClicked: {
                            var login = usernameField.text.trim()
                            var separator = login.lastIndexOf(":")
                            var username = login.substring(0, separator)
                            var homeserver = login.substring(separator + 1)
                            if (username.charAt(0) === "@")
                                username = username.substring(1)
                            root.addingAccount = true
                            root.accountError = ""
                            root.backend.addMatrixAccount("https://" + homeserver, username, passwordField.text)
                            passwordField.text = ""
                        }
                    }
                }
            }

            Label {
                width: parent.width
                visible: root.accountError.length > 0
                text: root.accountError
                color: "#D9534F"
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
