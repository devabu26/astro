import QtQuick 2.7
import QtGraphicalEffects 1.0
import Lomiri.Components 1.3
import Lomiri.Content 1.1
import "../Components/Rooms"

Item {
    id: root

    signal ownProfileRequested()

    property var searchManager

    // Boolean state
    property bool profileActionBusy: false
    property bool profileLoading: false
    property bool profileSaveQueueActive: false
    property bool avatarViewerOpen: false
    property bool contactEmailBusy: false
    property bool timeZoneEnabled: false
    property bool contactEmailRemovePromptOpen: false
    property var profileSaveQueue: []
    property int profileSaveQueueIndex: 0

    // String state
    property string displayNameDraft: ""
    property string pronounsDraft: ""
    property string matrixPronouns: ""
    property string descriptionDraft: ""
    property string matrixDescription: ""
    property string timeZoneDraft: ""
    property string matrixTimeZone: ""
    property string matrixAvatarData: ""
    property string matrixAvatarUri: ""
    property string matrixDisplayName: ""
    property string matrixUserId: ""
    property string pendingAvatarUrl: ""
    property string profileError: ""
    property string profileStatus: ""
    property string contactEmail: ""
    property string contactEmailDraft: ""
    property string pendingContactEmail: ""
    property string contactEmailPassword: ""
    property string contactEmailError: ""
    property string contactEmailStatus: ""

    // Object references
    property var activeProfileTransfer: null
    property var backend
    property var themeManager

    function dismissProfileKeyboard() {
        displayNameField.focus = false
        pronounsField.focus = false
        descriptionField.focus = false
        Qt.inputMethod.hide()
    }

    function refreshContactEmail() {
        if (root.backend && root.matrixUserId !== "")
            root.backend.refreshMatrixAccountEmails()
    }

    function requestContactEmail() {
        var email = root.contactEmailDraft.trim()
        if (!email || email.indexOf("@") <= 0) {
            root.contactEmailError = qsTranslate("ProfileSettings", "Enter a valid email address.")
            return
        }
        root.contactEmailBusy = true
        root.contactEmailError = ""
        root.contactEmailStatus = ""
        root.backend.addMatrixAccountEmail(email)
    }

    function completeContactEmail() {
        if (!root.pendingContactEmail || root.contactEmailBusy)
            return
        root.contactEmailBusy = true
        root.contactEmailError = ""
        root.contactEmailStatus = qsTranslate("ProfileSettings", "Checking email verification…")
        root.backend.completeMatrixAccountEmail(root.contactEmailPassword)
    }

    function removeContactEmail() {
        if (!root.contactEmail || root.contactEmailBusy)
            return
        root.contactEmailRemovePromptOpen = true
    }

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
        if (root.timeZoneEnabled && root.timeZoneDraft.trim() !== root.matrixTimeZone)
            queue.push({ action: "time-zone", value: root.timeZoneDraft.trim() })
        else if (!root.timeZoneEnabled && root.matrixTimeZone !== "")
            queue.push({ action: "time-zone", value: "" })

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
        else if (item.action === "time-zone")
            root.backend.setMatrixAccountTimeZone(item.value)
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
                root.matrixTimeZone = profile.time_zone || ""
                root.timeZoneEnabled = root.matrixTimeZone !== ""
                root.timeZoneDraft = root.matrixTimeZone !== ""
                        ? root.matrixTimeZone
                        : (root.backend ? root.backend.systemTimeZoneId() : "")
                root.matrixAvatarUri = profile.avatar_url || ""
                root.matrixAvatarData = ""
                root.refreshContactEmail()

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

        onMatrixAccountEmailsRetrieved: {
            if (error !== "") {
                root.contactEmailError = error
                return
            }
            try {
                var contact = JSON.parse(json || "{}")
                var emails = contact.emails || []
                root.contactEmail = emails.length > 0 ? String(emails[0]) : ""
                if (root.contactEmail !== "")
                    root.contactEmailDraft = ""
            } catch (parseError) {
                root.contactEmailError = qsTranslate("ProfileSettings", "Could not read linked email information.")
                console.warn("ASTRO: Could not parse Matrix contact information:", parseError)
            }
        }

        onMatrixAccountEmailActionFinished: {
            root.contactEmailBusy = false
            if (error !== "") {
                root.contactEmailError = error
                root.contactEmailStatus = ""
                return
            }
            root.contactEmailError = ""
            if (action === "request") {
                root.pendingContactEmail = email
                root.contactEmailStatus = qsTranslate("ProfileSettings", "A verification email was sent. Open its link, then return here and confirm below.")
            } else if (action === "complete") {
                root.pendingContactEmail = ""
                root.contactEmailPassword = ""
                root.contactEmailStatus = qsTranslate("ProfileSettings", "Email address linked to your Matrix account.")
                root.refreshContactEmail()
            } else if (action === "remove") {
                root.contactEmail = ""
                root.contactEmailDraft = ""
                root.contactEmailStatus = qsTranslate("ProfileSettings", "Email address removed.")
                root.refreshContactEmail()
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
            else if (action === "time-zone")
                root.profileStatus = qsTranslate("ProfileSettings", "Time zone updated.")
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
            root.contactEmail = ""
            root.contactEmailDraft = ""
            root.pendingContactEmail = ""
            root.contactEmailPassword = ""
            root.contactEmailError = ""
            root.contactEmailStatus = ""
            root.contactEmailBusy = false
            root.contactEmailRemovePromptOpen = false
            root.matrixUserId = ""
            root.matrixDisplayName = ""
            root.displayNameDraft = ""
            root.pronounsDraft = ""
            root.matrixPronouns = ""
            root.descriptionDraft = ""
            root.matrixDescription = ""
            root.matrixTimeZone = ""
            root.timeZoneEnabled = false
            root.timeZoneDraft = root.backend ? root.backend.systemTimeZoneId() : ""
            root.matrixAvatarUri = ""
            root.matrixAvatarData = ""
            root.pendingAvatarUrl = ""
            root.profileError = ""
            root.profileStatus = ""
        }

        onMatrixLoginSucceeded: {
            root.contactEmail = ""
            root.contactEmailDraft = ""
            root.pendingContactEmail = ""
            root.contactEmailPassword = ""
            root.contactEmailError = ""
            root.contactEmailStatus = ""
            root.contactEmailBusy = false
            root.contactEmailRemovePromptOpen = false
            root.refreshAccountProfile()
            root.refreshContactEmail()
        }
        onMatrixSessionRestored: {
            if (restored) {
                root.refreshAccountProfile()
                root.refreshContactEmail()
            }
        }
        onStorageReadyChanged: {
            if (root.backend && root.backend.storageReady)
                root.refreshAccountProfile()
                root.refreshContactEmail()
        }
    }

    Flickable {
        id: accountScroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: accountContent.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        // Receive taps on unused profile-page space without covering controls.
        MouseArea {
            anchors.fill: parent
            z: -1
            onClicked: root.dismissProfileKeyboard()
        }

        Column {
            id: accountContent
            width: accountScroll.width
            spacing: units.gu(2)

        Rectangle {
            width: parent.width
            height: units.gu(31)
            radius: units.gu(root.themeManager ? root.themeManager.values["components.corner_radius"] : 2)
            color: root.themeManager ? root.themeManager.values["background.surface"] : "#1b2935"

            Button {
                anchors {
                    top: parent.top
                    right: parent.right
                    topMargin: units.gu(1)
                    rightMargin: units.gu(1)
                }
                width: units.gu(5)
                height: units.gu(4)
                text: "👤"
                color: root.themeManager ? root.themeManager.values["account.secondary_action"] : "#385267"
                enabled: root.matrixUserId !== ""
                onClicked: root.ownProfileRequested()
            }

            Button {
                anchors {
                    top: parent.top
                    right: parent.right
                    topMargin: units.gu(1)
                    rightMargin: units.gu(7)
                }
                width: units.gu(5)
                height: units.gu(4)
                text: "⟳"
                color: root.themeManager ? root.themeManager.values["account.secondary_action"] : "#385267"
                enabled: !root.profileLoading && !root.profileActionBusy
                onClicked: root.refreshAccountProfile()
            }

            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: units.gu(2)
                width: parent.width - units.gu(4)
                spacing: units.gu(0.8)

                Item {
                    id: profileAvatar
                    width: units.gu(16)
                    height: width
                    anchors.horizontalCenter: parent.horizontalCenter

                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: root.themeManager ? root.themeManager.values["navigation.avatar_background"] : "#344451"
                        clip: true

                        Image {
                            anchors.fill: parent
                            id: profileAvatarImage
                            source: root.matrixAvatarData
                            visible: status === Image.Ready
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            layer.enabled: true
                            layer.effect: OpacityMask {
                                maskSource: Rectangle {
                                    width: profileAvatarImage.width
                                    height: profileAvatarImage.height
                                    radius: width / 2
                                }
                            }
                        }

                        Label {
                            anchors.centerIn: parent
                            visible: profileAvatarImage.status !== Image.Ready
                            text: root.matrixDisplayName.length > 0
                                  ? root.matrixDisplayName.charAt(0).toUpperCase() : "?"
                            color: root.themeManager ? root.themeManager.values["account.primary_action_text"] : "#FFFFFF"
                            fontSize: "x-large"
                        }

                    }

                    MouseArea {
                        anchors.fill: parent
                        enabled: root.matrixAvatarData !== ""
                        onClicked: root.avatarViewerOpen = true
                    }

                    Rectangle {
                        width: units.gu(5)
                        height: width
                        radius: width / 2
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        color: root.themeManager ? root.themeManager.values["account.primary_action"] : "#8069C4"
                        border.color: root.themeManager ? root.themeManager.values["background.surface"] : "#1b2935"
                        border.width: units.dp(2)
                        z: 2

                        Label {
                            anchors.centerIn: parent
                            text: "✎"
                            color: root.themeManager ? root.themeManager.values["account.primary_action_text"] : "#FFFFFF"
                            fontSize: "large"
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: !root.profileActionBusy && root.matrixUserId !== ""
                            onClicked: root.openAvatarPicker()
                        }
                    }
                }

                Label {
                    width: parent.width
                    text: root.matrixDisplayName !== ""
                          ? root.matrixDisplayName
                          : (root.profileLoading
                             ? qsTranslate("ProfileSettings", "Loading account…")
                             : qsTranslate("ProfileSettings", "Account profile unavailable"))
                    color: root.themeManager ? root.themeManager.values["account.primary_action_text"] : "#FFFFFF"
                    fontSize: "x-large"
                    font.bold: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                }

                Label {
                    width: parent.width
                    text: root.matrixUserId
                    color: root.themeManager ? root.themeManager.values["account.muted_text"] : "#91A4B5"
                    fontSize: "small"
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WrapAnywhere
                    visible: text !== ""
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: units.gu(2)
                    visible: root.matrixAvatarUri !== ""

                    Button {
                        text: qsTranslate("ProfileSettings", "Remove photo")
                        color: root.themeManager ? root.themeManager.values["account.secondary_action"] : "#385267"
                        enabled: !root.profileActionBusy
                        onClicked: root.removeProfilePicture()
                    }
                }

                Label {
                    width: parent.width
                    text: root.profileError !== "" ? root.profileError : root.profileStatus
                    color: root.profileError !== ""
                           ? (root.themeManager ? root.themeManager.values["account.error_text"] : "#FF8585")
                           : (root.themeManager ? root.themeManager.values["account.success_text"] : "#9BD6B0")
                    wrapMode: Text.WordWrap
                    horizontalAlignment: Text.AlignHCenter
                    visible: text !== ""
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
            text: qsTranslate("ProfileSettings", "TIME ZONE")
            color: root.themeManager ? root.themeManager.values["account.primary_action"] : "#A78BFA"
            fontSize: "small"
        }

        CheckBox {
            text: qsTranslate("ProfileSettings", "Share my time zone with other Matrix users")
            checked: root.timeZoneEnabled
            enabled: !root.profileActionBusy && root.matrixUserId !== ""
            onCheckedChanged: root.timeZoneEnabled = checked
        }

        Label {
            text: qsTranslate("ProfileSettings", "IANA time-zone identifier")
            color: root.themeManager ? root.themeManager.values["account.primary_action_text"] : "#FFFFFF"
        }

        SearchableSetting {
            width: parent.width
            searchManager: root.searchManager
            registerDefinition: false
            settingId: "account.timeZone"
            Rectangle {
                width: parent.width
                height: units.gu(5)
                radius: units.gu(1)
                color: root.themeManager ? root.themeManager.values["background.surface_raised"] : "#223342"
                border.width: 1
                border.color: root.themeManager ? root.themeManager.values["components.border"] : "#30414E"
                TextInput {
                    id: timeZoneField
                    anchors.fill: parent
                    anchors.leftMargin: units.gu(1)
                    anchors.rightMargin: units.gu(1)
                    verticalAlignment: TextInput.AlignVCenter
                    color: root.themeManager ? root.themeManager.values["text.primary"] : "#F4F6F8"
                    selectionColor: root.themeManager ? root.themeManager.values["components.selection"] : "#477FA0"
                    selectedTextColor: root.themeManager ? root.themeManager.values["text.primary"] : "#F4F6F8"
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    text: root.timeZoneDraft
                    enabled: root.timeZoneEnabled && !root.profileActionBusy && root.matrixUserId !== ""
                    onTextChanged: root.timeZoneDraft = text
                    Text {
                        anchors.fill: parent
                        text: qsTranslate("ProfileSettings", "For example, Australia/Sydney")
                        color: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"
                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                        verticalAlignment: Text.AlignVCenter
                        visible: timeZoneField.text.length === 0
                        enabled: false
                    }
                }
            }
        }

        Label {
            width: parent.width
            text: qsTranslate("ProfileSettings", "Your device time zone is pre-filled. Enable sharing to publish it; you can edit the IANA identifier first.")
            color: root.themeManager ? root.themeManager.values["account.muted_text"] : "#91A4B5"
            wrapMode: Text.WordWrap
        }

        Label {
            text: qsTranslate("ProfileSettings", "CONTACT INFORMATION")
            color: root.themeManager ? root.themeManager.values["account.primary_action"] : "#A78BFA"
            fontSize: "small"
        }

        Label {
            text: qsTranslate("ProfileSettings", "Email address")
            color: root.themeManager ? root.themeManager.values["account.primary_action_text"] : "#FFFFFF"
        }

        Label {
            width: parent.width
            text: root.contactEmail
            visible: root.contactEmail !== ""
            color: root.themeManager ? root.themeManager.values["text.primary"] : "#F4F6F8"
            wrapMode: Text.WordWrap
        }
        Button {
            width: parent.width
            text: qsTranslate("ProfileSettings", "Remove email address")
            visible: root.contactEmail !== ""
            color: root.themeManager ? root.themeManager.values["account.secondary_action"] : "#385267"
            enabled: !root.contactEmailBusy && root.matrixUserId !== ""
            onClicked: root.removeContactEmail()
        }
        Label {
            width: parent.width
            text: qsTranslate("ProfileSettings", "Pending verification: ") + root.pendingContactEmail
            visible: root.pendingContactEmail !== ""
            color: root.themeManager ? root.themeManager.values["account.muted_text"] : "#91A4B5"
            wrapMode: Text.WordWrap
        }
        Rectangle {
            width: parent.width
            height: units.gu(5)
            visible: root.pendingContactEmail !== ""
            radius: units.gu(1)
            color: root.themeManager ? root.themeManager.values["background.surface_raised"] : "#223342"
            border.width: 1
            border.color: root.themeManager ? root.themeManager.values["components.border"] : "#30414E"
            TextInput {
                id: contactEmailPasswordField
                anchors.fill: parent
                anchors.margins: units.gu(1)
                verticalAlignment: TextInput.AlignVCenter
                echoMode: TextInput.Password
                enabled: !root.contactEmailBusy && root.matrixUserId !== ""
                color: root.themeManager ? root.themeManager.values["text.primary"] : "#F4F6F8"
                text: root.contactEmailPassword
                onTextChanged: root.contactEmailPassword = text
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                Text {
                    anchors.fill: parent
                    text: qsTranslate("ProfileSettings", "Matrix password (only if requested)")
                    color: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"
                    verticalAlignment: Text.AlignVCenter
                    visible: contactEmailPasswordField.text.length === 0
                    enabled: false
                }
            }
        }
        Button {
            width: parent.width
            visible: root.pendingContactEmail !== ""
            text: root.contactEmailBusy
                ? qsTranslate("ProfileSettings", "Please wait…")
                : qsTranslate("ProfileSettings", "I've verified my email")
            color: root.themeManager ? root.themeManager.values["account.primary_action"] : "#8069C4"
            enabled: !root.contactEmailBusy && root.matrixUserId !== ""
            onClicked: root.completeContactEmail()
        }
        Rectangle {
            width: parent.width
            height: units.gu(5)
            visible: root.contactEmail === "" && root.pendingContactEmail === ""
            radius: units.gu(1)
            color: root.themeManager ? root.themeManager.values["background.surface_raised"] : "#223342"
            border.width: 1
            border.color: root.themeManager ? root.themeManager.values["components.border"] : "#30414E"
            TextInput {
                id: contactEmailField
                anchors.fill: parent
                anchors.margins: units.gu(1)
                verticalAlignment: TextInput.AlignVCenter
                inputMethodHints: Qt.ImhEmailCharactersOnly
                enabled: !root.contactEmailBusy && root.matrixUserId !== ""
                color: root.themeManager ? root.themeManager.values["text.primary"] : "#F4F6F8"
                text: root.contactEmailDraft
                onTextChanged: root.contactEmailDraft = text
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                Text {
                    anchors.fill: parent
                    text: qsTranslate("ProfileSettings", "name@example.com")
                    color: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"
                    verticalAlignment: Text.AlignVCenter
                    visible: contactEmailField.text.length === 0
                    enabled: false
                }
            }
        }
        Button {
            width: parent.width
            visible: root.contactEmail === "" && root.pendingContactEmail === ""
            text: root.contactEmailBusy
                ? qsTranslate("ProfileSettings", "Please wait…")
                : qsTranslate("ProfileSettings", "Send verification email")
            color: root.themeManager ? root.themeManager.values["account.primary_action"] : "#8069C4"
            enabled: !root.contactEmailBusy && root.matrixUserId !== "" && root.contactEmailDraft.trim() !== ""
            onClicked: root.requestContactEmail()
        }

        Label {
            width: parent.width
            text: root.contactEmailError !== "" ? root.contactEmailError : root.contactEmailStatus
            color: root.contactEmailError !== ""
                ? (root.themeManager ? root.themeManager.values["account.error_text"] : "#FF8585")
                : (root.themeManager ? root.themeManager.values["account.success_text"] : "#9BD6B0")
            wrapMode: Text.WordWrap
            visible: text !== ""
        }

        Label {
            width: parent.width
            text: qsTranslate("ProfileSettings", "Your linked email is held by your Matrix homeserver for account contact and authentication. It is not automatically published as part of your public Matrix profile.")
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


    Rectangle {
        anchors.fill: parent
        z: 10001
        visible: root.contactEmailRemovePromptOpen
        color: "#B8000000"
        MouseArea { anchors.fill: parent; onClicked: root.contactEmailRemovePromptOpen = false }
        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - units.gu(4), units.gu(42))
            height: units.gu(24)
            radius: units.gu(2)
            color: root.themeManager ? root.themeManager.values["background.surface"] : "#1b2935"
            border.color: root.themeManager ? root.themeManager.values["components.border"] : "#30414E"
            Column {
                anchors.fill: parent
                anchors.margins: units.gu(2)
                spacing: units.gu(2)
                Label {
                    width: parent.width
                    text: qsTranslate("ProfileSettings", "Remove linked email?")
                    color: root.themeManager ? root.themeManager.values["text.primary"] : "#FFFFFF"
                    fontSize: "large"
                    wrapMode: Text.WordWrap
                }
                Label {
                    width: parent.width
                    text: qsTranslate("ProfileSettings", "This removes the email address from your Matrix account. It does not delete the email account itself.")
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
                        onClicked: root.contactEmailRemovePromptOpen = false
                    }
                    Button {
                        width: (parent.width - units.gu(1)) / 2
                        text: qsTranslate("ProfileSettings", "Remove")
                        color: root.themeManager ? root.themeManager.values["account.primary_action"] : "#8069C4"
                        enabled: !root.contactEmailBusy && root.matrixUserId !== ""
                        onClicked: {
                            root.contactEmailRemovePromptOpen = false
                            root.contactEmailBusy = true
                            root.contactEmailError = ""
                            root.contactEmailStatus = ""
                            root.backend.removeMatrixAccountEmail(root.contactEmail)
                        }
                    }
                }
            }
        }
    }

    ImageViewer {
        anchors.fill: parent
        z: 10002
        imageUrl: root.matrixAvatarData
        opened: root.avatarViewerOpen
        backend: root.backend
        themeManager: root.themeManager
        mediaMimeType: "image/jpeg"
        mediaFileName: "profile-avatar.jpg"
        mediaSourceJson: root.matrixAvatarUri !== ""
                         ? JSON.stringify({ url: root.matrixAvatarUri }) : ""
        onCloseRequested: root.avatarViewerOpen = false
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
