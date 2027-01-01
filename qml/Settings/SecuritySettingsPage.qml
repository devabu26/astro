import QtQuick 2.7
import Lomiri.Components 1.3
import QtQuick.Layouts 1.3

Flickable {
    id: root

    contentWidth: width
    contentHeight: securityContent.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds


    Component.onCompleted: {
        refreshActiveMatrixAccountLabel()
        refreshDevices()
    }

    // Boolean state
    property bool backgroundActivityExpanded: false
    property bool matrixSecurityExpanded: false
    property bool dangerZoneExpanded: false
    property bool deviceRenameInProgress: false
    property bool deviceRevocationInProgress: false
    property bool allDevicesLogoutInProgress: false
    property bool allDevicesLogoutDialogVisible: false
    property bool keyExportDialogVisible: false
    property bool keyExportPickerVisible: false
    property bool keyExportUsingDesktopDialog: false
    property bool keyImportDialogVisible: false
    property bool keyImportPickerVisible: false
    property bool keyTransferBusy: false
    property bool matrixDevicesLoading: false

    // String state
    property string deviceActionMessage: ""
    property string devicePendingRenameId: ""
    property string devicePendingRenameName: ""
    property string deviceRenameError: ""
    property string devicePendingRevocationId: ""
    property string devicePendingRevocationName: ""
    property string deviceRevocationError: ""
    property string allDevicesLogoutError: ""
    property string activeMatrixAccountLabel: "this Matrix account"
    property string keyExportPath: ""
    property string keyImportUrl: ""
    property string keyTransferError: ""
    property string keyTransferMessage: ""
    property string matrixDevicesError: ""

    // Colour values
    readonly property color accentColor: root.themeManager ? root.themeManager.values["components.accent"] : "#A78BFA"
    readonly property color cancelButtonColor: root.themeManager ? root.themeManager.values["settings.button_cancel"] : "#344451"
    readonly property color dangerButtonColor: root.themeManager ? root.themeManager.values["settings.button_danger"] : "#854653"
    readonly property color pageColor: root.themeManager ? root.themeManager.values["background.page"] : "#101820"
    readonly property color panelColor: root.themeManager ? root.themeManager.values["header.background"] : "#1B2935"
    readonly property color primaryButtonColor: root.themeManager ? root.themeManager.values["settings.button_primary"] : "#8069C4"
    readonly property color primaryText: root.themeManager ? root.themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color raisedColor: root.themeManager ? root.themeManager.values["background.surface_raised"] : "#223342"
    readonly property color secondaryButtonColor: root.themeManager ? root.themeManager.values["settings.button_secondary"] : "#385267"
    readonly property color secondaryText: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"
    readonly property color verificationButtonColor: root.themeManager ? root.themeManager.values["settings.button_success"] : "#286B65"

    // Object and collection references
    property var searchManager
    property var backend
    property var keyTransfer: null
    property var matrixDevices: []
    property var themeManager

    function prepareKeyImportDialog() {
        keyImportPassword.text = ""
        keyImportDialogVisible = true
    }

    function refreshDevices() {
        if (!backend) {
            console.warn("ASTRO_MATRIX_DEVICE: SecuritySettingsPage refresh skipped: backend is null")
            return
        }

        console.info("ASTRO_MATRIX_DEVICE: SecuritySettingsPage requesting device refresh")
        matrixDevicesLoading = true
        matrixDevicesError = ""
        deviceActionMessage = ""
        backend.refreshMatrixDevices()
    }

    function beginDeviceRevocation(device) {
        if (!device || device.is_current || !backend)
            return

        devicePendingRevocationId = device.device_id
        devicePendingRevocationName =
            device.display_name || device.device_id

        deviceRevocationError = ""
        deviceRevocationPassword.text = ""
        deviceRevocationInProgress = true

        deviceRevocationOverlay.visible = false
        deviceActionMessage = "Checking homeserver device-management support…"

        backend.checkMatrixDeviceManagementUrl(
            devicePendingRevocationId
        )
    }


    function refreshActiveMatrixAccountLabel() {
        if (backend)
            backend.refreshMatrixAccountProfile()
    }

    Connections {
        target: root.backend
        function onMatrixAccountProfileRetrieved(json, error) {
            if (error || !json)
                return
            try {
                var profile = JSON.parse(json)
                root.activeMatrixAccountLabel =
                    profile.display_name || profile.user_id || "this Matrix account"
            } catch (e) {
                console.warn("ASTRO_MATRIX_DEVICE: could not read active account identity", e)
            }
        }
    }

    function confirmLogoutAllDevices() {
        if (!backend || allDevicesLogoutInProgress) return
        allDevicesLogoutError = ""
        allDevicesLogoutInProgress = true
        allDevicesLogoutDialogVisible = false
        backend.logoutAllMatrixDevices()
    }

    function submitDeviceRevocation() {
        if (!backend ||
                devicePendingRevocationId === "" ||
                deviceRevocationPassword.text.length === 0 ||
                deviceRevocationInProgress)
            return

        deviceRevocationError = ""
        deviceRevocationInProgress = true

        var password = deviceRevocationPassword.text
        deviceRevocationPassword.text = ""

        backend.revokeMatrixDevice(
            devicePendingRevocationId,
            password
        )
    }

    function deviceVerificationStatus(device) {
        if (device.is_verified === true)
            return "Verified"

        if (device.is_verified === false)
            return "Not verified"

        return "Verification unavailable"
    }

    function deviceVerificationColour(device) {
        if (device.is_verified === true)
            return root.themeManager ? root.themeManager.values["settings.status_success"] : "#70D69B"

        if (device.is_verified === false)
            return root.themeManager ? root.themeManager.values["settings.status_warning"] : "#E5B96F"

        return root.secondaryText
    }

    function formatDeviceLastSeen(timestamp) {
        if (timestamp === null ||
                typeof timestamp === "undefined")
            return "Last seen: Unknown"

        var date = new Date(Number(timestamp))

        if (isNaN(date.getTime()))
            return "Last seen: Unknown"

        function pad(value) {
            return value < 10 ? "0" + value : value
        }

        return "Last seen: " +
            date.getFullYear() + "-" +
            pad(date.getMonth() + 1) + "-" +
            pad(date.getDate()) + " " +
            pad(date.getHours()) + ":" +
            pad(date.getMinutes())
    }


    function beginDeviceRename(device) {
        if (!device)
            return

        devicePendingRenameId = device.device_id
        devicePendingRenameName = device.display_name || ""
        deviceRenameError = ""
        deviceRenameInProgress = false
        deviceRenameOverlay.visible = true
        deviceRenameInput.text = devicePendingRenameName
        deviceRenameInput.forceActiveFocus()
    }

    function submitDeviceRename() {
        if (!backend ||
                devicePendingRenameId === "" ||
                deviceRenameInput.text.trim().length === 0 ||
                deviceRenameInProgress)
            return

        deviceRenameError = ""
        deviceRenameInProgress = true

        backend.renameMatrixDevice(
            devicePendingRenameId,
            deviceRenameInput.text.trim()
        )
    }



    // Keep the registered-device list current while this settings page is
    // loaded. The Loader in SettingsPage only activates this component for
    // Privacy & Security, so polling stops automatically when leaving it.
    Timer {
        interval: 10000
        repeat: true
        running: true
        onTriggered: {
            if (!root.matrixDevicesLoading)
                root.refreshDevices()
        }
    }


    Connections {
        target: root.backend

        onMatrixDeviceManagementUrlReady: {
            if (deviceId !== root.devicePendingRevocationId)
                return

            root.deviceRevocationInProgress = false
            root.deviceActionMessage = ""

            if (error !== "") {
                root.deviceActionMessage = error
                root.devicePendingRevocationId = ""
                root.devicePendingRevocationName = ""
                return
            }

            if (url !== "") {
                root.devicePendingRevocationId = ""
                root.devicePendingRevocationName = ""

                if (!Qt.openUrlExternally(url)) {
                    root.deviceActionMessage =
                        "Could not open the homeserver account-management page."
                } else {
                    root.deviceActionMessage =
                        "Opened the homeserver device-management page."
                }

                return
            }

            // Legacy homeserver: use the existing password/UIAA dialog.
            root.deviceRevocationOverlay.visible = true
            deviceRevocationPassword.forceActiveFocus()
        }

        onMatrixDevicesRetrieved: {
            root.matrixDevicesLoading = false

            if (error !== "") {
                root.matrixDevicesError = error
                root.matrixDevices = []
                return
            }

            try {
                var result = JSON.parse(json || "{}")
                root.matrixDevices = result.devices || []
                root.matrixDevicesError = ""
            } catch (parseError) {
                root.matrixDevices = []
                root.matrixDevicesError =
                    "Could not read the registered device list."
                console.warn(
                    "ASTRO: Could not parse Matrix devices:",
                    parseError
                )
            }
        }

        onMatrixDeviceVerificationFinished: {
            if (error !== "") {
                root.deviceActionMessage = error
            } else {
                root.deviceActionMessage =
                    "Verification request sent. Waiting for the other device."
            }
        }

        onMatrixDeviceRenameFinished: {
            root.deviceRenameInProgress = false

            if (error !== "") {
                root.deviceRenameError = error
                return
            }

            root.deviceRenameOverlay.visible = false
            root.devicePendingRenameId = ""
            root.devicePendingRenameName = ""
            root.deviceRenameError = ""
            root.deviceActionMessage = "Device name updated."
            root.refreshDevices()
        }

        onMatrixAllDevicesLogoutFinished: {
            root.allDevicesLogoutInProgress = false
            root.allDevicesLogoutDialogVisible = false
            if (error !== "") {
                root.allDevicesLogoutError = error
                return
            }
            root.allDevicesLogoutError = ""
            root.deviceActionMessage = "All devices for this Matrix account have been signed out. Sign in again to use this account."
            if (root.backend) root.backend.refreshMatrixAccounts()
        }

        onMatrixDeviceRevocationFinished: {
            root.deviceRevocationInProgress = false

            if (error !== "") {
                root.deviceRevocationError = error
                return
            }

            root.deviceRevocationOverlay.visible = false
            root.devicePendingRevocationId = ""
            root.devicePendingRevocationName = ""
            root.deviceRevocationError = ""
            root.deviceActionMessage = "Device signed out successfully."
            root.refreshDevices()
        }
    }

    Column {
        id: securityContent
        width: root.width
        spacing: units.gu(1)

                        // PRIVACY AND SECURITY
                        Column {
                            width: parent.width
                            spacing: units.gu(1)

                            Rectangle {
                                width: parent.width
                                height: units.gu(6)
                                radius: units.gu(1.5)
                                color: root.raisedColor
                                Row {
                                    anchors.fill: parent
                                    anchors.leftMargin: units.gu(2)
                                    anchors.rightMargin: units.gu(2)
                                    spacing: units.gu(1)
                                    Text {
                                        width: parent.width - units.gu(4)
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: qsTranslate("SecuritySettingsPage", "BACKGROUND ACTIVITY & ASTRO STORAGE")
                                        color: root.accentColor
                                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                        font.pixelSize: units.gu(1.5)
                                        font.bold: true
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: root.backgroundActivityExpanded ? "▲" : "▼"
                                        color: root.secondaryText
                                        font.pixelSize: units.gu(1.5)
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: root.backgroundActivityExpanded = !root.backgroundActivityExpanded
                                }
                            }

                            Column {
                                width: parent.width
                                visible: root.backgroundActivityExpanded
                                spacing: units.gu(1)


                            SearchableSetting {
                                width: parent.width
                                searchManager: root.searchManager
                                registerDefinition: false
                                settingId: "security.backgroundActivity"
                                Rectangle {
                                width: parent.width
                                height: backgroundActivityInfo.height +
                                        units.gu(3)
                                radius: units.gu(1.5)
                                color: root.panelColor

                                Column {
                                    id: backgroundActivityInfo
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: units.gu(2)
                                    spacing: units.gu(1)

                                    Text {
                                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                        width: parent.width
                                        text: qsTranslate("SecuritySettingsPage", "Allow Astro to run in the background")
                                        color: root.primaryText
                                        font.pixelSize: units.gu(1.8)
                                        font.bold: true
                                        wrapMode: Text.WordWrap
                                    }

                                    Text {
                                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                        width: parent.width
                                        text: qsTranslate("SecuritySettingsPage", "Prevent Ubuntu Touch from suspending Astro when you switch apps or turn off the screen. This may increase battery and data usage.")
                                        color: root.secondaryText
                                        font.pixelSize: units.gu(1.35)
                                        wrapMode: Text.WordWrap
                                    }

                                    Text {
                                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                        width: parent.width
                                        text: qsTranslate("SecuritySettingsPage", "Background permission is managed by Ubuntu Touch. Check its current state in UT Tweak Tool.")
                                        color: root.secondaryText
                                        font.pixelSize: units.gu(1.4)
                                        wrapMode: Text.WordWrap
                                    }

                                    Text {
                                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                        id: utTweaksLink
                                        text: qsTranslate("SecuritySettingsPage", "Open UT Tweak Tool")
                                        color: root.themeManager ? root.themeManager.values["settings.status_info"] : "#8ECBFF"
                                        font.pixelSize: units.gu(1.45)
                                        font.underline: true

                                        MouseArea {
                                            anchors.fill: parent
                                            onClicked: Qt.openUrlExternally(
                                                "https://open-store.io/app/ut-tweak-tool.sverzegnassi"
                                            )
                                        }
                                    }
                                }
                            
                                }
                            }

                            SearchableSetting {
                                width: parent.width
                                searchManager: root.searchManager
                                registerDefinition: false
                                settingId: "security.encryptedStorage"
                                Rectangle {
                                width: parent.width
                                height: units.gu(9)
                                radius: units.gu(1.5)
                                color: root.panelColor

                                Column {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: units.gu(2)
                                    anchors.rightMargin: units.gu(2)
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: units.gu(0.5)

                                    Text {
                                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                        text: qsTranslate("SecuritySettingsPage", "Encrypted Astro storage")
                                        color: root.primaryText
                                        font.pixelSize: units.gu(1.8)
                                    }

                                    Text {
                                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                        width: parent.width
                                        text: qsTranslate("SecuritySettingsPage", "Lock your local storage to secure your Astro data.")
                                        color: root.secondaryText
                                        font.pixelSize: units.gu(1.4)
                                        wrapMode: Text.WordWrap
                                    }
                                }
                            
                                }
                            }

                            SearchableSetting {
                                width: parent.width
                                searchManager: root.searchManager
                                registerDefinition: false
                                settingId: "security.requirePassword"
                                Row {
                                width: parent.width
                                spacing: units.gu(2)

                                Column {
                                    width: parent.width - passwordStartupSwitch.width - units.gu(2)
                                    spacing: units.gu(0.5)

                                    Text {
                                        width: parent.width
                                        text: qsTranslate("SecuritySettingsPage", "Require password at startup")
                                        color: root.primaryText
                                        font.pixelSize: units.gu(1.7)
                                        wrapMode: Text.WordWrap
                                    }

                                    Text {
                                        width: parent.width
                                        text: root.backend && root.backend.automaticStorageUnlockAvailable
                                            ? "When off, Astro can use an automatically unlocked storage key on this encrypted device. When on, Astro asks for your storage password each time."
                                            : "Automatic storage unlock is unavailable because Astro could not confirm fscrypt protection for its data directory. A password is always required."
                                        color: root.secondaryText
                                        font.pixelSize: units.gu(1.35)
                                        wrapMode: Text.WordWrap
                                    }
                                }

                                Switch {
                                    id: passwordStartupSwitch
                                    enabled: root.backend && root.backend.automaticStorageUnlockAvailable
                                    checked: !root.backend || root.backend.requireStoragePasswordAtStartup

                                    onCheckedChanged: {
                                        if (enabled && root.backend
                                            && checked !== root.backend.requireStoragePasswordAtStartup)
                                            root.backend.setRequireStoragePasswordAtStartup(checked)
                                    }
                                }
                            
                                }
                            }

                            Item {
                                width: 1
                                height: units.gu(1)
                            }

                            SearchableSetting {
                                width: parent.width
                                searchManager: root.searchManager
                                registerDefinition: false
                                settingId: "security.lock"
                                Button {
                                width: parent.width
                                text: qsTranslate("SecuritySettingsPage", "Lock Astro")
                                color: root.primaryButtonColor

                                onClicked: {
                                    if (root.backend)
                                        root.backend.closeStorage()
                                }
                            
                                }
                            }

                            Item {
                                width: 1
                                height: units.gu(1)
                            }

                            
                            }

                            Rectangle {
                                width: parent.width
                                height: units.gu(6)
                                radius: units.gu(1.5)
                                color: root.raisedColor
                                Row {
                                    anchors.fill: parent
                                    anchors.leftMargin: units.gu(2)
                                    anchors.rightMargin: units.gu(2)
                                    spacing: units.gu(1)
                                    Text {
                                        width: parent.width - units.gu(4)
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: qsTranslate("SecuritySettingsPage", "MATRIX SECURITY")
                                        color: root.accentColor
                                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                        font.pixelSize: units.gu(1.5)
                                        font.bold: true
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: root.matrixSecurityExpanded ? "▲" : "▼"
                                        color: root.secondaryText
                                        font.pixelSize: units.gu(1.5)
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: root.matrixSecurityExpanded = !root.matrixSecurityExpanded
                                }
                            }

                            Column {
                                width: parent.width
                                visible: root.matrixSecurityExpanded
                                spacing: units.gu(1)


                            SearchableSetting {
                                width: parent.width
                                searchManager: root.searchManager
                                registerDefinition: false
                                settingId: "security.roomKeyTransfer"
                                Rectangle {
                                width: parent.width
                                height: keyTransferCard.implicitHeight + units.gu(4)
                                radius: units.gu(1.5)
                                color: root.panelColor
                                Column {
                                    id: keyTransferCard
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: units.gu(2)
                                    spacing: units.gu(1)
                                    Text {
                                        width: parent.width
                                        text: qsTranslate("SecuritySettingsPage", "ROOM ENCRYPTION DATA")
                                        color: root.primaryText
                                        font.pixelSize: units.gu(1.8)
                                        font.bold: true
                                    }
                                    Text {
                                        width: parent.width
                                        text: qsTranslate("SecuritySettingsPage", "Import a password-protected copy of your Matrix room keys to decrypt historical messages, or export your current keys for safekeeping and transfer to another device.")
                                        color: root.secondaryText
                                        font.pixelSize: units.gu(1.4)
                                        wrapMode: Text.WordWrap
                                    }
                                    Button {
                                        width: parent.width
                                        text: qsTranslate("SecuritySettingsPage", "Import encryption data")
                                        color: root.primaryButtonColor
                                        enabled: !root.keyTransferBusy
                                        onClicked: {
                                            root.keyTransferError = ""
                                            root.keyTransferMessage = ""
                                            if (typeof astroDesktopBuild !== "undefined" && astroDesktopBuild) {
                                                if (root.backend)
                                                    root.backend.openDesktopFileDialog(
                                                        "matrix-key-import",
                                                        "Import Matrix encryption data",
                                                        false
                                                    )
                                            } else {
                                                root.keyImportPickerVisible = true
                                            }
                                        }
                                    }
                                    Button {
                                        width: parent.width
                                        text: qsTranslate("SecuritySettingsPage", "Export encryption data")
                                        color: root.secondaryButtonColor
                                        enabled: !root.keyTransferBusy
                                        onClicked: {
                                            root.keyTransferError = ""
                                            root.keyTransferMessage = ""
                                            keyExportPassword.text = ""
                                            keyExportPasswordConfirm.text = ""
                                            root.keyExportUsingDesktopDialog =
                                                typeof astroDesktopBuild !== "undefined" && astroDesktopBuild
                                            if (root.keyExportUsingDesktopDialog) {
                                                if (root.backend)
                                                    root.backend.saveDesktopFileDialog(
                                                        "matrix-key-export",
                                                        "Save Matrix encryption data",
                                                        "Astro-encryption-keys.txt"
                                                    )
                                            } else {
                                                root.keyExportPath = root.backend ? root.backend.matrixRoomKeyExportPath() : ""
                                                root.keyExportDialogVisible = root.keyExportPath !== ""
                                                if (root.keyExportPath === "")
                                                    root.keyTransferError = "Could not prepare an export file location."
                                            }
                                        }
                                    }
                                    Text {
                                        width: parent.width
                                        visible: root.keyTransferMessage !== ""
                                        text: root.keyTransferMessage
                                        color: root.accentColor
                                        font.pixelSize: units.gu(1.35)
                                        wrapMode: Text.WordWrap
                                    }
                                    Text {
                                        width: parent.width
                                        visible: root.keyTransferError !== ""
                                        text: root.keyTransferError
                                        color: root.themeManager ? root.themeManager.values["settings.status_error"] : "#FF8585"
                                        font.pixelSize: units.gu(1.35)
                                        wrapMode: Text.WordWrap
                                    }
                                }
                            
                                }
                            }

                            Rectangle {
                                width: parent.width
                                height: allDevicesLogoutCard.implicitHeight + units.gu(4)
                                radius: units.gu(1.5)
                                color: root.panelColor
                                Column {
                                    id: allDevicesLogoutCard
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: units.gu(2)
                                    spacing: units.gu(1)
                                    Text { width: parent.width; text: qsTranslate("SecuritySettingsPage", "SIGN OUT ALL DEVICES"); color: root.primaryText; font.pixelSize: units.gu(1.8); font.bold: true }
                                    Text { width: parent.width; text: qsTranslate("SecuritySettingsPage", "Sign out of %1 on every device and client. Other Matrix accounts in Astro are unaffected. You will need to sign in again here.").arg(root.activeMatrixAccountLabel); color: root.secondaryText; font.pixelSize: units.gu(1.4); wrapMode: Text.WordWrap }
                                    Button {
                                        width: parent.width
                                        text: root.allDevicesLogoutInProgress ? qsTranslate("SecuritySettingsPage", "Signing out all devices…") : qsTranslate("SecuritySettingsPage", "Sign out all devices")
                                        color: root.dangerButtonColor
                                        enabled: !root.allDevicesLogoutInProgress
                                        onClicked: { root.allDevicesLogoutError = ""; root.allDevicesLogoutDialogVisible = true }
                                    }
                                    Text { width: parent.width; visible: root.allDevicesLogoutError !== ""; text: root.allDevicesLogoutError; color: root.themeManager ? root.themeManager.values["settings.status_error"] : "#FF8585"; font.pixelSize: units.gu(1.35); wrapMode: Text.WordWrap }
                                }
                            }

                            Text {
                                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                width: parent.width
                                text: qsTranslate("SecuritySettingsPage", "CHAT ENCRYPTION TRUST")
                                color: root.primaryText
                                font.pixelSize: units.gu(1.8)
                                font.bold: true
                            }

                            Text {
                                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                width: parent.width
                                text: qsTranslate("SecuritySettingsPage", "Astro shares encrypted-room keys only with devices signed by their owner's cross-signing identity. Incoming encrypted messages can be decrypted regardless of the sender device's cross-signing trust status. Your own Astro device must also be cross-signed before it can send encrypted-room messages.")
                                color: root.secondaryText
                                font.pixelSize: units.gu(1.4)
                                wrapMode: Text.WordWrap
                            }

                            SearchableSetting {
                                width: parent.width
                                searchManager: root.searchManager
                                registerDefinition: false
                                settingId: "security.verifiedOnly"
                                Rectangle {
                                width: parent.width
                                height: verifiedRecipientInfo.implicitHeight +
                                        units.gu(4)
                                radius: units.gu(1.5)
                                color: root.panelColor

                                Column {
                                    id: verifiedRecipientInfo
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: units.gu(2)
                                    spacing: units.gu(1)

                                    Row {
                                        width: parent.width
                                        spacing: units.gu(1)

                                        Column {
                                            width: parent.width - verifiedRecipientSwitch.width - units.gu(1)
                                            spacing: units.gu(0.4)

                                            Text {
                                                width: parent.width
                                                text: qsTranslate("SecuritySettingsPage", "Only send to verified users")
                                                color: root.primaryText
                                                font.family: root.themeManager
                                                            ? root.themeManager.values["text.font_family"]
                                                            : "Ubuntu"
                                                font.pixelSize: units.gu(1.7)
                                                font.bold: true
                                                wrapMode: Text.WordWrap
                                            }

                                            Text {
                                                width: parent.width
                                                text: qsTranslate("SecuritySettingsPage", "In encrypted rooms, share decryption keys only with devices trusted through verification. Unverified members and devices will not be able to read new messages.")
                                                color: root.secondaryText
                                                font.family: root.themeManager
                                                            ? root.themeManager.values["text.font_family"]
                                                            : "Ubuntu"
                                                font.pixelSize: units.gu(1.35)
                                                wrapMode: Text.WordWrap
                                            }
                                        }

                                        Switch {
                                            id: verifiedRecipientSwitch
                                            checked: root.backend
                                                     ? root.backend.onlySendToVerifiedUsers
                                                     : false

                                            onCheckedChanged: {
                                                if (root.backend &&
                                                        checked !== root.backend.onlySendToVerifiedUsers) {
                                                    root.backend.setOnlySendToVerifiedUsers(checked)
                                                }
                                            }
                                        }
                                    }

                                    Text {
                                        width: parent.width
                                        text: qsTranslate("SecuritySettingsPage", "Changes take effect after you reconnect to your Matrix account.")
                                        color: root.themeManager
                                               ? root.themeManager.values["settings.status_info"]
                                               : "#8ECBFF"
                                        font.family: root.themeManager
                                                    ? root.themeManager.values["text.font_family"]
                                                    : "Ubuntu"
                                        font.pixelSize: units.gu(1.3)
                                        wrapMode: Text.WordWrap
                                    }
                                }
                            
                                }
                            }

                            Text {
                                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                width: parent.width
                                text: qsTranslate("SecuritySettingsPage", "CALL DEVICE TRUST")
                                color: root.primaryText
                                font.pixelSize: units.gu(1.8)
                                font.bold: true
                            }

                            SearchableSetting {
                                width: parent.width
                                searchManager: root.searchManager
                                registerDefinition: false
                                settingId: "security.unverifiedCalls"
                                Rectangle {
                                width: parent.width
                                height: rtcTrustInfo.implicitHeight + units.gu(4)
                                radius: units.gu(1.5)
                                color: root.panelColor

                                Column {
                                    id: rtcTrustInfo
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: units.gu(2)
                                    spacing: units.gu(1)

                                    Row {
                                        width: parent.width
                                        spacing: units.gu(1)

                                        Column {
                                            width: parent.width - rtcTrustSwitch.width - units.gu(1)
                                            spacing: units.gu(0.4)

                                            Text {
                                                width: parent.width
                                                text: qsTranslate("SecuritySettingsPage", "Allow calls with unverified devices")
                                                color: root.primaryText
                                                font.family: root.themeManager
                                                            ? root.themeManager.values["text.font_family"]
                                                            : "Ubuntu"
                                                font.pixelSize: units.gu(1.7)
                                                font.bold: true
                                                wrapMode: Text.WordWrap
                                            }

                                            Text {
                                                width: parent.width
                                                text: qsTranslate("SecuritySettingsPage", "Allow encrypted calls to exchange media keys with devices that are not cross-signed by their owner. This can restore video and audio with some contacts, but reduces device-identity assurance.")
                                                color: root.secondaryText
                                                font.family: root.themeManager
                                                            ? root.themeManager.values["text.font_family"]
                                                            : "Ubuntu"
                                                font.pixelSize: units.gu(1.35)
                                                wrapMode: Text.WordWrap
                                            }
                                        }

                                        Switch {
                                            id: rtcTrustSwitch
                                            checked: root.backend
                                                     ? root.backend.allowUnverifiedRtcDevices
                                                     : false

                                            onCheckedChanged: {
                                                if (root.backend &&
                                                        checked !== root.backend.allowUnverifiedRtcDevices) {
                                                    root.backend.setAllowUnverifiedRtcDevices(checked)
                                                }
                                            }
                                        }
                                    }

                                    Text {
                                        width: parent.width
                                        text: qsTranslate("SecuritySettingsPage", "Off by default. Calls remain end-to-end encrypted; this only relaxes the MatrixRTC device cross-signing check. The setting applies immediately to new key exchanges.")
                                        color: root.themeManager
                                               ? root.themeManager.values["settings.status_info"]
                                               : "#8ECBFF"
                                        font.family: root.themeManager
                                                    ? root.themeManager.values["text.font_family"]
                                                    : "Ubuntu"
                                        font.pixelSize: units.gu(1.3)
                                        wrapMode: Text.WordWrap
                                    }
                                }
                            
                                }
                            }

                            Text {
                                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                width: parent.width
                                text: qsTranslate("SecuritySettingsPage", "REGISTERED DEVICES")
                                color: root.primaryText
                                font.pixelSize: units.gu(1.8)
                                font.bold: true
                            }

                            Text {
                                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                width: parent.width
                                text: qsTranslate("SecuritySettingsPage", "Sessions registered to your Matrix account. Last-seen information does not indicate whether a device is currently online.")
                                color: root.secondaryText
                                font.pixelSize: units.gu(1.4)
                                wrapMode: Text.WordWrap
                            }

                            Button {
                                width: parent.width
                                text: root.matrixDevicesLoading
                                      ? "Refreshing devices…"
                                      : "Refresh registered devices"
                                color: root.secondaryButtonColor
                                enabled: !root.matrixDevicesLoading

                                onClicked: root.refreshDevices()
                            }

                            Text {
                                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                width: parent.width
                                visible: root.matrixDevicesLoading
                                text: qsTranslate("SecuritySettingsPage", "Retrieving registered devices…")
                                color: root.secondaryText
                                font.pixelSize: units.gu(1.4)
                            }

                            Text {
                                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                width: parent.width
                                visible: root.matrixDevicesError !== ""
                                text: root.matrixDevicesError
                                color: root.themeManager ? root.themeManager.values["settings.status_error"] : "#FF8585"
                                font.pixelSize: units.gu(1.4)
                                wrapMode: Text.WordWrap
                            }

                            Text {
                                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                width: parent.width
                                visible: !root.matrixDevicesLoading &&
                                         root.matrixDevicesError === "" &&
                                         root.matrixDevices.length === 0
                                text: qsTranslate("SecuritySettingsPage", "No registered devices were returned.")
                                color: root.secondaryText
                                font.pixelSize: units.gu(1.4)
                            }

                            SearchableSetting {
                                width: parent.width
                                searchManager: root.searchManager
                                registerDefinition: false
                                settingId: "security.registeredDevices"

                                Column {
                                    width: parent.width
                                    spacing: units.gu(1)

                                    Repeater {
                                        model: root.matrixDevices

                                        delegate: Rectangle {
                                    width: parent.width
                                    height: deviceInfo.height +
                                            units.gu(3)
                                    radius: units.gu(1.5)
                                    color: root.panelColor

                                    Column {
                                        id: deviceInfo

                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: units.gu(1.5)
                                        spacing: units.gu(0.7)

                                        Text {
                                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                            width: parent.width
                                            text: modelData.display_name ||
                                                  modelData.device_id
                                            color: root.primaryText
                                            font.pixelSize: units.gu(1.8)
                                            font.bold: true
                                            wrapMode: Text.Wrap
                                        }

                                        Text {
                                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                            width: parent.width
                                            text: modelData.device_id
                                            color: root.secondaryText
                                            font.pixelSize: units.gu(1.3)
                                            wrapMode: Text.Wrap
                                        }

                                        Text {
                                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                            width: parent.width
                                            text: modelData.is_current
                                                  ? "Current Astro session"
                                                  : "Registered session"
                                            color: root.accentColor
                                            font.pixelSize: units.gu(1.35)
                                        }

                                        Text {
                                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                            width: parent.width
                                            text: root.deviceVerificationStatus(
                                                      modelData)
                                            color: root.deviceVerificationColour(
                                                       modelData)
                                            font.pixelSize: units.gu(1.45)
                                            font.bold: true
                                        }

                                        Text {
                                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                            width: parent.width
                                            text: root.formatDeviceLastSeen(
                                                      modelData.last_seen_ts)
                                            color: root.secondaryText
                                            font.pixelSize: units.gu(1.3)
                                        }

                                        Button {
                                            width: parent.width
                                            text: qsTranslate("SecuritySettingsPage", "Edit device name")
                                            color: root.secondaryButtonColor

                                            onClicked:
                                                root.beginDeviceRename(modelData)
                                        }

                                        Button {
                                            width: parent.width

                                            visible: !modelData.is_current &&
                                                     modelData.is_verified === false

                                            text: qsTranslate("SecuritySettingsPage", "Verify this device")
                                            color: root.verificationButtonColor

                                            onClicked: {
                                                root.deviceActionMessage = ""

                                                if (root.backend)
                                                    root.backend.requestDeviceVerification(
                                                        modelData.device_id)
                                            }
                                        }

                                        Button {
                                            width: parent.width
                                            visible: !modelData.is_current
                                            text: qsTranslate("SecuritySettingsPage", "Sign out device")
                                            color: root.dangerButtonColor

                                            onClicked:
                                                root.beginDeviceRevocation(modelData)
                                        }
                                    }
                                        }
                                    }
                                }
                            }

                            Text {
                                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                width: parent.width
                                visible: root.deviceActionMessage !== ""
                                text: root.deviceActionMessage
                                color: root.accentColor
                                font.pixelSize: units.gu(1.4)
                                wrapMode: Text.WordWrap
                            }

                            Item {
                                width: 1
                                height: units.gu(2)
                            }

                            
                            }

                            Button {
                                width: parent.width
                                text: root.dangerZoneExpanded
                                      ? "DANGER ZONE     ▲"
                                      : "DANGER ZONE     ▼"
                                color: root.dangerButtonColor

                                onClicked:
                                    root.dangerZoneExpanded =
                                        !root.dangerZoneExpanded
                            }

                            Column {
                                width: parent.width
                                visible: root.dangerZoneExpanded
                                spacing: units.gu(1.5)

                                SearchableSetting {
                                    width: parent.width
                                    searchManager: root.searchManager
                                    registerDefinition: false
                                    settingId: "security.deleteAll"
                    beforeReveal: function() { root.dangerZoneExpanded = true }
                                    Button {
                                    width: parent.width
                                    text: qsTranslate("SecuritySettingsPage", "Delete Everything")
                                    color: root.themeManager ? root.themeManager.values["overlay.scrim"] : "#99000000"

                                    onClicked: resetOverlay.visible = true
                                
                                    }
                                }

                                Text {
                                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                    width: parent.width
                                    text: qsTranslate("SecuritySettingsPage", "Permanently deletes encrypted Astro storage, your Matrix session and local Matrix data.")
                                    color: root.secondaryText
                                    font.pixelSize: units.gu(1.35)
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }
    }

    // Delete confirmation overlay
    Rectangle {
        id: resetOverlay

        anchors.fill: parent
        color: root.themeManager ? root.themeManager.values["overlay.scrim"] : "#99000000"
        opacity: 0.78
        visible: false
        z: 100

        MouseArea {
            anchors.fill: parent
        }
    }

    Rectangle {
        id: resetConfirmation

        width: Math.min(parent.width - units.gu(6), units.gu(58))
        height: units.gu(40)
        anchors.centerIn: parent
        radius: units.gu(2)
        color: root.panelColor
        border.color: root.themeManager ? root.themeManager.values["settings.dialog_border"] : "#596A78"
        border.width: 1
        visible: resetOverlay.visible
        z: 101

        Column {
            anchors.fill: parent
            anchors.margins: units.gu(3)
            spacing: units.gu(2)

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width
                text: qsTranslate("SecuritySettingsPage", "Delete all Astro data?")
                color: root.primaryText
                font.pixelSize: units.gu(2.5)
                font.bold: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
            }

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width
                text: qsTranslate("SecuritySettingsPage", "This will permanently delete your encrypted Astro storage, Matrix session and local Matrix data. You will need to sign in again.\n\nThis action cannot be undone.")
                color: root.themeManager ? root.themeManager.values["settings.dialog_text"] : "#C4CED6"
                font.pixelSize: units.gu(1.7)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
            }

            Item {
                width: parent.width
                height: units.gu(1)
            }

            Button {
                width: parent.width
                text: qsTranslate("SecuritySettingsPage", "Cancel")
                color: root.cancelButtonColor

                onClicked: resetOverlay.visible = false
            }

            Button {
                width: parent.width
                text: qsTranslate("SecuritySettingsPage", "Delete Everything")
                color: root.dangerButtonColor

                onClicked: {
                    resetOverlay.visible = false

                    if (root.backend)
                        root.backend.deleteAllData()
                }
            }
        }
    }

    // Matrix device revocation confirmation
    Rectangle {
        id: deviceRevocationOverlay

        anchors.fill: parent
        color: root.themeManager ? root.themeManager.values["overlay.scrim"] : "#99000000"
        opacity: 0.78
        visible: false
        z: 110

        MouseArea {
            anchors.fill: parent
        }
    }

    Rectangle {
        id: deviceRevocationConfirmation

        width: Math.min(parent.width - units.gu(6), units.gu(58))
        height: units.gu(39)
        anchors.centerIn: parent
        radius: units.gu(2)
        color: root.panelColor
        border.color: root.themeManager ? root.themeManager.values["settings.dialog_border"] : "#596A78"
        border.width: 1
        visible: deviceRevocationOverlay.visible
        z: 111

        Column {
            anchors.fill: parent
            anchors.margins: units.gu(3)
            spacing: units.gu(2)

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width
                text: qsTranslate("SecuritySettingsPage", "Sign out this device?")
                color: root.primaryText
                font.pixelSize: units.gu(2.4)
                font.bold: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
            }

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width
                text: qsTranslate("SecuritySettingsPage", "This will sign out ") +
                      root.devicePendingRevocationName +
                      " from your Matrix account. The device will need to sign in again."
                color: root.themeManager ? root.themeManager.values["settings.dialog_text"] : "#C4CED6"
                font.pixelSize: units.gu(1.6)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
            }

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width
                text: qsTranslate("SecuritySettingsPage", "MATRIX ACCOUNT PASSWORD")
                color: root.secondaryText
                font.pixelSize: units.gu(1.35)
                font.bold: true
            }

            TextField {
                id: deviceRevocationPassword

                width: parent.width
                placeholderText: qsTranslate("SecuritySettingsPage", "Enter your Matrix password")
                echoMode: TextInput.Password
                enabled: !root.deviceRevocationInProgress

                onAccepted: root.submitDeviceRevocation()
            }

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width
                visible: root.deviceRevocationError !== ""
                text: root.deviceRevocationError
                color: root.themeManager ? root.themeManager.values["settings.status_error"] : "#FF8585"
                font.pixelSize: units.gu(1.4)
                wrapMode: Text.WordWrap
            }

            Button {
                width: parent.width
                text: qsTranslate("SecuritySettingsPage", "Cancel")
                color: root.cancelButtonColor
                enabled: !root.deviceRevocationInProgress

                onClicked: {
                    deviceRevocationOverlay.visible = false
                    deviceRevocationPassword.text = ""
                    root.devicePendingRevocationId = ""
                    root.devicePendingRevocationName = ""
                    root.deviceRevocationError = ""
                }
            }

            Button {
                id: revokeDeviceButton

                width: parent.width
                text: root.deviceRevocationInProgress
                      ? "Signing out…"
                      : "Sign out device"
                color: root.dangerButtonColor

                enabled: !root.deviceRevocationInProgress &&
                         deviceRevocationPassword.text.length > 0

                onClicked: root.submitDeviceRevocation()
            }
        }
    }
    Rectangle {
        x: 0
        y: root.contentY
        width: root.width
        height: root.height
        color: root.themeManager ? root.themeManager.values["overlay.scrim"] : "#99000000"
        opacity: 0.78
        visible: root.allDevicesLogoutDialogVisible
        z: 115
        MouseArea { anchors.fill: parent }
    }

    Rectangle {
        width: Math.min(parent.width - units.gu(6), units.gu(58))
        height: units.gu(30)
        x: (root.width - width) / 2
        y: root.contentY + (root.height - height) / 2
        radius: units.gu(2)
        color: root.panelColor
        border.color: root.themeManager ? root.themeManager.values["settings.dialog_border"] : "#596A78"
        border.width: 1
        visible: root.allDevicesLogoutDialogVisible
        z: 116
        Column {
            anchors.fill: parent
            anchors.margins: units.gu(3)
            spacing: units.gu(2)
            Text { width: parent.width; text: qsTranslate("SecuritySettingsPage", "Sign out of %1 everywhere?").arg(root.activeMatrixAccountLabel); color: root.primaryText; font.pixelSize: units.gu(2.3); font.bold: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap }
            Text { width: parent.width; text: qsTranslate("SecuritySettingsPage", "This will invalidate every access token for %1. All devices and clients using this account will be signed out, and this Astro session will also stop working. Other Matrix accounts are not affected. This cannot be undone without signing in again.").arg(root.activeMatrixAccountLabel); color: root.themeManager ? root.themeManager.values["settings.dialog_text"] : "#C4CED6"; font.pixelSize: units.gu(1.55); horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap }
            Button { width: parent.width; text: qsTranslate("SecuritySettingsPage", "Cancel"); color: root.cancelButtonColor; enabled: !root.allDevicesLogoutInProgress; onClicked: root.allDevicesLogoutDialogVisible = false }
            Button { width: parent.width; text: qsTranslate("SecuritySettingsPage", "Sign out everywhere"); color: root.dangerButtonColor; enabled: !root.allDevicesLogoutInProgress; onClicked: root.confirmLogoutAllDevices() }
        }
    }

    // Matrix device rename dialog
    Rectangle {
        id: deviceRenameOverlay
        anchors.fill: parent
        color: root.themeManager ? root.themeManager.values["overlay.scrim"] : "#99000000"
        opacity: 0.78
        visible: false
        z: 120

        MouseArea {
            anchors.fill: parent
        }
    }

    Rectangle {
        width: Math.min(parent.width - units.gu(6), units.gu(58))
        height: units.gu(31)
        anchors.centerIn: parent
        radius: units.gu(2)
        color: root.panelColor
        border.color: root.themeManager ? root.themeManager.values["settings.dialog_border"] : "#596A78"
        border.width: 1
        visible: deviceRenameOverlay.visible
        z: 121

        Column {
            anchors.fill: parent
            anchors.margins: units.gu(3)
            spacing: units.gu(2)

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width
                text: qsTranslate("SecuritySettingsPage", "Rename Matrix device")
                color: root.primaryText
                font.pixelSize: units.gu(2.4)
                font.bold: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
            }

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width
                text: qsTranslate("SecuritySettingsPage", "Choose a display name for this registered session.")
                color: root.themeManager ? root.themeManager.values["settings.dialog_text"] : "#C4CED6"
                font.pixelSize: units.gu(1.6)
                wrapMode: Text.WordWrap
            }

            Item {
                width: parent.width
                height: units.gu(6)

                Rectangle {
                    anchors.fill: parent
                    radius: units.gu(1)
                    color: root.raisedColor
                    border.width: deviceRenameInput.activeFocus ? units.dp(2) : units.dp(1)
                    border.color: deviceRenameInput.activeFocus
                        ? root.accentColor
                        : (root.themeManager ? root.themeManager.values["settings.dialog_border"] : "#596A78")
                }

                TextInput {
                    id: deviceRenameInput
                    anchors.fill: parent
                    anchors.leftMargin: units.gu(1.5)
                    anchors.rightMargin: units.gu(1.5)
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    font.pixelSize: units.gu(1.8)
                    color: root.primaryText
                    selectedTextColor: root.primaryText
                    selectionColor: root.accentColor
                    selectByMouse: true
                    enabled: !root.deviceRenameInProgress
                    onAccepted: root.submitDeviceRename()
                }

                Text {
                    anchors.left: deviceRenameInput.left
                    anchors.right: deviceRenameInput.right
                    anchors.verticalCenter: deviceRenameInput.verticalCenter
                    text: qsTranslate("SecuritySettingsPage", "Enter a name for this device")
                    color: root.secondaryText
                    font.family: deviceRenameInput.font.family
                    font.pixelSize: deviceRenameInput.font.pixelSize
                    visible: deviceRenameInput.text.length === 0 && !deviceRenameInput.activeFocus
                    elide: Text.ElideRight
                }
            }

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width
                visible: root.deviceRenameError !== ""
                text: root.deviceRenameError
                color: root.themeManager ? root.themeManager.values["settings.status_error"] : "#FF8585"
                font.pixelSize: units.gu(1.4)
                wrapMode: Text.WordWrap
            }

            Button {
                width: parent.width
                text: qsTranslate("SecuritySettingsPage", "Cancel")
                color: root.cancelButtonColor
                enabled: !root.deviceRenameInProgress

                onClicked: {
                    deviceRenameOverlay.visible = false
                    deviceRenameInput.text = ""
                    root.devicePendingRenameId = ""
                    root.devicePendingRenameName = ""
                    root.deviceRenameError = ""
                }
            }

            Button {
                width: parent.width
                text: root.deviceRenameInProgress
                      ? "Saving name…"
                      : "Save name"
                color: root.primaryButtonColor
                enabled: !root.deviceRenameInProgress &&
                         deviceRenameInput.text.trim().length > 0

                onClicked: root.submitDeviceRename()
            }
        }
    }

    // Ubuntu Touch's Content Hub is loaded only on that platform. The
    // desktop build uses native file dialogs below instead.
    Loader {
        id: ubuntuContentTransferLoader
        anchors.fill: parent
        active: !(typeof astroDesktopBuild !== "undefined" && astroDesktopBuild)
        source: "UbuntuContentTransfer.qml"
        z: 300
        onLoaded: item.page = root
    }

    Connections {
        target: root.backend

        onDesktopFileDialogFinished: {
            if (requestId !== "matrix-key-import" &&
                    requestId !== "matrix-key-export")
                return

            if (!accepted) {
                if (error !== "")
                    root.keyTransferError = "Could not open file chooser: " + error
                return
            }

            if (!fileUrls || fileUrls.length === 0)
                return

            if (requestId === "matrix-key-import") {
                root.keyImportUrl = String(fileUrls[0])
                root.prepareKeyImportDialog()
            } else {
                root.keyExportPath = String(fileUrls[0])
                if (root.keyExportPath === "") {
                    root.keyTransferError = "The selected export location is not a local file."
                    return
                }
                keyExportPassword.text = ""
                keyExportPasswordConfirm.text = ""
                root.keyExportDialogVisible = true
            }
        }
    }

    Connections {
        target: root.backend
        onMatrixRoomKeysExported: {
            root.keyTransferBusy = false
            if (error !== "") {
                root.keyTransferError = error
                if (root.backend) root.backend.cleanupMatrixRoomKeyExport(root.keyExportPath)
                return
            }
            root.keyTransferError = ""
            root.keyExportDialogVisible = false
            if (root.keyExportUsingDesktopDialog) {
                root.keyTransferMessage = "Encrypted room-key data exported successfully."
            } else {
                root.keyExportPickerVisible = true
                root.keyTransferMessage = "Choose where to save the encrypted key file."
            }
        }
        onMatrixRoomKeysImported: {
            root.keyTransferBusy = false
            root.keyImportDialogVisible = false
            if (root.keyTransfer) { root.keyTransfer.finalize(); root.keyTransfer = null }
            if (error !== "") { root.keyTransferError = error; return }
            root.keyTransferError = ""
            root.keyTransferMessage = "Imported " + imported + " of " + total + " room keys. Previously known keys were left intact."
        }
    }

    Rectangle {
        anchors.fill: parent
        visible: root.keyExportDialogVisible || root.keyImportDialogVisible
        color: root.themeManager ? root.themeManager.values["overlay.scrim"] : "#99000000"
        opacity: 0.94
        z: 400
        MouseArea { anchors.fill: parent }
    }

    Rectangle {
        width: Math.min(parent.width - units.gu(6), units.gu(58))
        height: keyPasswordDialog.implicitHeight + units.gu(6)
        anchors.centerIn: parent
        radius: units.gu(2)
        color: root.panelColor
        border.color: root.themeManager ? root.themeManager.values["settings.dialog_border"] : "#596A78"
        border.width: 1
        visible: root.keyExportDialogVisible || root.keyImportDialogVisible
        z: 401
        Column {
            id: keyPasswordDialog
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: units.gu(3)
            spacing: units.gu(2)
            Text {
                width: parent.width
                text: root.keyExportDialogVisible ? "Protect encryption-data export" : "Unlock encryption-data file"
                color: root.primaryText
                font.pixelSize: units.gu(2.2)
                font.bold: true
                wrapMode: Text.WordWrap
            }
            Text {
                width: parent.width
                text: root.keyExportDialogVisible ? "Choose a strong password. You will need it to import the file on another device." : "Enter the password used when this encryption-data file was exported."
                color: root.secondaryText
                font.pixelSize: units.gu(1.45)
                wrapMode: Text.WordWrap
            }
            TextField { id: keyExportPassword; width: parent.width; visible: root.keyExportDialogVisible; placeholderText: "Export password"; echoMode: TextInput.Password; enabled: !root.keyTransferBusy }
            TextField { id: keyExportPasswordConfirm; width: parent.width; visible: root.keyExportDialogVisible; placeholderText: "Confirm export password"; echoMode: TextInput.Password; enabled: !root.keyTransferBusy }
            TextField { id: keyImportPassword; width: parent.width; visible: root.keyImportDialogVisible; placeholderText: "File password"; echoMode: TextInput.Password; enabled: !root.keyTransferBusy }
            Text { width: parent.width; visible: root.keyTransferError !== ""; text: root.keyTransferError; color: root.themeManager ? root.themeManager.values["settings.status_error"] : "#FF8585"; font.pixelSize: units.gu(1.4); wrapMode: Text.WordWrap }
            Button {
                width: parent.width
                text: root.keyTransferBusy ? (root.keyExportDialogVisible ? "Exporting…" : "Importing…") : (root.keyExportDialogVisible ? "Create encrypted export" : "Import room keys")
                color: root.primaryButtonColor
                enabled: !root.keyTransferBusy && (root.keyExportDialogVisible ? keyExportPassword.text.length >= 8 && keyExportPasswordConfirm.text.length >= 8 : keyImportPassword.text.length > 0)
                onClicked: {
                    if (root.keyExportDialogVisible) {
                        if (keyExportPassword.text !== keyExportPasswordConfirm.text) { root.keyTransferError = "The passwords do not match."; return }
                        root.keyTransferBusy = true
                        var password = keyExportPassword.text
                        keyExportPassword.text = ""
                        keyExportPasswordConfirm.text = ""
                        root.backend.exportMatrixRoomKeys(root.keyExportPath, password)
                        password = ""
                    } else {
                        root.keyTransferBusy = true
                        var importPassword = keyImportPassword.text
                        keyImportPassword.text = ""
                        root.backend.importMatrixRoomKeys(root.keyImportUrl, importPassword)
                        importPassword = ""
                    }
                }
            }
            Button {
                width: parent.width
                text: qsTranslate("SecuritySettingsPage", "Cancel")
                color: root.cancelButtonColor
                enabled: !root.keyTransferBusy
                onClicked: {
                    root.keyExportDialogVisible = false
                    root.keyImportDialogVisible = false
                    keyExportPassword.text = ""
                    keyExportPasswordConfirm.text = ""
                    keyImportPassword.text = ""
                    root.keyTransferError = ""
                    if (root.keyTransfer) { root.keyTransfer.finalize(); root.keyTransfer = null }
                }
            }
        }
    }
}
