import QtQuick 2.7
import Lomiri.Components 1.3
import Lomiri.Content 1.1

Item {
    id: root

    property var backend
    property var themeManager

    property string matrixUserId: ""
    property string matrixDisplayName: ""
    property string matrixAvatarUri: ""
    property string matrixAvatarData: ""
    property string displayNameDraft: ""
    property string profileError: ""
    property string profileStatus: ""
    property bool profileLoading: false
    property bool profileActionBusy: false
    property var activeProfileTransfer: null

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

    function saveDisplayName() {
        if (!root.backend || root.profileActionBusy)
            return

        var cleaned = root.displayNameDraft.trim()
        if (cleaned.length === 0) {
            root.profileStatus = ""
            root.profileError = "Display name must not be empty."
            return
        }

        if (cleaned === root.matrixDisplayName)
            return

        root.profileError = ""
        root.profileStatus = "Saving display name…"
        root.profileActionBusy = true
        root.backend.setMatrixAccountDisplayName(cleaned)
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

            if (error !== "") {
                root.profileError = error
                root.profileStatus = ""
                return
            }

            if (action === "display-name")
                root.profileStatus = "Display name updated."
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
            root.matrixAvatarUri = ""
            root.matrixAvatarData = ""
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

    Column {
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
        }

        spacing: units.gu(2)

        Rectangle {
            width: parent.width
            height: Math.max(units.gu(17), accountProfileContent.height + units.gu(4))
            radius: units.gu(root.themeManager ? root.themeManager.value("components.corner_radius", 1.5) : 2)
            color: root.themeManager ? root.themeManager.value("background.surface", "#1B2935") : "#1b2935"

            Row {
                id: accountProfileContent
                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    margins: units.gu(2)
                }
                spacing: units.gu(2)

                Item {
                    id: profileAvatar
                    width: units.gu(12)
                    height: width

                    Rectangle {
                        anchors.fill: parent
                        radius: root.themeManager && root.themeManager.value("avatars.radius", "circle") === "square" ? 0
                              : root.themeManager && root.themeManager.value("avatars.radius", "circle") === "rounded" ? units.gu(2)
                              : width / 2
                        color: root.themeManager ? root.themeManager.value("navigation.avatar_background", "#526575") : "#344451"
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
                            color: root.themeManager ? root.themeManager.value("account.primary_action_text", "#FFFFFF") : "undefined"
                            fontSize: "x-large"
                        }
                    }

                    Rectangle {
                        width: units.gu(4)
                        height: width
                        radius: width / 2
                        anchors.left: parent.left
                        anchors.top: parent.top
                        color: root.themeManager ? root.themeManager.value("account.primary_action", "#A78BFA") : "undefined"
                        border.color: root.themeManager ? root.themeManager.value("account.primary_action_text", "#FFFFFF") : "undefined"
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
                        color: root.themeManager ? root.themeManager.value("account.danger_action", "#D96B75") : "undefined"
                        border.color: root.themeManager ? root.themeManager.value("account.primary_action_text", "#FFFFFF") : "undefined"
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

                Column {
                    width: parent.width - units.gu(14)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: units.gu(0.7)

                    Label {
                        text: "Matrix account"
                        color: root.themeManager ? root.themeManager.value("account.primary_action", "#A78BFA") : "undefined"
                        fontSize: "small"
                    }

                    Label {
                        width: parent.width
                        text: root.matrixDisplayName !== ""
                              ? root.matrixDisplayName
                              : (root.profileLoading
                                 ? "Loading account…"
                                 : "Account profile unavailable")
                        color: root.themeManager ? root.themeManager.value("account.primary_action_text", "#FFFFFF") : "undefined"
                        fontSize: "large"
                        wrapMode: Text.WordWrap
                    }

                    Label {
                        width: parent.width
                        text: root.matrixUserId
                        color: root.themeManager ? root.themeManager.value("account.muted_text", "#91A4B5") : "undefined"
                        wrapMode: Text.WordWrap
                        visible: text !== ""
                    }

                    Label {
                        width: parent.width
                        text: root.profileError
                        color: root.themeManager ? root.themeManager.value("account.error_text", "#FF8585") : "undefined"
                        wrapMode: Text.WordWrap
                        visible: text !== ""
                    }

                    Label {
                        width: parent.width
                        text: root.profileStatus
                        color: root.themeManager ? root.themeManager.value("account.success_text", "#9BD6B0") : "undefined"
                        wrapMode: Text.WordWrap
                        visible: text !== ""
                    }

                    Button {
                        text: root.profileLoading
                              ? "Refreshing…"
                              : "Refresh account profile"
                        color: root.themeManager ? root.themeManager.value("account.secondary_action", "#385267") : "undefined"
                        enabled: !root.profileLoading && !root.profileActionBusy
                        onClicked: root.refreshAccountProfile()
                    }
                }
            }
        }

        Label {
            text: "PROFILE"
            color: root.themeManager ? root.themeManager.value("account.primary_action", "#A78BFA") : "undefined"
            fontSize: "small"
        }

        Label {
            text: "Display name"
            color: root.themeManager ? root.themeManager.value("account.primary_action_text", "#FFFFFF") : "undefined"
        }

        TextField {
            id: displayNameField
            width: parent.width
            text: root.displayNameDraft
            placeholderText: "Your Matrix display name"
            enabled: !root.profileActionBusy && root.matrixUserId !== ""
            onTextChanged: root.displayNameDraft = text
        }

        Button {
            width: parent.width
            text: root.profileActionBusy ? "Please wait…" : "Save display name"
            color: root.themeManager ? root.themeManager.value("account.secondary_action", "#385267") : "undefined"
            enabled: !root.profileActionBusy &&
                     !root.profileLoading &&
                     root.matrixUserId !== "" &&
                     root.displayNameDraft.trim() !== "" &&
                     root.displayNameDraft.trim() !== root.matrixDisplayName
            onClicked: root.saveDisplayName()
        }

        Label {
            text: "Profile picture"
            color: root.themeManager ? root.themeManager.value("account.primary_action_text", "#FFFFFF") : "undefined"
        }

        Label {
            width: parent.width
            text: "Your display name and profile picture are stored on your Matrix homeserver and are visible to other people according to that server’s profile rules. Images up to 10 MiB are supported."
            color: root.themeManager ? root.themeManager.value("account.muted_text", "#91A4B5") : "undefined"
            wrapMode: Text.WordWrap
        }

        Label {
            text: "SESSION"
            color: root.themeManager ? root.themeManager.value("account.primary_action", "#A78BFA") : "undefined"
            fontSize: "small"
        }

        Button {
            width: parent.width
            text: "Log out of Matrix"
            color: UbuntuColors.orange

            onClicked: {
                if (root.backend)
                    root.backend.logoutMatrix()
            }
        }

        Label {
            text: "Logging out ends your current Matrix session."
            color: root.themeManager ? root.themeManager.value("account.muted_text", "#91A4B5") : "undefined"
            wrapMode: Text.WordWrap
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

                root.profileError = ""
                root.profileStatus = "Uploading profile picture…"
                root.profileActionBusy = true
                root.backend.uploadMatrixAccountAvatar(String(items[0].url))
            } else if (transfer.state === ContentTransfer.Aborted) {
                root.profileError = "Image selection was cancelled."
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
