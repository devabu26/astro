
import QtQuick 2.7
import Lomiri.Components 1.3
import QtQuick.Layouts 1.3
import "Components"

Item {
    id: root

    property var backend
    property var themeManager
    property bool loginAnimationsEnabled: true
    readonly property real themeTextScale: themeManager ? themeManager.values["text.body_size"] / 1.8 : 1.0
    readonly property string themeFontFamily: themeManager ? themeManager.values["text.font_family"] : "Ubuntu"
    readonly property string themeHeadingFontFamily: themeManager ? (themeManager.values["text.heading_font_family"] || themeManager.values["text.font_family"]) : "Ubuntu"
    property bool existingStorage: false
    property string storageResult: "Enter your storage passphrase to continue."
    property bool showDeleteConfirmation: false
    property bool deletingData: false

    // Opens or creates encrypted Astro storage.
    function openAstroStorage() {
        var passphrase = unlockPassphrase.text

        if (!root.existingStorage &&
            passphrase !== confirmPassphrase.text) {
            root.storageResult = "The passphrases do not match."
            return
        }

        unlockPassphrase.text = ""
        confirmPassphrase.text = ""

        root.storageResult = "Opening encrypted storage..."

        backend.openStorage(passphrase)
        passphrase = ""
    }

    function openAstroStorageWithPin() {
        if (!root.backend || !root.existingStorage || unlockPin.text.length < 6)
            return
        var pin = unlockPin.text
        unlockPin.text = ""
        root.storageResult = "Unlocking encrypted storage with PIN..."
        root.backend.openStorageWithPin(pin)
        pin = ""
    }

    // Require HTTPS for remote homeservers. Plain HTTP is allowed only
    // for loopback development servers.
    function isAllowedHomeserverUrl(value) {
        var address = value.trim()

        if (/^https:\/\//i.test(address))
            return true

        if (!/^http:\/\//i.test(address))
            return false

        var authority = address.substring(7).split(/[\/?#]/)[0].toLowerCase()
        if (authority === "localhost" ||
            authority.indexOf("localhost:") === 0 ||
            authority === "[::1]" ||
            authority.indexOf("[::1]:") === 0)
            return true

        var host = authority.split(":")[0]
        var octets = host.split(".")
        if (octets.length !== 4 || octets[0] !== "127")
            return false

        for (var i = 0; i < octets.length; i++) {
            if (!/^\d{1,3}$/.test(octets[i]) ||
                Number(octets[i]) < 0 || Number(octets[i]) > 255)
                return false
        }

        return true
    }

    // Signs in to the Matrix account.
    function signInToMatrix() {
        if (homeserverField.text.trim().length === 0 ||
            matrixUsername.text.trim().length === 0 ||
            matrixPassword.text.length === 0) {
            return
        }

        var homeserver = homeserverField.text.trim()
        if (!root.isAllowedHomeserverUrl(homeserver)) {
            root.storageResult =
                "Astro requires HTTPS for homeserver connections. " +
                "Use an https:// address. HTTP is allowed only for localhost development servers."
            return
        }

        var username = matrixUsername.text.trim()
        var password = matrixPassword.text

        matrixPassword.text = ""
        root.storageResult = "Signing in to Matrix..."

        backend.loginMatrix(
            homeserver,
            username,
            password
        )

        password = ""
    }

    // Requests deletion after the user confirms.
    function deleteLocalData() {
        if (!root.backend || root.deletingData)
            return

        root.showDeleteConfirmation = false
        root.deletingData = true
        root.storageResult = "Deleting Astro local data..."

        root.backend.deleteAllData()
    }

    // Handle completion and errors from the existing backend.
    Connections {
        target: root.backend

        onDataDeleted: {
            root.deletingData = false
            root.existingStorage = false

            unlockPassphrase.text = ""
            confirmPassphrase.text = ""
            unlockPin.text = ""
            homeserverField.text = "https://matrix.org"
            matrixUsername.text = ""
            matrixPassword.text = ""

            root.storageResult =
                "All local data deleted. Create new encrypted storage to continue."

            console.log("ASTRO: All local data deleted.")
        }

            onDataDeletionFinished: {
            root.deletingData = false

            if (!deleted) {
                root.storageResult = deletionError.length > 0
                    ? deletionError
                    : "Could not delete Astro local data."

                if (logoutAttempted && !logoutSucceeded) {
                    root.storageResult +=
                        " Matrix logout could not be confirmed."
                }

                console.log(
                    "ASTRO: Local deletion failed:",
                    deletionError
                )
                return
            }

            if (!storageWasUnlocked) {
                root.storageResult =
                    "Local data deleted. Encrypted storage was locked, " +
                    "so Astro could not verify or log out the saved Matrix session. " +
                    "Revoke this device from another Matrix session if necessary."

            } else if (logoutAttempted && logoutSucceeded) {
                root.storageResult =
                    "All local data deleted. This Astro device was also logged out of Matrix."

            } else if (logoutAttempted) {
                root.storageResult =
                    "All local data deleted, but Matrix logout could not be confirmed. " +
                    "You may need to revoke this device from another Matrix session."

                if (logoutError.length > 0)
                    console.log("ASTRO: Matrix logout warning:", logoutError)

            } else {
                root.storageResult =
                    "All local data deleted. No active Matrix session was found."
            }

            console.log("ASTRO: Local data deletion finished.")
        }

        onStorageStatusChanged: {
                if (root.deletingData)
                    return

                console.log("ASTRO: Storage status:", status)

                var lowerStatus = status.toLowerCase()

                if (lowerStatus.indexOf("incorrect passphrase") !== -1 ||
                    lowerStatus.indexOf("could not decrypt") !== -1) {

                    root.storageResult =
                        "Unable to unlock Astro. Your storage passphrase may be incorrect. Please try again."

                } else if (lowerStatus.indexOf("could not open") !== -1 ||
                        lowerStatus.indexOf("storage") !== -1 &&
                        lowerStatus.indexOf("failed") !== -1) {

                    root.storageResult =
                        "Unable to open encrypted storage. Please check your passphrase and try again."

                } else {
                    root.storageResult = status
                }
            }
    }

    // Encrypted storage panel.
    Rectangle {
        anchors.fill: parent
        color: root.themeManager ? root.themeManager.values["background.page"] : (root.themeManager ? root.themeManager.values["login.input_background"] : "#101820")
        visible: !backend.storageReady

        LoginBackgroundAnimation {
            anchors.fill: parent
            animationStyle: root.themeManager && root.themeManager.themeId === "christmas" ? "none" : (root.loginAnimationsEnabled && root.themeManager && root.themeManager.values["login.animation"] ? root.themeManager.values["login.animation"] : "none")
            accentColour: root.themeManager && root.themeManager.values["login.accent"] ? root.themeManager.values["login.accent"] : "#C34E78"
            secondaryColour: root.themeManager && root.themeManager.values["login.accent_secondary"] ? root.themeManager.values["login.accent_secondary"] : "#E58EAC"
            fallingLeavesEnabled: root.themeManager && root.themeManager.values["loading.leaves"] === "black"
        }

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: unlockContent.height + units.gu(3)
            clip: true

            Column {
                id: unlockContent

                width: parent.width
                spacing: units.gu(2)

                Item {
                    width: parent.width
                    height: units.gu(7)
                }

                Item {
                    width: parent.width
                    height: units.gu(9 * root.themeTextScale)

                    // A soft radial amber halo behind the Christmas star.
                    // Canvas keeps this self-contained without extra modules.
                    Canvas {
                        anchors.centerIn: parent
                        width: units.gu(16)
                        height: units.gu(12)
                        visible: root.themeManager &&
                                 root.themeManager.themeId === "christmas"

                        onPaint: {
                            var ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            // Use the smaller canvas dimension so the radial
                            // gradient reaches transparency before either edge.
                            var glowRadius = Math.min(width, height) * 0.48
                            var glow = ctx.createRadialGradient(
                                width / 2, height / 2, 0,
                                width / 2, height / 2, glowRadius
                            )
                            glow.addColorStop(0, "#66F6A64A")
                            glow.addColorStop(0.48, "#26F6A64A")
                            glow.addColorStop(1, "#00F6A64A")
                            ctx.fillStyle = glow
                            ctx.fillRect(0, 0, width, height)
                        }

                        onVisibleChanged: requestPaint()
                    }

                    Text {
                        id: welcomeLogo

                        font.family: root.themeFontFamily
                        anchors.centerIn: parent
                        text: "✦"
                        color: root.themeManager ? root.themeManager.values["login.logo_colour"] : "#80B9E8"
                        font.pixelSize: units.gu(8 * root.themeTextScale)
                        // Sakura's star gently recedes into the page background.
                        // This is deliberately a one-way fade: it never brightens
                        // again and settles at a visible, low-opacity level.
                        opacity: root.themeManager &&
                                 root.themeManager.values["login.logo_fade"] === "pulse"
                                 ? 0.42 : 1.0

                        Component.onCompleted: {
                            if (root.themeManager &&
                                root.themeManager.values["login.logo_fade"] === "pulse") {
                                Qt.callLater(function() {
                                    welcomeLogoFade.start()
                                })
                            }
                        }

                        NumberAnimation {
                            id: welcomeLogoFade
                            target: welcomeLogo
                            property: "opacity"
                            from: 0.42
                            to: 0.18
                            duration: 7000
                            easing.type: Easing.InQuad
                        }
                    }
                }

                Text {

                    font.family: root.themeHeadingFontFamily
                    width: parent.width
                    text: root.existingStorage
                          ? "Welcome back"
                          : "Welcome to Astro"

                    color: root.themeManager ? root.themeManager.values["login.welcome_text"] : "white"
                    font.pixelSize: units.gu(3 * root.themeTextScale)
                    font.bold: true
                    horizontalAlignment: Text.AlignHCenter
                }

                Text {

                    font.family: root.themeFontFamily
                    width: parent.width - units.gu(6)
                    anchors.horizontalCenter: parent.horizontalCenter

                    text: root.existingStorage
                          ? "Unlock your encrypted Astro storage to continue."
                          : "Create encrypted storage to protect your Matrix account data."

                    color: root.themeManager ? root.themeManager.values["text.secondary"] : "#9aabba"
                    font.pixelSize: units.gu(1.8 * root.themeTextScale)
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                }

                Item {
                    width: parent.width
                    height: units.gu(2)
                }

                Column {
                    width: Math.min(
                        parent.width - units.gu(6),
                        units.gu(42)
                    )

                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: units.gu(1.5)

                    Column {
                        width: parent.width
                        visible: root.existingStorage && root.backend && root.backend.storagePinConfigured
                        spacing: units.gu(0.8)

                        Text {
                            width: parent.width
                            text: "STORAGE PIN"
                            color: root.themeManager ? root.themeManager.values["text.secondary"] : "#91A4B5"
                            font.bold: true
                            font.pixelSize: units.gu(1.5 * root.themeTextScale)
                        }

                        ThemedTextField {
                            themeManager: root.themeManager
                            id: unlockPin
                            width: parent.width
                            placeholderText: "Enter your PIN (6+ digits)"
                            echoMode: TextInput.Password
                            inputMethodHints: Qt.ImhDigitsOnly
                            validator: RegExpValidator { regExp: /^[0-9]{6,64}$/ }
                            onAccepted: root.openAstroStorageWithPin()
                        }

                        Button {
                            width: parent.width
                            text: "Unlock with PIN"
                            enabled: unlockPin.text.length >= 6 && !root.deletingData
                            onClicked: root.openAstroStorageWithPin()
                        }
                    }

                    Text {

                        font.family: root.themeFontFamily
                        text: "STORAGE PASSPHRASE"
                        color: root.themeManager ? root.themeManager.values["text.secondary"] : (root.themeManager ? root.themeManager.values["login.muted"] : "#91A4B5")
                        font.bold: true
                        font.pixelSize: units.gu(1.5 * root.themeTextScale)
                    }

                    ThemedTextField {
                        themeManager: root.themeManager
                        id: unlockPassphrase

                        width: parent.width
                        placeholderText: "Enter passphrase"
                        echoMode: TextInput.Password

                        onAccepted: {
                            if (root.existingStorage) {
                                root.openAstroStorage()
                            } else {
                                confirmPassphrase.forceActiveFocus()
                            }
                        }
                    }

                    Text {

                        font.family: root.themeFontFamily
                        visible: !root.existingStorage

                        text: "CONFIRM PASSPHRASE"
                        color: root.themeManager ? root.themeManager.values["text.secondary"] : (root.themeManager ? root.themeManager.values["login.muted"] : "#91A4B5")
                        font.bold: true
                        font.pixelSize: units.gu(1.5 * root.themeTextScale)
                    }

                    ThemedTextField {
                        themeManager: root.themeManager
                        id: confirmPassphrase

                        width: parent.width
                        visible: !root.existingStorage
                        placeholderText: "Confirm passphrase"
                        echoMode: TextInput.Password

                        onAccepted: root.openAstroStorage()
                    }

                    Button {
                        width: parent.width

                        text: root.existingStorage
                              ? "Unlock Astro"
                              : "Create Encrypted Storage"

                        enabled: !root.deletingData &&
                                 unlockPassphrase.text.length > 0 &&
                                 (root.existingStorage ||
                                  confirmPassphrase.text.length > 0)

                        onClicked: root.openAstroStorage()
                    }

                    Text {

                        font.family: root.themeFontFamily
                        width: parent.width

                        text: root.storageResult
                        color: root.storageResult.indexOf("successfully") !== -1
                               ? (root.themeManager ? root.themeManager.values["login.success_muted"] : "#75C995")
                               : (root.themeManager ? root.themeManager.values["login.muted"] : "#91A4B5")

                        font.pixelSize: units.gu(1.6 * root.themeTextScale)
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                    }

                    Rectangle {
                        width: parent.width
                        height: units.gu(5)
                        radius: units.gu(1)
                        color: "transparent"

                        Text {

                            font.family: root.themeFontFamily
                            anchors.centerIn: parent

                            text: "Clear local data"
                            color: (root.themeManager ? root.themeManager.values["login.error_muted"] : "#E57373")
                            font.pixelSize: units.gu(1.7 * root.themeTextScale)
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: !root.deletingData

                            onClicked: {
                                root.showDeleteConfirmation = true
                            }
                        }
                    }
                }
            }
        }
    }

    // Matrix sign-in panel.
    Rectangle {
        anchors.fill: parent
        color: (root.themeManager ? root.themeManager.values["login.input_background"] : "#101820")
        visible: backend.storageReady

        LoginBackgroundAnimation {
            anchors.fill: parent
            animationStyle: root.themeManager && root.themeManager.themeId === "christmas" ? "none" : (root.loginAnimationsEnabled && root.themeManager && root.themeManager.values["login.animation"] ? root.themeManager.values["login.animation"] : "none")
            accentColour: root.themeManager && root.themeManager.values["login.accent"] ? root.themeManager.values["login.accent"] : "#C34E78"
            secondaryColour: root.themeManager && root.themeManager.values["login.accent_secondary"] ? root.themeManager.values["login.accent_secondary"] : "#E58EAC"
            fallingLeavesEnabled: root.themeManager && root.themeManager.values["loading.leaves"] === "black"
        }

        Column {
            width: Math.min(
                parent.width - units.gu(6),
                units.gu(42)
            )

            anchors.centerIn: parent
            spacing: units.gu(2)

            Text {

                font.family: root.themeFontFamily
                width: parent.width
                text: "Connect to Matrix"
                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                font.pixelSize: units.gu(3 * root.themeTextScale)
                font.bold: true
                horizontalAlignment: Text.AlignHCenter
            }

            Text {

                font.family: root.themeFontFamily
                width: parent.width
                text: "Sign in with your Matrix account."
                color: root.themeManager ? root.themeManager.values["text.secondary"] : "#9aabba"
                font.pixelSize: units.gu(1.8 * root.themeTextScale)
                horizontalAlignment: Text.AlignHCenter
            }

            Text {

                font.family: root.themeFontFamily
                text: "HOMESERVER"
                color: root.themeManager ? root.themeManager.values["text.secondary"] : (root.themeManager ? root.themeManager.values["login.muted"] : "#91A4B5")
                font.bold: true
                font.pixelSize: units.gu(1.5 * root.themeTextScale)
            }

            ThemedTextField {
                        themeManager: root.themeManager
                id: homeserverField

                width: parent.width
                text: "https://matrix.org"
                placeholderText: "https://matrix.org"

                onAccepted: matrixUsername.forceActiveFocus()
            }

            Text {

                font.family: root.themeFontFamily
                text: "USERNAME"
                color: root.themeManager ? root.themeManager.values["text.secondary"] : (root.themeManager ? root.themeManager.values["login.muted"] : "#91A4B5")
                font.bold: true
                font.pixelSize: units.gu(1.5 * root.themeTextScale)
            }

            ThemedTextField {
                        themeManager: root.themeManager
                id: matrixUsername

                width: parent.width
                placeholderText: "Matrix username"

                onAccepted: matrixPassword.forceActiveFocus()
            }

            Text {

                font.family: root.themeFontFamily
                text: "PASSWORD"
                color: root.themeManager ? root.themeManager.values["text.secondary"] : (root.themeManager ? root.themeManager.values["login.muted"] : "#91A4B5")
                font.bold: true
                font.pixelSize: units.gu(1.5 * root.themeTextScale)
            }

            ThemedTextField {
                        themeManager: root.themeManager
                id: matrixPassword

                width: parent.width
                placeholderText: "Matrix password"
                echoMode: TextInput.Password

                onAccepted: root.signInToMatrix()
            }

            Button {
                width: parent.width
                text: "Sign in"

                enabled: !root.deletingData &&
                         homeserverField.text.trim().length > 0 &&
                         matrixUsername.text.trim().length > 0 &&
                         matrixPassword.text.length > 0

                onClicked: root.signInToMatrix()
            }

            Text {

                font.family: root.themeFontFamily
                width: parent.width
                text: root.storageResult
                color: root.storageResult.indexOf("successful") !== -1
                       ? (root.themeManager ? root.themeManager.values["login.success_muted"] : "#75C995")
                       : (root.themeManager ? root.themeManager.values["login.muted"] : "#91A4B5")

                font.pixelSize: units.gu(1.6 * root.themeTextScale)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
            }

            Rectangle {
                width: parent.width
                height: units.gu(5)
                radius: units.gu(1)
                color: "transparent"

                Text {

                    font.family: root.themeFontFamily
                    anchors.centerIn: parent

                    text: "Clear local data"
                    color: (root.themeManager ? root.themeManager.values["login.error_muted"] : "#E57373")
                    font.pixelSize: units.gu(1.7 * root.themeTextScale)
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: !root.deletingData

                    onClicked: {
                        root.showDeleteConfirmation = true
                    }
                }
            }
        }
    }

    // Delete confirmation overlay.
    Rectangle {
        anchors.fill: parent

        visible: root.showDeleteConfirmation
        color: (root.themeManager ? root.themeManager.values["login.dialog_scrim"] : "#99000000")
        z: 100

        MouseArea {
            anchors.fill: parent
        }

        Rectangle {
            width: Math.min(
                parent.width - units.gu(6),
                units.gu(45)
            )

            height: units.gu(46)

            anchors.centerIn: parent

            radius: units.gu(2)
            color: root.themeManager ? root.themeManager.values["header.background"] : "#1B2935"
            border.color: (root.themeManager ? root.themeManager.values["login.error_muted"] : "#E57373")
            border.width: 1

            Column {
                anchors {
                    fill: parent
                    margins: units.gu(3)
                }

                spacing: units.gu(2)

                Text {

                    font.family: root.themeFontFamily
                    width: parent.width

                    text: "Delete all Astro data?"
                    color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                    font.pixelSize: units.gu(2.5 * root.themeTextScale)
                    font.bold: true

                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                }

                Text {

                    font.family: root.themeFontFamily
                    width: parent.width

                    text: "This will permanently delete your encrypted Astro storage, Matrix session, local messages, cached media, downloaded files and other application data.\n\nYou will need to create new encrypted storage and sign in again.\n\nThis action cannot be undone."

                    color: root.themeManager ? root.themeManager.values["text.secondary"] : (root.themeManager ? root.themeManager.values["login.info"] : "#C4CED6")
                    font.pixelSize: units.gu(1.7 * root.themeTextScale)

                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                }

                Item {
                    width: parent.width
                    height: units.gu(1)
                }

                Button {
                    width: parent.width
                    text: "Cancel"

                    enabled: !root.deletingData

                    onClicked: {
                        root.showDeleteConfirmation = false
                    }
                }

                Button {
                    width: parent.width
                    text: root.deletingData
                          ? "Deleting..."
                          : "Delete Everything"

                    color: LomiriColors.red
                    enabled: !root.deletingData

                    onClicked: root.deleteLocalData()
                }
            }
        }
    }
}
