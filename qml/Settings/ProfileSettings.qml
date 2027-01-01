import QtQuick 2.7
import Lomiri.Components 1.3
import Lomiri.Content 1.1

Item {
    id: root

    property var searchManager

    // Boolean state
    property bool profileActionBusy: false
    property bool profileLoading: false
    property bool profileSaveQueueActive: false
    property var profileSaveQueue: []
    property int profileSaveQueueIndex: 0

    // String state
    property string displayNameDraft: ""
    property string pronounsDraft: ""
    property string matrixPronouns: ""
    property string descriptionDraft: ""
    property string matrixDescription: ""
    property string matrixAvatarData: ""
    property string matrixAvatarUri: ""
    property string matrixDisplayName: ""
    property string matrixUserId: ""
    property string pendingAvatarUrl: ""
    property string profileError: ""
    property string profileStatus: ""

    // Object references
    property var activeProfileTransfer: null
    property var backend
    property var themeManager

    function refreshAccountProfile() {
        if (!root.backend)
            return

        root.profileLoading = true
        root.profileError = ""
        root.backend.refreshMatrixAccountProfile()
    }

    function finishProfileAvatarTransfer() {
        var transfer = root.activeProfileTransfer
        root.activeProfileTransfer = null

        if (transfer && transfer.state !== ContentTransfer.Finalized)
            transfer.finalize()
    }

    function openAvatarPicker() {
        if (!root.backend || root.profileActionBusy ||
                root.matrixUserId === "" || root.activeProfileTransfer)
            return

        root.profileError = ""
        root.profileStatus = ""
        root.activeProfileTransfer = imageSourcePeer.request()
        if (!root.activeProfileTransfer)
            root.profileError = "Could not open the image picker."
    }

    function cancelAvatarPreview() {
        root.pendingAvatarUrl = ""
        root.profileStatus = ""
        root.finishProfileAvatarTransfer()
    }

    function confirmAvatarUpload() {
        if (!root.pendingAvatarUrl || !root.backend ||
                root.profileActionBusy)
            return

        root.profileError = ""
        root.profileStatus = qsTranslate("ProfileSettings", "Uploading profile picture…")
        root.profileActionBusy = true
        root.backend.uploadMatrixAccountAvatar(root.pendingAvatarUrl)
    }

    function saveAllProfileFields() {
        if (!root.backend || root.profileActionBusy || root.profileLoading)
            return

        var displayName = root.displayNameDraft.trim()
        if (displayName.length === 0) {
            root.profileError = qsTranslate("ProfileSettings", "Display name must not be empty.")
            root.profileStatus = ""
            return
        }
        if (root.descriptionDraft.length > 2000) {
            root.profileError = qsTranslate("ProfileSettings", "About me must be 2000 characters or fewer.")
            root.profileStatus = ""
            return
        }

        var queue = []
        if (displayName !== root.matrixDisplayName)
            queue.push({ action: "display-name", value: displayName })
        if (root.pronounsDraft.trim() !== root.matrixPronouns)
            queue.push({ action: "pronouns", value: root.pronounsDraft.trim() })
        if (root.descriptionDraft.trim() !== root.matrixDescription)
            queue.push({ action: "description", value: root.descriptionDraft.trim() })

        if (queue.length === 0) {
            root.profileStatus = qsTranslate("ProfileSettings", "No profile changes to save.")
            root.profileError = ""
            return
        }

        root.profileSaveQueue = queue
        root.profileSaveQueueIndex = 0
        root.profileSaveQueueActive = true
        root.profileActionBusy = true
        root.profileError = ""
        root.profileStatus = qsTranslate("ProfileSettings", "Saving profile changes…")
        root.saveNextProfileField()
    }

    function saveNextProfileField() {
        if (!root.profileSaveQueueActive || !root.backend)
            return
        if (root.profileSaveQueueIndex >= root.profileSaveQueue.length) {
            root.profileSaveQueueActive = false
            root.profileSaveQueue = []
            root.profileSaveQueueIndex = 0
            root.profileActionBusy = false
            root.profileStatus = qsTranslate("ProfileSettings", "All profile changes saved.")
            root.refreshAccountProfile()
            return
        }

        var item = root.profileSaveQueue[root.profileSaveQueueIndex]
        if (item.action === "display-name")
            root.backend.setMatrixAccountDisplayName(item.value)
        else if (item.action === "pronouns")
            root.backend.setMatrixAccountPronouns(item.value)
        else if (item.action === "description")
            root.backend.setMatrixAccountDescription(item.value)
    }

    function removeProfilePicture() {
        if (!root.backend || root.profileActionBusy || root.matrixAvatarUri === "")
            return

        root.profileError = ""
        root.profileStatus = "Removing profile picture…"
        root.profileActionBusy = true
        root.backend.removeMatrixAccountAvatar()
    }

    Component.onCompleted: refreshAccountProfile()

    onVisibleChanged: {
        if (visible)
            refreshAccountProfile()
    }

    Connections {
        target: root.backend

        onMatrixAccountProfileRetrieved: {
            root.profileLoading = false
            root.profileError = ""

            if (error !== "") {
                root.profileError = error
                return
            }

            try {
                var profile = JSON.parse(json || "{}")
                root.matrixUserId = profile.user_id || ""
                root.matrixDisplayName =
                    profile.display_name || root.matrixUserId
                root.displayNameDraft = root.matrixDisplayName
                root.matrixPronouns = profile.pronouns || ""
                root.pronounsDraft = root.matrixPronouns
                root.matrixDescription = profile.description || ""
                root.descriptionDraft = root.matrixDescription
                root.matrixAvatarUri = profile.avatar_url || ""
                root.matrixAvatarData = ""

                if (profile.avatar_url && root.backend)
                    root.backend.requestSenderAvatar(
                        "account-profile",
                        profile.avatar_url
                    )
            } catch (parseError) {
                root.profileError = "Could not read your Matrix account profile."
                console.warn("ASTRO: Could not parse Matrix account profile:", parseError)
            }
        }

        onMatrixAccountProfileChangeFinished: {
            root.profileActionBusy = false
            root.finishProfileAvatarTransfer()
            root.pendingAvatarUrl = ""

            if (error !== "") {
                root.profileError = error
                root.profileStatus = ""
                if (root.profileSaveQueueActive) {
                    root.profileSaveQueueActive = false
                    root.profileSaveQueue = []
                    root.profileSaveQueueIndex = 0
                    root.profileActionBusy = false
                }
                return
            }

            if (root.profileSaveQueueActive) {
                root.profileSaveQueueIndex += 1
                root.profileActionBusy = true
                root.saveNextProfileField()
                return
            }

            if (action === "display-name")
                root.profileStatus = "Display name updated."
            else if (action === "pronouns")
                root.profileStatus = qsTranslate("ProfileSettings", "Pronouns updated.")
            else if (action === "description")
                root.profileStatus = qsTranslate("ProfileSettings", "Description updated.")
            else if (action === "avatar")
                root.profileStatus = "Profile picture updated."
            else
                root.profileStatus = "Profile picture removed."

            root.refreshAccountProfile()
        }

        onSenderAvatarRetrieved: {
            if (requestKey === "account-profile")
                root.matrixAvatarData = dataUrl
        }

        onSenderAvatarFailed: {
            if (requestKey === "account-profile")
                root.matrixAvatarData = ""
        }

        onMatrixLogoutSucceeded: {
            root.matrixUserId = ""
            root.matrixDisplayName = ""
            root.displayNameDraft = ""
            root.pronounsDraft = ""
            root.matrixPronouns = ""
            root.descriptionDraft = ""
            root.matrixDescription = ""
            root.matrixAvatarUri = ""
            root.matrixAvatarData = ""
            root.pendingAvatarUrl = ""
            root.profileError = ""
            root.profileStatus = ""
        }

        onMatrixLoginSucceeded: root.refreshAccountProfile()
        onMatrixSessionRestored: {
            if (restored)
                root.refreshAccountProfile()
        }
        onStorageReadyChanged: {
            if (root.backend && root.backend.storageReady)
                root.refreshAccountProfile()
        }
    }

    Flickable {
        id: accountScroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: accountContent.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: accountContent
            width: accountScroll.width
            spacing: units.gu(2)

        Rectangle {
            width: parent.width
            height: Math.max(units.gu(17), accountProfileContent.height + units.gu(4))
            radius: units.gu(root.themeManager ? root.themeManager.values["components.corner_radius"] : 2)
            color: root.themeManager ? root.themeManager.values["background.surface"] : "#1b2935"

            Row {
                id: accountProfileContent
                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    margins: units.gu(2)
                }
                spacing: units.gu(2)

                SearchableSetting {
                    width: units.gu(12)
                    searchManager: root.searchManager
                    registerDefinition: false
                    settingId: "account.profilePicture"
                Item {
                    id: profileAvatar
                    width: units.gu(12)
                    height: width

                    Rectangle {
                        anchors.fill: parent
                        radius: root.themeManager && root.themeManager.values["avatars.radius"] === "square" ? 0
                              : root.themeManager && root.themeManager.values["avatars.radius"] === "rounded" ? units.gu(2)
                              : width / 2
                        color: root.themeManager ? root.themeManager.values["navigation.avatar_background"] : "#344451"
                        clip: true

                        Image {
                            anchors.fill: parent
                            source: root.matrixAvatarData
                            visible: source !== ""
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                        }

                        Label {
                            anchors.centerIn: parent
                            visible: root.matrixAvatarData === ""
                            text: root.matrixDisplayName.length > 0
                                  ? root.matrixDisplayName.charAt(0).toUpperCase()
                                  : "?"
                            color: root.themeManager ? root.themeManager.values["account.primary_action_text"] : "#FFFFFF"
                            fontSize: "x-large"
                        }
                    }

                    Rectangle {
                        width: units.gu(4)
                        height: width
                        radius: width / 2
                        anchors.left: parent.left
                        anchors.top: parent.top
                        color: root.themeManager ? root.themeManager.values["account.primary_action"] : "#A78BFA"
                        border.color: root.themeManager ? root.themeManager.values["account.primary_action_text"] : "#FFFFFF"
                        border.width: units.dp(1)
                        z: 2

                        Label {
                            anchors.centerIn: parent
                            text: "✏️"
                            fontSize: "large"
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: !root.profileActionBusy &&
                                     root.matrixUserId !== ""
                            onClicked: root.openAvatarPicker()
                        }
                    }

                    Rectangle {
                        width: units.gu(4)
                        height: width
                        radius: width / 2
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        color: root.themeManager ? root.themeManager.values["account.danger_action"] : "#D96B75"
                        border.color: root.themeManager ? root.themeManager.values["account.primary_action_text"] : "#FFFFFF"
                        border.width: units.dp(1)
                        visible: root.matrixAvatarUri !== ""
                        z: 2

                        Label {
                            anchors.centerIn: parent
                            text: "❌"
                            fontSize: "small"
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: !root.profileActionBusy &&
                                     root.matrixAvatarUri !== ""
                            onClicked: root.removeProfilePicture()
                        }
                    }
                }
                }

                Column {
                    width: parent.width - units.gu(14)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: units.gu(0.7)

                    Row {
                        width: parent.width
                        Label {
                            width: parent.width - units.gu(6)
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTranslate("ProfileSettings", "Matrix account")
                            color: root.themeManager ? root.themeManager.values["account.primary_action"] : "#A78BFA"
                            fontSize: "small"
                        }
                        Button {
                            width: units.gu(5)
                            height: units.gu(4)
                            text: "⟳"
                            color: root.themeManager ? root.themeManager.values["account.secondary_action"] : "#385267"
                            enabled: !root.profileLoading && !root.profileActionBusy
                            onClicked: root.refreshAccountProfile()
                        }
                    }

                    Label {
                        width: parent.width
                        text: root.matrixDisplayName !== ""
                              ? root.matrixDisplayName
                              : (root.profileLoading
                                 ? "Loading account…"
                                 : "Account profile unavailable")
                        color: root.themeManager ? root.themeManager.values["account.primary_action_text"] : "#FFFFFF"
                        fontSize: "large"
                        wrapMode: Text.WordWrap
                    }

                    Label {
                        width: parent.width
                        text: root.matrixUserId
                        color: root.themeManager ? root.themeManager.values["account.muted_text"] : "#91A4B5"
                        wrapMode: Text.WordWrap
                        visible: text !== ""
                    }

                    Label {
                        width: parent.width
                        text: root.profileError
                        color: root.themeManager ? root.themeManager.values["account.error_text"] : "#FF8585"
                        wrapMode: Text.WordWrap
                        visible: text !== ""
                    }

                    Label {
                        width: parent.width
                        text: root.profileStatus
                        color: root.themeManager ? root.themeManager.values["account.success_text"] : "#9BD6B0"
                        wrapMode: Text.WordWrap
                        visible: text !== ""
                    }

                }
            }
        }

        Label {
            text: qsTranslate("ProfileSettings", "PROFILE")
            color: root.themeManager ? root.themeManager.values["account.primary_action"] : "#A78BFA"
            fontSize: "small"
        }

        Label {
            text: qsTranslate("ProfileSettings", "Display name")
            color: root.themeManager ? root.themeManager.values["account.primary_action_text"] : "#FFFFFF"
        }

        SearchableSetting {
            width: parent.width
            searchManager: root.searchManager
            registerDefinition: false
            settingId: "account.displayName"
            Rectangle {
            width: parent.width
            height: units.gu(5)
            radius: units.gu(1)
            color: root.themeManager ? root.themeManager.values["background.surface_raised"] : "#223342"
            border.width: 1
            border.color: root.themeManager ? root.themeManager.values["components.border"] : "#30414E"

            TextInput {
                id: displayNameField
                anchors.fill: parent
                anchors.leftMargin: units.gu(1)
                anchors.rightMargin: units.gu(1)
                verticalAlignment: TextInput.AlignVCenter
                color: root.themeManager ? root.themeManager.values["text.primary"] : "#F4F6F8"
                selectionColor: root.themeManager ? root.themeManager.values["components.selection"] : "#477FA0"
                selectedTextColor: root.themeManager ? root.themeManager.values["text.primary"] : "#F4F6F8"
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                text: root.displayNameDraft
                enabled: !root.profileActionBusy && root.matrixUserId !== ""
                onTextChanged: root.displayNameDraft = text

                Text {
                    anchors.fill: parent
                    text: qsTranslate("ProfileSettings", "Your Matrix display name")
                    color: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    verticalAlignment: Text.AlignVCenter
                    visible: displayNameField.text.length === 0
                    enabled: false
                }
            }
        
            }
        }

        Label {
            text: qsTranslate("ProfileSettings", "Pronouns")
            color: root.themeManager ? root.themeManager.values["account.primary_action_text"] : "#FFFFFF"
        }

        SearchableSetting {
            width: parent.width
            searchManager: root.searchManager
            registerDefinition: false
            settingId: "account.pronouns"
            Rectangle {
                width: parent.width
                height: units.gu(5)
                radius: units.gu(1)
                color: root.themeManager ? root.themeManager.values["background.surface_raised"] : "#223342"
                border.width: 1
                border.color: root.themeManager ? root.themeManager.values["components.border"] : "#30414E"

                TextInput {
                    id: pronounsField
                    anchors.fill: parent
                    anchors.leftMargin: units.gu(1)
                    anchors.rightMargin: units.gu(1)
                    verticalAlignment: TextInput.AlignVCenter
                    color: root.themeManager ? root.themeManager.values["text.primary"] : "#F4F6F8"
                    selectionColor: root.themeManager ? root.themeManager.values["components.selection"] : "#477FA0"
                    selectedTextColor: root.themeManager ? root.themeManager.values["text.primary"] : "#F4F6F8"
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    text: root.pronounsDraft
                    enabled: !root.profileActionBusy && root.matrixUserId !== ""
                    onTextChanged: root.pronounsDraft = text
                    Text {
                        anchors.fill: parent
                        text: qsTranslate("ProfileSettings", "e.g. they/them")
                        color: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"
                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                        verticalAlignment: Text.AlignVCenter
                        visible: pronounsField.text.length === 0
                        enabled: false
                    }
                }
            }
        }

        Label {
            width: parent.width
            text: qsTranslate("ProfileSettings", "Leave pronouns empty and save to remove them from your Matrix profile.")
            color: root.themeManager ? root.themeManager.values["account.muted_text"] : "#91A4B5"
            wrapMode: Text.WordWrap
        }

        Label {
            text: qsTranslate("ProfileSettings", "About me")
            color: root.themeManager ? root.themeManager.values["account.primary_action_text"] : "#FFFFFF"
        }
        SearchableSetting {
            width: parent.width
            searchManager: root.searchManager
            registerDefinition: false
            settingId: "account.description"
            Rectangle {
                width: parent.width
                height: units.gu(14)
                radius: units.gu(1)
                color: root.themeManager ? root.themeManager.values["background.surface_raised"] : "#223342"
                border.width: 1
                border.color: root.themeManager ? root.themeManager.values["components.border"] : "#30414E"
                TextEdit {
                    id: descriptionField
                    anchors.fill: parent
                    anchors.margins: units.gu(1)
                    color: root.themeManager ? root.themeManager.values["text.primary"] : "#F4F6F8"
                    selectionColor: root.themeManager ? root.themeManager.values["components.selection"] : "#477FA0"
                    selectedTextColor: root.themeManager ? root.themeManager.values["text.primary"] : "#F4F6F8"
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    wrapMode: TextEdit.Wrap
                    text: root.descriptionDraft
                    enabled: !root.profileActionBusy && root.matrixUserId !== ""
                    onTextChanged: root.descriptionDraft = text
                    Text {
                        anchors.fill: parent
                        text: qsTranslate("ProfileSettings", "Write a little about yourself…")
                        color: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"
                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                        wrapMode: Text.Wrap
                        visible: descriptionField.text.length === 0
                        enabled: false
                    }
                }
            }
        }
        Label {
            width: parent.width
            text: qsTranslate("ProfileSettings", "Up to 2000 characters. Leave empty and save to remove your description.")
            color: root.themeManager ? root.themeManager.values["account.muted_text"] : "#91A4B5"
            wrapMode: Text.WordWrap
        }

        Label {
            text: qsTranslate("ProfileSettings", "Profile picture")
            color: root.themeManager ? root.themeManager.values["account.primary_action_text"] : "#FFFFFF"
        }

        Label {
            width: parent.width
            text: qsTranslate("ProfileSettings", "Your display name, pronouns and profile picture are stored on your Matrix homeserver and are visible to other people according to that server’s profile rules. Pronouns require support for Matrix extended profile fields (v1.16). Images up to 10 MiB are supported.")
            color: root.themeManager ? root.themeManager.values["account.muted_text"] : "#91A4B5"
            wrapMode: Text.WordWrap
        }

        Button {
            width: parent.width
            text: root.profileActionBusy
                ? qsTranslate("ProfileSettings", "Please wait…")
                : qsTranslate("ProfileSettings", "Save all changes")
            color: root.themeManager ? root.themeManager.values["account.primary_action"] : "#8069C4"
            enabled: !root.profileActionBusy && !root.profileLoading && root.matrixUserId !== "" &&
                (root.displayNameDraft.trim() !== root.matrixDisplayName ||
                 root.pronounsDraft.trim() !== root.matrixPronouns ||
                 root.descriptionDraft.trim() !== root.matrixDescription)
            onClicked: root.saveAllProfileFields()
        }


        }
    }

    Rectangle {
        anchors.fill: parent
        z: 10000
        visible: root.pendingAvatarUrl !== ""
        color: "#B8000000"

        MouseArea {
            anchors.fill: parent
            onClicked: root.cancelAvatarPreview()
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - units.gu(4), units.gu(42))
            height: Math.min(parent.height - units.gu(8), units.gu(58))
            radius: units.gu(2)
            color: root.themeManager ? root.themeManager.values["background.surface"] : "#1b2935"
            border.color: root.themeManager ? root.themeManager.values["components.border"] : "#30414E"
            border.width: units.dp(1)

            Column {
                anchors.fill: parent
                anchors.margins: units.gu(2)
                spacing: units.gu(2)

                Label {
                    width: parent.width
                    text: qsTranslate("ProfileSettings", "Preview profile picture")
                    color: root.themeManager ? root.themeManager.values["text.primary"] : "#FFFFFF"
                    fontSize: "large"
                    wrapMode: Text.WordWrap
                }

                Image {
                    width: parent.width
                    height: parent.height - units.gu(15)
                    source: root.pendingAvatarUrl
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    asynchronous: true
                }

                Label {
                    width: parent.width
                    text: qsTranslate("ProfileSettings", "This photo will be uploaded to your Matrix homeserver only after you confirm.")
                    color: root.themeManager ? root.themeManager.values["account.muted_text"] : "#91A4B5"
                    wrapMode: Text.WordWrap
                }

                Row {
                    width: parent.width
                    spacing: units.gu(1)

                    Button {
                        width: (parent.width - units.gu(1)) / 2
                        text: qsTranslate("ProfileSettings", "Cancel")
                        color: root.themeManager ? root.themeManager.values["account.secondary_action"] : "#385267"
                        enabled: !root.profileActionBusy
                        onClicked: root.cancelAvatarPreview()
                    }

                    Button {
                        width: (parent.width - units.gu(1)) / 2
                        text: root.profileActionBusy
                            ? qsTranslate("ProfileSettings", "Uploading…")
                            : qsTranslate("ProfileSettings", "Use photo")
                        color: root.themeManager ? root.themeManager.values["account.primary_action"] : "#8069C4"
                        enabled: !root.profileActionBusy
                        onClicked: root.confirmAvatarUpload()
                    }
                }
            }
        }
    }

    ContentPeer {
        id: imageSourcePeer
        contentType: ContentType.Pictures
        handler: ContentHandler.Source
        selectionType: ContentTransfer.Single
    }


    Connections {
        target: root.activeProfileTransfer

        onStateChanged: {
            var transfer = root.activeProfileTransfer
            if (!transfer)
                return

            if (transfer.state === ContentTransfer.Charged) {
                var items = transfer.items
                if (!items || items.length === 0 || !items[0].url) {
                    root.profileError = "No image was selected."
                    root.finishProfileAvatarTransfer()
                    return
                }

                if (!root.backend || root.profileActionBusy) {
                    root.finishProfileAvatarTransfer()
                    return
                }

                root.pendingAvatarUrl = String(items[0].url)
                root.profileError = ""
                root.profileStatus = ""
            } else if (transfer.state === ContentTransfer.Aborted) {
                root.profileError = "Image selection was cancelled."
                root.pendingAvatarUrl = ""
                root.finishProfileAvatarTransfer()
            }
        }
    }

    ContentTransferHint {
        anchors.fill: parent
        z: 10001
        activeTransfer: root.activeProfileTransfer
    }
}
