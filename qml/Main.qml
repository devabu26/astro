
import QtQuick 2.7
import QtQuick.Window 2.2
import Qt.labs.settings 1.0
import Lomiri.Components 1.3
import QtMultimedia 5.0
import Astro.Backend 1.0
import "Components"
import "Settings"

MainView {
    id: root
    objectName: "mainView"
    applicationName: "astro.madabu"


    // =========================================================
    // Application properties
    // =========================================================

    // Boolean state
    property bool applicationWasBackgrounded: false
    readonly property bool applicationActive:
        Qt.application.state === Qt.ApplicationActive
    property bool existingStorage: astroBackend.hasExistingStorage()
    property bool incomingCall: false
    property bool matrixAuthenticated: false
    property bool matrixRestoring: false
    property bool matrixRoomsReady: false
    property bool pendingEncryptedActivitySync: false
    property bool pendingIncomingCallPush: false
    property bool showingCallPage: false
    property bool showingRoomInformation: false
    property bool showingProfileInformation: false
    property string profileReturnPage: "chat"
    property bool ownProfileRequestPending: false
    property bool showingSettings: false
    readonly property bool startupEffectsReady: !root.matrixAuthenticated ||
        (chatPage && chatPage.initialRoomPopulationComplete)
    property bool startupRoutingDecided: false
    property bool startupUnlockPending: false

    // Timestamp values
    property double lastEncryptedActivitySyncAt: 0
    property double lastNotificationUrlAt: 0
    property double pendingIncomingCallExpiry: 0

    // Real-valued state
    property real sideBannerOpacity: loginAnimationPreferences.sideBannerOpacity
    property real sideBannerWidth: loginAnimationPreferences.sideBannerWidth

    // String state
    property string profileUserId: ""
    property bool profileIsOwn: false
    property string profileUserName: ""
    property string profileAvatarUrl: ""
    property string profileAvatarMxcUri: ""
    property string callRoomId: ""
    property string callRoomName: ""
    property string lastNotificationUrl: ""
    property string pendingIncomingCallAvatarRequestKey: ""
    property string pendingIncomingCallIntent: "unknown"
    property string pendingIncomingCallNotificationRoomId: ""
    property string pendingIncomingCallNotificationTag: ""
    property string activeIncomingCallNotificationTag: ""
    property string pendingIncomingCallSender: ""
    property string pendingNotificationCallAction: ""
    property string pendingNotificationCallActionEventId: ""
    property string pendingNotificationCallActionRoomId: ""
    property string pendingNotificationCallTag: ""
    property string pendingNotificationEventId: ""
    property string pendingNotificationRoomId: ""
    property string sideBannerDensity: loginAnimationPreferences.sideBannerDensity
    property string sideBannerDisplay:
        loginAnimationPreferences.sideBannerDisplay === "theme"
            ? (astroThemeManager.values["side_banners.display"] || "none")
            : loginAnimationPreferences.sideBannerDisplay
    property string sideBannerStyle:
        loginAnimationPreferences.sideBannerStyle === "theme"
            ? (astroThemeManager.themeId === "gothic" ? "gothic"
               : astroThemeManager.themeId === "romana" ? "botanical"
               : astroThemeManager.themeId === "christmas" ? "deco" : "minimal")
            : loginAnimationPreferences.sideBannerStyle
    property string storageResult:
        "Enter your storage passphrase to continue."

    // Object and collection references
    property var pendingLiveIncomingCalls: []

    ThemeManager {
        id: astroThemeManager

        Component.onCompleted: {
            setThemeDirectory(Qt.resolvedUrl("../assets/themes/"))
            root.logThemeDiagnostics("ThemeManager ready")
            if (lastError())
                console.warn("ASTRO_THEME: Could not initialise themes:", lastError())
            Qt.callLater(root.maybeShowChristmasThemePrompt)
        }
    }

    function saveLanguagePreference(languageCode) {
        var requestedLanguage = String(languageCode || "")

        // Write through the Settings API explicitly. Reading the QML
        // property immediately after assignment only verifies its in-memory
        // value; value() reads the persisted QSettings entry.
        generalPreferences.language = requestedLanguage
        generalPreferences.setValue("language", requestedLanguage)
        generalPreferences.sync()

        var storedLanguage = String(
            generalPreferences.value("language", "") || ""
        )
        generalPreferences.language = storedLanguage
        console.info(
            "ASTRO_LANGUAGE: stored preference",
            storedLanguage === "" ? "system" : storedLanguage
        )
        if (storedLanguage !== requestedLanguage) {
            console.warn(
                "ASTRO_LANGUAGE: preference mismatch",
                "requested:", requestedLanguage,
                "stored:", storedLanguage
            )
        }

        astroTranslationManager.setLanguage(
            storedLanguage,
            Qt.resolvedUrl("i18n/")
        )
        return storedLanguage === requestedLanguage
    }

    function logThemeDiagnostics(source) {
        if (!astroThemeManager) {
            console.warn("ASTRO_THEME_DIAG:", source, "ThemeManager is NULL")
            return
        }
        console.log("ASTRO_THEME_DIAG:", source,
            "theme:", astroThemeManager.themeId,
            "name:", astroThemeManager.themeName,
            "page:", astroThemeManager.values["background.page"],
            "surface:", astroThemeManager.values["background.surface"],
            "navigation:", astroThemeManager.values["navigation.background"],
            "header:", astroThemeManager.values["header.background"])
    }
    function maybeShowChristmasThemePrompt() {
        var year = new Date().getFullYear()
        if (new Date().getMonth() !== 11 || loginAnimationPreferences.christmasThemePromptYear >= year) return
        if (astroThemeManager.themeId === "christmas") {
            loginAnimationPreferences.christmasThemePromptYear = year
            return
        }
        loginAnimationPreferences.christmasThemePromptYear = year
        christmasThemePrompt.visible = true
    }

    function openSettingsPage() {
        // Start at the settings category menu, not inside a category.
        // This keeps the submenu list visible on both narrow and wide layouts.
        settingsPage.settingsSearchText = ""
        settingsPage.settingsSearchResults = []
        settingsPage.pendingSearchSettingId = ""
        settingsPage.selectCategory("")
        showingProfileInformation = false
        showingRoomInformation = false
        showingSettings = true
    }

    function openCallPage(roomId, roomName, startImmediately, startWithVideo) {
        if (!roomId)
            return

        callPage.startWithVideo = startWithVideo === true
        root.callRoomId = roomId
        root.callRoomName = roomName || ""
        root.showingRoomInformation = false
        root.showingCallPage = true

        if (startImmediately) {
            // Let CallPage receive its room, audio and membership bindings
            // before asking it to join and start the LiveKit audio session.
            Qt.callLater(function() {
                if (root.showingCallPage && root.callRoomId === roomId)
                    callPage.startCall()
            })
        }
    }
    Connections {
        target: Qt.application

        onStateChanged: {
            console.info(
                "ASTRO_BACKGROUND_CAMERA: application state changed",
                Qt.application.state,
                "callVisible:", root.showingCallPage,
                "authenticated:", root.matrixAuthenticated
            )

            if (Qt.application.state === Qt.ApplicationActive) {
                if (root.matrixAuthenticated
                    && root.applicationWasBackgrounded) {
                    astroBackend.resumeMatrixSync()
                }

                root.applicationWasBackgrounded = false
                Qt.callLater(root.showPendingLiveIncomingCalls)
            } else {
                if (root.matrixAuthenticated)
                    root.applicationWasBackgrounded = true
            }
        }
    }

    Settings {
        id: loginAnimationPreferences
        category: "Appearance"
        // Boolean state
        property bool loginAnimationsEnabled: true

        // Integer state
        property int christmasThemePromptYear: 0

        // Real-valued state
        property real sideBannerOpacity: 0.82
        property real sideBannerWidth: 2.4

        // String state: "theme" follows the active theme; explicit selections persist.
        property string sideBannerDensity: "normal"
        property string sideBannerDisplay: "theme"
        property string sideBannerStyle: "theme"
    }

    Settings {
        id: generalPreferences
        category: "General"
        property string language: ""
        // Date and time presentation for message timelines.
        property string dateFormat: "locale"
        property string customDateFormat: "d MMM yyyy"
        property string timeFormat: "24h"
    }

    Settings {
        id: chatPreferences
        category: "Chats & Rooms"
        property bool sendReadReceiptsEnabled: true
        property bool typingIndicatorsEnabled: true
        property bool groupConsecutiveMessages: true
        property string messageAvatarDisplayMode: "default"
    }

    Settings {
        id: mediaPreferences
        category: "Media"
        // Boolean preferences
        property bool gifSupportEnabled: true
        property bool linkPreviewsEnabled: true
        property bool gifWikimediaEnabled: true
        property bool gifOpenverseEnabled: true
        property bool gifCitiesEnabled: true
        property bool gifFediverseEnabled: true
        property bool gifPixelfedEnabled: true
        // Specialist Threadiverse community searches are enabled by default
        // to preserve the current broad reaction/meme GIF discovery behaviour.
        property bool gifFediverseNsfwEnabled: false
        property bool gifFediverseReactionGifsEnabled: true
        property bool gifFediverseGifsEnabled: true
        property bool gifFediverseMemesEnabled: true
        property bool gifFediverseShitpostsEnabled: true
        property bool gifFediverseMicroblogMemesEnabled: true
        property bool gifFediverseFunnyEnabled: true
        // Every community shown in Media Settings must have a declared
        // persistent Settings property. Missing dynamic keys evaluate to
        // undefined and cannot be toggled reliably from the Repeater.
        property bool gifFediverseProgrammerHumorEnabled: true
        property bool gifFediversePeopleTwitterEnabled: true
        property bool gifFediverse196Enabled: true
        property bool gifFediverseMildlyInfuriatingEnabled: true
        property bool gifFediverseLinuxMemesEnabled: true
        property bool gifFediverseTenforwardEnabled: true
        property bool gifFediverseGreentextEnabled: true
        property bool gifFediverseCommunityOptionsExpanded: false

        // String preferences
        // JSON array of additional public Mastodon-compatible domains.
        property string gifFediverseCustomInstancesJson: "[]"
        // JSON arrays of additional public Lemmy and PieFed domains.
        property string gifLemmyCustomInstancesJson: "[]"
        property string gifPieFedCustomInstancesJson: "[]"
    }

    Settings {
        id: audioPreferences
        category: "Calls"
        // Persisted call-processing preferences consumed by CallPage and the
        // native LiveKit/WebRTC APM pipeline (including the speaker echo reference).
        property bool echoCancellationEnabled: true
        property bool noiseSuppressionEnabled: true
        property bool highPassFilterEnabled: true
        property bool automaticMicrophoneGainEnabled: false
    }

    Settings {
        id: notificationPreferences
        category: "Notifications"
        // Boolean preferences
        property bool bannerNotificationsEnabled: true
        property bool pushNotificationsEnabled: true
        property bool showCallerNameInCallNotifications: true

        // String preferences
        property string privacyLevel: "sender_room"

        onBannerNotificationsEnabledChanged: {
            if (!bannerNotificationsEnabled && notificationBanner)
                notificationBanner.clearNotifications()
        }
    }

    function requestEncryptedActivitySync() {
        if (!pendingEncryptedActivitySync)
            return

        if (!matrixAuthenticated)
            return

        // Multiple encrypted events can produce a burst of generic pushes.
        // A single sync restart is enough to catch up with all of them.
        var now = Date.now()
        if (lastEncryptedActivitySyncAt > 0
            && now - lastEncryptedActivitySyncAt < 15000)
            return

        pendingEncryptedActivitySync = false
        lastEncryptedActivitySyncAt = now
        console.info("ASTRO PUSH: requesting Matrix sync to decrypt encrypted activity")
        astroBackend.resumeMatrixSync()
    }

    onMatrixAuthenticatedChanged: {
        if (matrixAuthenticated && pendingEncryptedActivitySync)
            Qt.callLater(root.requestEncryptedActivitySync)
    }

    function handlePushNotification(payload) {
        try {
            var envelope = JSON.parse(payload)
            var data = envelope.message || envelope

            if (typeof data === "string")
                data = JSON.parse(data)

            var notification = envelope.notification || {}
            var card = notification.card || {}

            if (data.kind === "incoming_call") {
                var callRoomId = data.room_id || envelope.room_id || ""
                var callEventId = data.event_id || envelope.event_id || ""
                var callExpiry = Number(data.expires_at_ms) || 0

                if (!callRoomId || !callEventId)
                    return

                if (callExpiry > 0 && callExpiry <= Date.now()) {
                    notificationPushClient.clearPersistent([
                        "astro-call-" + callEventId
                    ])
                    return
                }

                // Preserve the persistent notification tag so the matching
                // in-app call banner can clear the correct card when handled.
                root.pendingIncomingCallNotificationTag = notification.tag || envelope.tag || ""
                root.pendingIncomingCallNotificationRoomId = callRoomId

                // A push is an untrusted wake-up hint, never proof of a call.
                // Only the authenticated Matrix sync handler may create the
                // actionable incoming-call banner after validating the ring.
                root.pendingEncryptedActivitySync = true
                root.requestEncryptedActivitySync()
                return
            }

            if (data.kind === "rtc_membership") {
                // Keep the stable membership notification tag for the
                // in-app banner; the membership event ID may differ from the
                // eventual ring event ID, so correlate by room.
                root.pendingIncomingCallNotificationTag = notification.tag || envelope.tag || ""
                root.pendingIncomingCallNotificationRoomId =
                    data.room_id || envelope.room_id || ""

                // MatrixRTC membership is only a wake-up hint. Let the Rust
                // sync handler validate the live state and resolve the caller.
                root.pendingEncryptedActivitySync = true
                root.requestEncryptedActivitySync()
                return
            }

            // Push payloads are wake-up hints only. They may contain ciphertext,
            // stale previews, or data that has not passed authenticated Matrix
            // decryption. Never create an in-app banner from the push itself.
            // The backend notification signal is emitted only after sync has
            // authenticated and decrypted the event.
            root.pendingEncryptedActivitySync = true
            root.requestEncryptedActivitySync()
            return
        } catch (error) {
            console.warn(
                "ASTRO: Could not parse push notification:",
                error
            )
        }
    }

    function handleNotificationUrl(argument) {
        console.warn("ASTRO PUSH TAP: argument:", String(argument))
        console.warn("ASTRO PUSH TAP: argument type:", typeof argument)

        var url = String(argument).trim()

        // Lomiri can deliver the same URI through the desktop launch
        // arguments and UriHandler during a cold start. Ignore only the
        // immediate duplicate; a later deliberate tap must still work.
        var now = new Date().getTime()
        if (url === root.lastNotificationUrl
            && now - root.lastNotificationUrlAt < 1500) {
            console.warn("ASTRO PUSH TAP: ignoring duplicate launch URI")
            return
        }
        root.lastNotificationUrl = url
        root.lastNotificationUrlAt = now

        if (url.indexOf("astro://open") !== 0) {
            console.warn("ASTRO PUSH TAP: URL prefix not recognised")
            return
        }

        var queryStart = url.indexOf("?")
        if (queryStart < 0)
            return

        var query = url.substring(queryStart + 1).split("#")[0]
        var parameters = query.split("&")
        var values = {}

        for (var i = 0; i < parameters.length; i++) {
            var pair = parameters[i].split("=")
            if (pair.length < 2)
                continue

            try {
                values[decodeURIComponent(pair[0])] =
                    decodeURIComponent(pair.slice(1).join("="))
            } catch (error) {
                console.warn("ASTRO: Invalid notification URL parameter")
            }
        }

        if (!values.room_id)
            return

        pendingNotificationRoomId = values.room_id
        pendingNotificationEventId = values.event_id || ""
        if (values.kind === "call") {
            root.pendingIncomingCallNotificationTag = values.notification_tag || ""
            root.pendingIncomingCallNotificationRoomId = values.room_id
        }

        if (values.kind === "call"
            && (values.call_action === "accept" || values.call_action === "decline")) {
            root.pendingNotificationCallAction = values.call_action
            root.pendingNotificationCallActionRoomId = values.room_id
            root.pendingNotificationCallActionEventId = values.event_id || ""
            root.pendingNotificationCallTag = values.notification_tag || ""
        }

        if (values.kind === "call") {
            // Notification URLs are also untrusted. Open the room if possible,
            // but wait for Matrix sync/decryption to authenticate the ring.
            root.pendingEncryptedActivitySync = true
            root.requestEncryptedActivitySync()
        }

        root.openPendingNotificationIfReady()
    }

    function handleLaunchArguments() {
        var args = Qt.application.arguments || []

        for (var i = 0; i < args.length; i++)
            root.handleNotificationUrl(args[i])
    }

    function requestIncomingCallAvatar(call) {
        if (!call || !call.event_id)
            return

        // The banner is populated before this asynchronous request starts.
        // Only request an avatar for the currently displayed call, and avoid
        // issuing the same request again if duplicate ring events arrive.
        var eventId = String(call.event_id)
        if (incomingCallBanner.eventId !== eventId)
            return

        var requestKey = "incoming-call:" + eventId
        if (root.pendingIncomingCallAvatarRequestKey === requestKey)
            return

        // Keep an already loaded avatar when duplicate ring events arrive.
        // A failed request clears the pending key, allowing a later duplicate        // event to make one fresh attempt.
        if (incomingCallBanner.avatarUrl !== "")
            return

        if (!astroBackend) {
            console.warn("ASTRO_CALL_AVATAR: backend unavailable")
            return
        }

        var avatarUri = String(call.avatar_url || "")
        if (!avatarUri) {
            console.info(
                "ASTRO_CALL_AVATAR: caller has no avatar URI",
                "eventId:", eventId
            )
            return
        }

        root.pendingIncomingCallAvatarRequestKey = requestKey
        console.info(
            "ASTRO_CALL_AVATAR: requesting incoming caller avatar",
            "eventId:", eventId
        )
        astroBackend.requestSenderAvatar(requestKey, avatarUri)
    }

    function removePendingLiveIncomingCall(roomId, eventId) {
        var remaining = []
        var pending = root.pendingLiveIncomingCalls || []
        for (var i = 0; i < pending.length; i++) {
            var call = pending[i]
            if (!call || call.room_id !== roomId || call.event_id !== eventId)
                remaining.push(call)
        }
        root.pendingLiveIncomingCalls = remaining
    }

    function showPendingLiveIncomingCalls() {
        if (Qt.application.state !== Qt.ApplicationActive
            || !root.matrixAuthenticated
            || !root.matrixRoomsReady)
            return

        var pending = root.pendingLiveIncomingCalls || []
        var waitingForMembershipSnapshot = []

        for (var i = 0; i < pending.length; i++) {
            var call = pending[i]
            if (!call || !call.room_id || !call.event_id)
                continue

            if (call.expires_at_ms > 0 && call.expires_at_ms <= Date.now()) {
                if (root.pendingIncomingCallNotificationRoomId === call.room_id) {
                    if (root.pendingIncomingCallNotificationTag)
                        notificationPushClient.clearPersistent([
                            root.pendingIncomingCallNotificationTag
                        ])
                    root.pendingIncomingCallNotificationTag = ""
                    root.pendingIncomingCallNotificationRoomId = ""
                }
                continue
            }

            // The ring can remain within its advertised lifetime after the
            // caller has already ended the call. Wait for the current
            // MatrixRTC snapshot, then require the caller's live membership.
            var baselineReady = chatPage.rtcMembershipBaselineRooms[call.room_id] === true
            if (!baselineReady) {
                waitingForMembershipSnapshot.push(call)
                continue
            }

            var memberships = chatPage.rtcMembershipsByRoom[call.room_id] || []
            var callerStillPresent = false
            for (var memberIndex = 0; memberIndex < memberships.length; memberIndex++) {
                if (memberships[memberIndex].sender === call.sender) {
                    callerStillPresent = true
                    break
                }
            }

            if (!callerStillPresent) {
                if (root.pendingIncomingCallNotificationRoomId === call.room_id) {
                    if (root.pendingIncomingCallNotificationTag)
                        notificationPushClient.clearPersistent([
                            root.pendingIncomingCallNotificationTag
                        ])
                    root.pendingIncomingCallNotificationTag = ""
                    root.pendingIncomingCallNotificationRoomId = ""
                }
                notificationPushClient.clearPersistent([
                    "astro-call-" + call.event_id
                ])
                if (incomingCallBanner.roomId === call.room_id
                    && incomingCallBanner.eventId === call.event_id) {
                    incomingCallAlert.alertRequested = false
                    incomingCallAlert.stop()
                    incomingCallBanner.clear()
                    if (root.activeIncomingCallNotificationTag)
                        notificationPushClient.clearPersistent([
                            root.activeIncomingCallNotificationTag
                        ])
                    root.activeIncomingCallNotificationTag = ""
                }
                if (root.pendingNotificationCallActionRoomId === call.room_id
                    && root.pendingNotificationCallActionEventId === call.event_id) {
                    root.pendingNotificationCallAction = ""
                    root.pendingNotificationCallActionRoomId = ""
                    root.pendingNotificationCallActionEventId = ""
                    root.pendingNotificationCallTag = ""
                    root.pendingNotificationRoomId = ""
                    root.pendingNotificationEventId = ""
                }
                continue
            }

            // Require the caller to remain present across a short
            // confirmation window before showing UI or playing audio. The
            // first membership snapshot after startup can briefly contain
            // stale state while Matrix finishes reconciling the room.
            var confirmedSince = Number(call.membership_confirmed_since_ms || 0)
            if (!confirmedSince) {
                call.membership_confirmed_since_ms = Date.now()
                waitingForMembershipSnapshot.push(call)
                root.incomingCallMembershipConfirmationTimer.restart()
                continue
            }
            if (Date.now() - confirmedSince < 750) {
                waitingForMembershipSnapshot.push(call)
                root.incomingCallMembershipConfirmationTimer.restart()
                continue
            }

            // Keep tracking the live ring after displaying its banner.
            // Later membership updates must be able to clear the banner when
            // the caller hangs up from another Matrix client.
            waitingForMembershipSnapshot.push(call)

            // A push and the live sync handler can report the same ring.
            // Avoid covering an already active call with a duplicate banner.
            if (root.showingCallPage && root.callRoomId === call.room_id) {
                notificationPushClient.clearPersistent([
                    "astro-call-" + call.event_id
                ])
                continue
            }

            if (root.pendingNotificationCallAction
                && root.pendingNotificationCallActionRoomId === call.room_id
                && root.pendingNotificationCallActionEventId === call.event_id) {
                var requestedAction = root.pendingNotificationCallAction
                var notificationTag = root.pendingNotificationCallTag
                root.pendingNotificationCallAction = ""
                root.pendingNotificationCallActionRoomId = ""
                root.pendingNotificationCallActionEventId = ""
                root.pendingNotificationCallTag = ""
                root.pendingNotificationRoomId = ""
                root.pendingNotificationEventId = ""
                incomingCallBanner.clear()
                if (notificationTag)
                    notificationPushClient.clearPersistent([notificationTag])
                if (requestedAction === "accept")
                    incomingCallBanner.acceptRequested(call.room_id, call.event_id)
                else
                    incomingCallBanner.declineRequested(call.room_id, call.event_id)
                continue
            }

            if (root.pendingIncomingCallNotificationTag
                && root.pendingIncomingCallNotificationRoomId === call.room_id) {
                root.activeIncomingCallNotificationTag =
                    root.pendingIncomingCallNotificationTag
                root.pendingIncomingCallNotificationTag = ""
                root.pendingIncomingCallNotificationRoomId = ""
            }

            // Establish the banner event ID before starting the asynchronous
            // avatar request. A fast backend response must not be discarded
            // because the banner has not been populated yet.
            incomingCallBanner.showIncomingCall(
                call.display_name || call.sender || "Someone",
                call.room_id,
                call.event_id,
                call.call_intent || "unknown",
                call.expires_at_ms || 0
            )
            root.requestIncomingCallAvatar(call)
        }

        // Do not discard a live ring just because its membership snapshot has
        // not arrived yet. The snapshot update calls this function again.
        root.pendingLiveIncomingCalls = waitingForMembershipSnapshot
    }

    // Recheck membership after the confirmation window even if no further
    // membership update arrives. This prevents an initial stale snapshot from
    // briefly ringing before the authoritative state replaces it.
    Timer {
        id: incomingCallMembershipConfirmationTimer
        interval: 750
        repeat: false
        onTriggered: root.showPendingLiveIncomingCalls()
    }

    function openPendingNotificationIfReady() {
        if (!matrixAuthenticated
            || !matrixRoomsReady
            || !pendingNotificationRoomId
            || root.pendingNotificationCallAction)
            return

        var roomId = pendingNotificationRoomId
        var eventId = pendingNotificationEventId
        var isIncomingCall = pendingIncomingCallPush
        var callSender = pendingIncomingCallSender
        var callIntent = pendingIncomingCallIntent
        var callExpiry = pendingIncomingCallExpiry

        pendingNotificationRoomId = ""
        pendingNotificationEventId = ""
        pendingIncomingCallPush = false
        pendingIncomingCallSender = ""
        pendingIncomingCallIntent = "unknown"
        pendingIncomingCallExpiry = 0

        console.warn("ASTRO PUSH TAP: opening room:", roomId)
        console.warn("ASTRO PUSH TAP: event:", eventId)

        root.showingSettings = false
        if (isIncomingCall) {
            if (callExpiry > 0 && callExpiry <= Date.now()) {
                notificationPushClient.clearPersistent([
                    "astro-call-" + eventId
                ])
                return
            }
            // A notification tap is not evidence that the call is
            // active. Never create a banner or start the ringtone from this
            // navigation path; the authenticated live-sync path performs the
            // membership check before presenting an incoming call.
            notificationPushClient.clearPersistent([
                "astro-call-" + eventId
            ])
            chatPage.openNotification(roomId, eventId)
            return
        }

        // Do not tear down or hide an active call just because a
        // message notification was tapped.
        chatPage.openNotification(roomId, eventId)
    }

    // =========================================================
    // Backend instance
    // =========================================================

    Backend {
        id: astroBackend
    }

    TranslationManager {
        id: astroTranslationManager
    }

    Connections {
        target: astroBackend
        onSenderAvatarRetrieved: {
            if (requestKey === "own-profile") {
                root.profileAvatarUrl = dataUrl
                return
            }

            var expectedKey = "incoming-call:" +
                    String(incomingCallBanner.eventId || "")
            if (!incomingCallBanner.eventId
                || requestKey !== expectedKey
                || requestKey !== root.pendingIncomingCallAvatarRequestKey)
                return

            // Clear the in-flight key only after confirming this response
            // belongs to the banner that is still on screen.
            root.pendingIncomingCallAvatarRequestKey = ""
            incomingCallBanner.avatarUrl = dataUrl
            console.info(
                "ASTRO_CALL_AVATAR: incoming caller image received",
                "eventId:", incomingCallBanner.eventId,
                "dataUrlLength:", String(dataUrl || "").length
            )
        }

        onSenderAvatarFailed: {
            if (requestKey === "own-profile") {
                console.warn("ASTRO_PROFILE: Could not load own profile avatar:", error)
                return
            }

            var expectedKey = "incoming-call:" +
                    String(incomingCallBanner.eventId || "")
            if (requestKey !== root.pendingIncomingCallAvatarRequestKey)
                return

            root.pendingIncomingCallAvatarRequestKey = ""
            console.warn(
                "ASTRO_CALL_AVATAR: incoming caller image request failed",
                "eventId:", incomingCallBanner.eventId,
                "error:", error
            )

            // Do not retry in a tight loop. A subsequent duplicate/live ring
            // update can safely retry now that the pending key is cleared.
            if (requestKey !== expectedKey)
                return
        }
    }

    // Keep native Qt Quick window/exposure diagnostics attached while testing
    // screen-share teardown. This item has no visual content or hit area.
    RenderLifecycleMonitor {
        id: renderLifecycleMonitor
        width: 0
        height: 0
        visible: false
        monitoringEnabled: true
    }

    Component.onCompleted: {
        // Force QSettings to reload from disk, then read the persisted
        // General/language entry instead of trusting the cached QML property.
        generalPreferences.sync()
        var storedLanguage = String(
            generalPreferences.value("language", "") || ""
        )
        generalPreferences.language = storedLanguage
        console.info(
            "ASTRO_LANGUAGE: startup preference",
            storedLanguage === "" ? "system" : storedLanguage
        )
        astroTranslationManager.setLanguage(
            storedLanguage,
            Qt.resolvedUrl("i18n/")
        )

        astroBackend.setPushPrivacyLevel(
            notificationPreferences.privacyLevel
        )
        astroBackend.setPushNotificationsEnabled(
            notificationPreferences.pushNotificationsEnabled
        )
        root.handleLaunchArguments()

        // Attempt automatic storage unlock after the backend and launch
        // arguments have been initialised. Keep this in the existing root
        // completion handler: QML permits only one Component.onCompleted
        // assignment per object.
        Qt.callLater(function() {
            if (!astroBackend.requireStoragePasswordAtStartup
                && astroBackend.automaticStorageUnlockAvailable
                && astroBackend.hasExistingStorage()) {
                root.startupUnlockPending = true
                if (!astroBackend.tryAutomaticStorageUnlock())
                    root.startupUnlockPending = false
            }
            // Do not instantiate LoginPage until this startup decision is made.
            root.startupRoutingDecided = true
        })
    }

    Connections {
        target: UriHandler

        onOpened: {
            for (var i = 0; i < uris.length; i++)
                root.handleNotificationUrl(uris[i])
        }
    }

    // Register Astro with the Ubuntu Touch push service.
    NotificationPushClient {
        id: notificationPushClient

        onPushTokenAvailable: {
            astroBackend.setPushToken(token)
        }

        onNotificationReceived: {
            root.handlePushNotification(payload)
        }
    }

    // =========================================================
    // Backend signals
    // =========================================================

    Connections {
        target: astroBackend

        // -----------------------------------------------------
        // Current account profile
        // -----------------------------------------------------

        onMatrixAccountProfileRetrieved: {
            if (!root.ownProfileRequestPending)
                return
            root.ownProfileRequestPending = false
            if (error && error.length > 0) {
                console.warn("ASTRO_PROFILE: Could not open own profile:", error)
                return
            }
            try {
                var profile = JSON.parse(json || "{}")
                var userId = String(profile.user_id || "").trim()
                if (!userId) {
                    console.warn("ASTRO_PROFILE: Account profile did not include a Matrix user ID")
                    return
                }
                root.profileUserId = userId
                root.profileUserName = profile.display_name || userId
                root.profileIsOwn = true
                root.profileAvatarUrl = ""
                root.profileAvatarMxcUri = profile.avatar_url || ""
                root.profileReturnPage = "settings"
                root.showingSettings = false
                root.showingRoomInformation = false
                root.showingProfileInformation = true
                if (root.profileAvatarMxcUri)
                    astroBackend.requestSenderAvatar("own-profile", root.profileAvatarMxcUri)
            } catch (profileError) {
                console.warn("ASTRO_PROFILE: Could not parse own account profile:", profileError)
            }
        }

        // -----------------------------------------------------
        // Storage status
        // -----------------------------------------------------

        onStorageStatusChanged: {
            root.storageResult = status
            root.existingStorage = astroBackend.hasExistingStorage()

            // A failed automatic unlock must reveal the normal unlock page.
            // Keep it unloaded for the initial "Opening..." status and while
            // a successful storage open proceeds into Matrix session restore.
            if (root.startupUnlockPending
                && !astroBackend.storageReady
                && status !== "Opening encrypted storage...") {
                root.startupUnlockPending = false
            }

            chatPage.storageResult = status

            // A failed network room sync has no final rooms response.
            // Stop the loading animation while retaining cached rooms.
            if (status.indexOf("Matrix room sync failed:") === 0) {
                chatPage.stopRoomLoading()
            }

            if (!astroBackend.storageReady) {
                root.matrixAuthenticated = false
                root.matrixRestoring = false
                root.matrixRoomsReady = false
                chatPage.stopRoomLoading()
            }
        }

        onMatrixSessionRestoreStarted: {
            root.matrixRestoring = true
            root.storageResult = "Restoring your Matrix session…"
        }

        // -----------------------------------------------------
        // Cached room list (shown while Matrix SDK restores its store)
        // -----------------------------------------------------

        onMatrixRoomCacheLoaded: {
            root.startupUnlockPending = false
            chatPage.initialRoomPopulationComplete = false
            console.log("ASTRO_STARTUP_CACHE: showing cached rooms while restoring Matrix")
            root.showingSettings = false
            root.showingCallPage = false
            chatPage.showConversation = false
            chatPage.selectedRoomId = ""
            root.matrixAuthenticated = true
            root.matrixRestoring = true
            root.matrixRoomsReady = false
            chatPage.initialRoomPopulationComplete = false
            chatPage.loadRooms(json, false)
        }

        // -----------------------------------------------------
        // Matrix session restoration
        // -----------------------------------------------------

        onMatrixSessionRestored: {
            root.startupUnlockPending = false
            root.matrixRestoring = false
            root.showingSettings = false
            root.showingCallPage = false
            chatPage.showConversation = false
            chatPage.selectedRoomId = ""
            root.matrixAuthenticated = restored
            root.matrixRoomsReady = false
            chatPage.initialRoomPopulationComplete = false

            if (!restored)
                chatPage.clearRooms()

            if (restored) {
                console.log(
                    "ASTRO: Session restored; fetching Matrix rooms"
                )

                if (astroBackend.refreshMatrixRooms()) {
                    chatPage.startRoomLoading()
                }
            }
        }

        // -----------------------------------------------------
        // Matrix login
        // -----------------------------------------------------

        onMatrixLoginSucceeded: {
            root.startupUnlockPending = false
            console.log(
                "ASTRO: Matrix login success signal received"
            )

            console.log(
                "ASTRO: storageReady =",
                astroBackend.storageReady
            )

            root.matrixAuthenticated = true
            root.matrixRoomsReady = false
            chatPage.initialRoomPopulationComplete = false

            console.log(
                "ASTRO: matrixAuthenticated =",
                root.matrixAuthenticated
            )

            console.log(
                "ASTRO: Login complete; fetching Matrix rooms"
            )
            if (astroBackend.refreshMatrixRooms()) {
                chatPage.startRoomLoading()
            }
        }

        // -----------------------------------------------------
        // Matrix logout
        // -----------------------------------------------------

        onMatrixLogoutSucceeded: {
            root.applicationWasBackgrounded = false
            root.matrixAuthenticated = false
            root.matrixRestoring = false
            root.matrixRoomsReady = false
            chatPage.initialRoomPopulationComplete = false
            root.showingSettings = false
            root.showingCallPage = false
            root.callRoomId = ""
            root.callRoomName = ""

            verificationDialog.closeDialog()
            chatPage.stopRoomLoading()
        }

        // -----------------------------------------------------
        // Local data deletion
        // -----------------------------------------------------

        onDataDeleted: {
            console.log(
                "ASTRO: All local data deleted"
            )

            root.applicationWasBackgrounded = false
            root.matrixAuthenticated = false
            root.matrixRestoring = false
            root.matrixRoomsReady = false
            root.showingSettings = false
            root.showingCallPage = false
            root.callRoomId = ""
            root.callRoomName = ""
            root.existingStorage = false

            // Reset preferences held by live QML Settings objects too.
            // Their backing files were deleted, but the objects remain alive.
            loginAnimationPreferences.loginAnimationsEnabled = true
            loginAnimationPreferences.christmasThemePromptYear = 0
            generalPreferences.language = ""
            notificationPreferences.privacyLevel = "sender_room"
            notificationPreferences.pushNotificationsEnabled = true
            notificationPreferences.bannerNotificationsEnabled = true
            mediaPreferences.gifSupportEnabled = true
            mediaPreferences.linkPreviewsEnabled = true
            mediaPreferences.gifWikimediaEnabled = true
            mediaPreferences.gifOpenverseEnabled = true
            mediaPreferences.gifCitiesEnabled = true
            mediaPreferences.gifFediverseEnabled = true
            mediaPreferences.gifFediverseCustomInstancesJson = "[]"
            mediaPreferences.gifLemmyCustomInstancesJson = "[]"
            mediaPreferences.gifPieFedCustomInstancesJson = "[]"
            mediaPreferences.gifFediverseNsfwEnabled = false
            mediaPreferences.gifFediverseReactionGifsEnabled = true
            mediaPreferences.gifFediverseGifsEnabled = true
            mediaPreferences.gifFediverseMemesEnabled = true
            mediaPreferences.gifFediverseShitpostsEnabled = true
            mediaPreferences.gifFediverseMicroblogMemesEnabled = true
            mediaPreferences.gifFediverseFunnyEnabled = true
            mediaPreferences.gifFediverseProgrammerHumorEnabled = true
            mediaPreferences.gifFediversePeopleTwitterEnabled = true
            mediaPreferences.gifFediverse196Enabled = true
            mediaPreferences.gifFediverseMildlyInfuriatingEnabled = true
            mediaPreferences.gifFediverseLinuxMemesEnabled = true
            mediaPreferences.gifFediverseTenforwardEnabled = true
            mediaPreferences.gifFediverseGreentextEnabled = true
            mediaPreferences.gifFediverseCommunityOptionsExpanded = false

            if (chatPage && chatPage.resetLocalPreferences)
                chatPage.resetLocalPreferences()

            // Re-read the now-cleared appearance.ini; this selects Astro Dark.
            astroThemeManager.setThemeDirectory(
                Qt.resolvedUrl("../assets/themes/")
            )

            verificationDialog.closeDialog()
            chatPage.stopRoomLoading()
        }

        // -----------------------------------------------------
        // Matrix rooms retrieved
        // -----------------------------------------------------

        onMatrixRoomsRetrieved: {
            console.log(
                "ASTRO: Matrix rooms received"
            )

            // loadRooms() stops the animation only after
            // the final network synchronisation response.
            chatPage.loadRooms(json, finished)
            chatPage.directRoomIndexReady = finished
            root.matrixRoomsReady = true
            root.openPendingNotificationIfReady()
            root.showPendingLiveIncomingCalls()
        }

        // -----------------------------------------------------
        onNotificationReceived: {
            if (!notificationPreferences.bannerNotificationsEnabled)
                return

            notificationBanner.showNotification(
                sender,
                body,
                roomId,
                eventId,
                chatPage.roomNameForId(roomId)
            )
        }

        // Matrix device verification events
        // -----------------------------------------------------

        onMatrixLiveTimelineUpdated: {
            var data

            try {
                data = JSON.parse(json)
            } catch (error) {
                console.warn(
                    "ASTRO: Could not parse live timeline JSON:",
                    error
                )
                return
            }

            // Preserve live MatrixRTC rings until the app is active.
            // The backend drains its event queue on every poll, so dropping
            // this batch while backgrounded would permanently lose the banner.
            var incomingCalls = data.incoming_calls || []
            if (incomingCalls.length > 0) {
                var pendingCalls = root.pendingLiveIncomingCalls.slice(0)
                for (var callIndex = 0; callIndex < incomingCalls.length; callIndex++) {
                    var incomingCall = incomingCalls[callIndex]
                    if (!incomingCall || !incomingCall.room_id || !incomingCall.event_id)
                        continue

                    var alreadyQueued = false
                    for (var queuedIndex = 0; queuedIndex < pendingCalls.length; queuedIndex++) {
                        if (pendingCalls[queuedIndex].event_id === incomingCall.event_id) {
                            alreadyQueued = true
                            break
                        }
                    }
                    if (!alreadyQueued)
                        pendingCalls.push(incomingCall)
                }
                // Keep the queue bounded if a device remains backgrounded
                // through many calls; expired entries are pruned on delivery.
                if (pendingCalls.length > 16)
                    pendingCalls = pendingCalls.slice(pendingCalls.length - 16)
                root.pendingLiveIncomingCalls = pendingCalls
                root.showPendingLiveIncomingCalls()
            }

            var events = data.verification_requests || []

            for (var i = 0; i < events.length; i++) {
                var event = events[i]

                // SAS state updates use the same array as
                // incoming verification requests.
                if (event.type === "verification_state") {
                    if (verificationDialog.visible &&
                        verificationDialog.userId === event.user_id &&
                        verificationDialog.flowId === event.flow_id) {

                        verificationDialog.updateVerificationState(
                            event.state,
                            event.emojis || []
                        )
                    }

                    if (event.state === "done")
                        settingsPage.refreshDevices()

                    continue
                }

                // Incoming or outgoing verification request.
                if (event.user_id && event.flow_id) {
                    if (!verificationDialog.visible) {
                        if (event.is_outgoing === true) {
                            verificationDialog.showOutgoingRequest(
                                event.user_id,
                                event.flow_id
                            )
                        } else {
                            verificationDialog.showRequest(
                                event.user_id,
                                event.flow_id,
                                event.room_id || ""
                            )
                        }
                    } else if (
                        verificationDialog.userId !== event.user_id ||
                        verificationDialog.flowId !== event.flow_id
                    ) {
                        console.warn(
                            "ASTRO: Another verification request arrived while a dialog is active:",
                            event.user_id,
                            event.flow_id
                        )
                    }
                }
            }
        }

        // -----------------------------------------------------
        // Matrix verification action results
        // -----------------------------------------------------


        onMatrixVerificationActionFinished: {
            if (!verificationDialog.visible ||
                verificationDialog.userId !== userId ||
                verificationDialog.flowId !== flowId) {
                return
            }

            if (error !== "") {
                verificationDialog.showError(error)
                return
            }

            if (action === "cancel") {
                verificationDialog.updateVerificationState(
                    "cancelled",
                    []
                )
            } else if (action === "mismatch") {
                verificationDialog.updateVerificationState(
                    "mismatched",
                    []
                )
            } else {
                verificationDialog.busy = false
            }
        }

    }

    // =========================================================
    // Main application page
    // =========================================================

    Page {
        anchors.fill: parent
        anchors.leftMargin: root.sideBannerDisplay === "all-rooms"
            ? units.gu(root.sideBannerWidth) : 0
        anchors.rightMargin: root.sideBannerDisplay === "all-rooms"
            ? units.gu(root.sideBannerWidth) : 0

        header: Item {
            height: 0
            visible: false
        }

        // =====================================================
        // Login page
        // =====================================================

        Loader {
            id: loginPageLoader
            anchors.fill: parent
            active: root.startupRoutingDecided
                    && !root.matrixAuthenticated
                    && !root.startupUnlockPending
            visible: active

            sourceComponent: Component {
                LoginPage {
                    anchors.fill: parent
                    anchors.leftMargin: root.sideBannerDisplay === "login-page"
                        ? units.gu(root.sideBannerWidth) : 0
                    anchors.rightMargin: root.sideBannerDisplay === "login-page"
                        ? units.gu(root.sideBannerWidth) : 0

                    backend: astroBackend
                    themeManager: astroThemeManager
                    loginAnimationsEnabled: loginAnimationPreferences.loginAnimationsEnabled
                    existingStorage: root.existingStorage
                    storageResult: root.storageResult
                }
            }
        }

        // =====================================================
        // Settings page
        // =====================================================

        SettingsPage {
            id: settingsPage

            anchors.fill: parent

            backend: astroBackend
            themeManager: astroThemeManager
            notificationPreferences: notificationPreferences
            loginAnimationPreferences: loginAnimationPreferences
            generalPreferences: generalPreferences
            saveLanguagePreference: root.saveLanguagePreference
            translationManager: astroTranslationManager
            mediaPreferences: mediaPreferences
            audioPreferences: audioPreferences
            chatPreferences: chatPreferences

            visible: astroBackend.storageReady &&
                     root.matrixAuthenticated &&
                     root.showingSettings

            onBackRequested: {
                root.showingSettings = false
            }

            onOwnProfileRequested: {
                if (root.matrixRestoring || root.showingCallPage ||
                    root.ownProfileRequestPending)
                    return
                root.ownProfileRequestPending = true
                astroBackend.refreshMatrixAccountProfile()
            }
        }

        // =====================================================
        // Chat page
        // =====================================================

        ChatPage {
            id: chatPage

            anchors.fill: parent

            mainRoot: root
            backend: astroBackend
            themeManager: astroThemeManager
            mediaPreferences: mediaPreferences
            chatPreferences: chatPreferences
            generalPreferences: generalPreferences
            roomAvatarRequestsEnabled: !root.matrixRestoring

            visible: astroBackend.storageReady &&
                     root.matrixAuthenticated &&
                     !root.showingSettings &&
                     !root.showingCallPage &&
                     !root.showingRoomInformation &&
                     !root.showingProfileInformation
            enabled: !root.matrixRestoring &&
                     !root.showingRoomInformation
            z: root.showingCallPage ? 0 : 1

            onExternalLinkRequested: externalLinkConfirmation.request(url)

            onRoomInformationRequested: {
                if (!root.matrixRestoring && !root.showingSettings &&
                    !root.showingCallPage) {
                    root.showingProfileInformation = false
                    root.showingRoomInformation = true
                }
            }
            onUserProfileRequested: {
                if (root.matrixRestoring || root.showingSettings || root.showingCallPage)
                    return
                root.profileUserId = userId
                root.profileUserName = displayName
                root.profileIsOwn = false
                root.profileAvatarUrl = avatarUrl
                root.profileAvatarMxcUri = avatarMxcUri || ""
                root.profileReturnPage = "chat"
                root.showingRoomInformation = false
                root.showingProfileInformation = true
            }
        }

        // =====================================================
        // Dedicated room information page
        // =====================================================

        RoomInformationPage {
            anchors.fill: parent
            z: 2
            visible: astroBackend.storageReady &&
                     root.matrixAuthenticated &&
                     !root.showingSettings &&
                     !root.showingCallPage &&
                     root.showingRoomInformation &&
                     !root.showingProfileInformation
            enabled: visible
            roomName: chatPage.selectedRoom
            roomId: chatPage.selectedRoomId
            avatarUrl: chatPage.selectedRoomAvatarUrl
            avatarMxcUri: chatPage.roomAvatarMxcUriForId(chatPage.selectedRoomId)
            roomKind: chatPage.selectedRoomKind
            childRooms: chatPage.roomChildrenForId(chatPage.selectedRoomId)
            parentSpace: chatPage.roomParentForId(chatPage.selectedRoomId)
            backend: astroBackend
            themeManager: astroThemeManager
            onBackRequested: root.showingRoomInformation = false
            onChildRoomInformationRequested: {
                chatPage.openRoomInformationForId(roomId)
            }
            onUserProfileRequested: {
                root.profileUserId = userId
                root.profileUserName = displayName
                root.profileIsOwn = false
                root.profileAvatarUrl = avatarUrl
                root.profileAvatarMxcUri = avatarMxcUri || ""
                root.profileReturnPage = "room-information"
                root.showingProfileInformation = true
            }
        }

        ProfileInformationPage {
            anchors.fill: parent
            z: 3
            visible: astroBackend.storageReady &&
                     root.matrixAuthenticated &&
                     !root.showingSettings &&
                     !root.showingCallPage &&
                     root.showingProfileInformation
            enabled: visible
            userId: root.profileUserId
            isOwnProfile: root.profileIsOwn
            userName: root.profileUserName
            avatarUrl: root.profileAvatarUrl
            avatarMediaSourceJson: root.profileAvatarMxcUri ? JSON.stringify({ url: root.profileAvatarMxcUri }) : ""
            backend: astroBackend
            roomCandidates: chatPage.sharedRoomCandidates()
            themeManager: astroThemeManager
            onConversationRoomRequested: {
                chatPage.openNotification(roomId, "")
                root.showingProfileInformation = false
                root.showingRoomInformation = false
            }
            onCallRoomRequested: {
                root.showingProfileInformation = false
                root.showingRoomInformation = false
                root.openCallPage(roomId, roomName, true, startWithVideo)
            }
            onEditProfileRequested: {
                settingsPage.selectCategory("Profile")
                root.showingProfileInformation = false
                root.showingSettings = true
            }
            onSharedRoomInformationRequested: {
                if (chatPage.openRoomInformationForId(roomId)) {
                    root.showingProfileInformation = false
                    root.showingRoomInformation = true
                }
            }
            onBackRequested: {
                root.showingProfileInformation = false
                root.showingSettings = root.profileReturnPage === "settings"
                root.showingRoomInformation = root.profileReturnPage === "room-information"
            }
        }

        // =====================================================
        // Dedicated voice call page
        // =====================================================

        CallPage {
            id: callPage

            anchors.fill: parent

            backend: astroBackend
            themeManager: astroThemeManager
            audioPreferences: audioPreferences
            roomId: root.callRoomId
            roomName: root.callRoomName
            peerAvatarUrl: chatPage.roomAvatarForId(root.callRoomId)
            roomEncrypted: chatPage.roomIsEncrypted(root.callRoomId)
            directCall: chatPage.roomIsDirect(root.callRoomId)
            autoHangup: chatPage.roomIsDirect(root.callRoomId) &&
                        chatPage.roomMemberCount(root.callRoomId) === 2
            incomingCall: root.incomingCall
            audioState: chatPage.rtcAudioStatesByRoom[root.callRoomId] || ({})
            membershipState: chatPage.rtcCallStatesByRoom[root.callRoomId] || ({})
            memberships: chatPage.rtcMembershipsByRoom[root.callRoomId] || []

            // Keep CallPage instantiated so its call state and signal
            // connections survive while ChatPage is shown. Camera frames now
            // arrive through the native C++ callback and are submitted
            // directly to RtcCameraVideoSurface; no QML VideoOutput or
            // grabToImage() rendering is required to keep publishing.
            // Hide the page when it is not the active interface to avoid
            // drawing its call controls and video tiles underneath ChatPage.
            // Keep the popped-out participant as a floating overlay even
            // after leaving the dedicated call page. The CallPage remains
            // instantiated and only its participant overlay is shown then.
            visible: astroBackend.storageReady &&
                     root.matrixAuthenticated &&
                     (root.showingCallPage ||
                      callPage.poppedOutParticipantKey.length > 0)
            enabled: root.showingCallPage ||
                     callPage.poppedOutParticipantKey.length > 0
            z: root.showingCallPage ? 1 :
               (callPage.poppedOutParticipantKey.length > 0 ? 250 : 0)

            onBackRequested: {
                root.showingCallPage = false
                root.incomingCall = false
            }
        }

        // Persistent return-to-call indicator while browsing chats.
        Rectangle {
            id: activeCallIndicator
            z: 200
            visible: astroBackend.storageReady && root.matrixAuthenticated &&
                     chatPage.visible && !root.showingCallPage && callPage.callActive
            width: Math.min(parent.width - units.gu(4), units.gu(38))
            height: units.gu(5.5)
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: units.gu(1)
            radius: units.gu(1.4)
            color: astroThemeManager.values["call.surface_raised"] || "#172530"
            border.width: 1
            border.color: astroThemeManager.values["call.success_bright"] || "#8DE0AD"

            Row {
                anchors.fill: parent
                anchors.leftMargin: units.gu(1.5)
                anchors.rightMargin: units.gu(1)
                spacing: units.gu(1)
                Text {                    anchors.verticalCenter: parent.verticalCenter
                    text: "●"
                    color: astroThemeManager.values["call.success_bright"] || "#8DE0AD"
                    font.pixelSize: units.gu(1.5)
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, parent.width - units.gu(14))
                    spacing: units.gu(0.1)
                    Text {
                        width: parent.width
                        text: qsTranslate("Main", "Call in progress")
                        color: astroThemeManager.values["text.primary"] || "white"
                        font.family: astroThemeManager.values["text.font_family"] || "Ubuntu"
                        font.pixelSize: units.gu(1.35)
                        font.bold: true
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        text: root.callRoomName || "Active call"
                        color: astroThemeManager.values["text.secondary"] || "#B8C8D4"
                        font.family: astroThemeManager.values["text.font_family"] || "Ubuntu"
                        font.pixelSize: units.gu(1.1)
                        elide: Text.ElideRight
                    }
                }
                Item { width: units.gu(0.5); height: 1 }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: callPage.formattedCallDuration()
                    color: astroThemeManager.values["call.success_bright"] || "#8DE0AD"
                    font.family: astroThemeManager.values["text.font_family"] || "Ubuntu"
                    font.pixelSize: units.gu(1.4)
                    font.bold: true
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTranslate("Main", "Return  ›")
                    color: astroThemeManager.values["text.primary"] || "white"
                    font.family: astroThemeManager.values["text.font_family"] || "Ubuntu"
                    font.pixelSize: units.gu(1.25)
                    font.bold: true
                }
            }
            MouseArea {
                anchors.fill: parent
                onClicked: {
                    root.showingSettings = false
                    root.showingCallPage = true
                }
            }
        }
    }

    // Christmas snowfall is a global page decoration: it follows the
    // active theme across login, chat, settings and creation pages, but is
    // deliberately hidden while the dedicated call interface is active.
    LoginBackgroundAnimation {
        id: christmasPageSnow
        anchors.fill: parent
        z: 40
        animationStyle: root.applicationActive &&
                        root.startupEffectsReady &&
                        astroThemeManager.themeId === "christmas" &&
                        !root.showingCallPage &&
                        !(root.matrixAuthenticated && chatPage.visible &&
                          chatPage.mediaViewerOpen) ? "snow" : "none"
        accentColour: "#EAF4FF"
        secondaryColour: "#FFF9EC"
        fallingLeavesEnabled: false
    }

    // A quiet strand of warm multicolour fairy lights frames the top edge
    // whenever the Christmas theme is active. Kept above the snowfall but
    // below side banners, and disabled during calls.
    ChristmasFairyLights {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        active: root.applicationActive &&
                root.startupEffectsReady &&
                astroThemeManager.themeId === "christmas" &&
                !root.showingCallPage
        z: 49
    }

    // Theme decorations remain outside the page content. The Page
    // reserves matching margins so banners never cover controls.
    ThemeClickParticles {
        anchors.fill: parent
        effect: root.applicationActive && root.startupEffectsReady
                ? (astroThemeManager.values["interaction.click_particles"] || "none")
                : "none"
        primaryColour: astroThemeManager.values["login.accent"] || "#C34E78"
        secondaryColour: astroThemeManager.values["loading.animation_glow"] || "#F4A7C4"
    }

    ThemeSideBanners {
        anchors.fill: parent
        active: root.applicationActive && root.startupEffectsReady &&
                (root.sideBannerDisplay === "all-rooms" ||
                 (root.sideBannerDisplay === "login-page" &&
                  !root.matrixAuthenticated))
        bannerWidth: units.gu(root.sideBannerWidth)
        primaryColour: astroThemeManager.values["side_banners.primary"] || "#38234F"
        secondaryColour: astroThemeManager.values["side_banners.secondary"] || "#B58A32"
        style: root.sideBannerStyle
        density: root.sideBannerDensity
        decorationOpacity: root.sideBannerOpacity
        z: 50
    }

    // =========================================================
    // Matrix device verification dialog
    // =========================================================

    SoundEffect {
        id: incomingCallAlert
        source: astroBackend.rtcRingbackToneUrl()
        loops: SoundEffect.Infinite
        volume: 1.0
        property bool alertRequested: false

        onStatusChanged: {
            if (alertRequested && status === SoundEffect.Ready) {
                play()
                alertRequested = false
            }
        }
    }

    IncomingCallBanner {
        id: incomingCallBanner
        themeManager: astroThemeManager
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: units.gu(2)
        width: parent.width - units.gu(4)
        z: 2100

        onAlertRequested: {
            incomingCallAlert.alertRequested = true
            if (incomingCallAlert.status === SoundEffect.Ready) {
                incomingCallAlert.play()
                incomingCallAlert.alertRequested = false
            }
        }

        onVisibleChanged: {
            if (!visible) {
                incomingCallAlert.alertRequested = false
                incomingCallAlert.stop()
            }
        }

        onDismissRequested: {
            root.removePendingLiveIncomingCall(roomId, eventId)
            incomingCallAlert.alertRequested = false
            incomingCallAlert.stop()
            var tag = root.activeIncomingCallNotificationTag
                || "astro-call-" + eventId
            notificationPushClient.clearPersistent([tag])
            root.activeIncomingCallNotificationTag = ""
        }

        onCallExpired: {
            incomingCallAlert.alertRequested = false
            incomingCallAlert.stop()
            // The in-app ring has expired, but keep the native card as a
            // missed-call reminder until the user dismisses it.
            root.activeIncomingCallNotificationTag = ""
        }

        onAcceptRequested: {
            root.removePendingLiveIncomingCall(roomId, eventId)
            incomingCallAlert.alertRequested = false
            incomingCallAlert.stop()
            var tag = root.activeIncomingCallNotificationTag
                || "astro-call-" + eventId
            notificationPushClient.clearPersistent([tag])
            root.activeIncomingCallNotificationTag = ""
            root.showingSettings = false
            root.incomingCall = true
            root.openCallPage(
                roomId,
                chatPage.roomNameForId(roomId),
                true
            )
        }

        onDeclineRequested: {
            root.removePendingLiveIncomingCall(roomId, eventId)
            incomingCallAlert.alertRequested = false
            incomingCallAlert.stop()
            var tag = root.activeIncomingCallNotificationTag
                || "astro-call-" + eventId
            notificationPushClient.clearPersistent([tag])
            root.activeIncomingCallNotificationTag = ""
            astroBackend.declineRtcCall(roomId, eventId)
        }
    }

    NotificationBanner {
        id: notificationBanner
        themeManager: astroThemeManager
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: incomingCallBanner.visible
            ? incomingCallBanner.height + units.gu(3)
            : units.gu(2)
        width: parent.width - units.gu(4)
        z: 2000

        onOpenRequested: {
            chatPage.openNotification(roomId, eventId)
        }
    }

    Item {
        id: christmasThemePrompt
        anchors.fill: parent
        visible: false
        z: 3000
        Rectangle { anchors.fill: parent; color: "#99000000"; MouseArea { anchors.fill: parent; onClicked: {} } }
        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - units.gu(5), units.gu(40))
            height: promptContent.implicitHeight + units.gu(5)
            radius: units.gu(1.5)
            color: astroThemeManager.values["background.surface"] || "#192820"
            border.color: astroThemeManager.values["components.accent"] || "#CDA85B"
            border.width: units.gu(0.2)
            Column {
                id: promptContent
                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                anchors.margins: units.gu(2); spacing: units.gu(1.5)
                Text { width: parent.width; text: qsTranslate("Main", "Merry Christmas!"); color: astroThemeManager.values["text.primary"] || "#F7F1E5"; font.family: "Mountains of Christmas"; font.bold: true; font.pixelSize: units.gu(3.2); horizontalAlignment: Text.AlignHCenter }
                Text { width: parent.width; text: qsTranslate("Main", "It’s the festive season. Would you like to switch Astro to its Christmas theme?"); color: astroThemeManager.values["text.secondary"] || "#C4C9B9"; font.family: astroThemeManager.values["text.font_family"] || "Ubuntu"; font.pixelSize: units.gu(1.7); wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter }
                Row {
                    width: parent.width; spacing: units.gu(1)
                    Button { width: (parent.width-units.gu(1))/2; text: qsTranslate("Main", "Not now"); color: astroThemeManager.values["settings.button_cancel"] || "#344B3B"; onClicked: christmasThemePrompt.visible = false }
                    Button { width: (parent.width-units.gu(1))/2; text: qsTranslate("Main", "Enable theme"); color: astroThemeManager.values["settings.button_primary"] || "#A64D50"; onClicked: { if (astroThemeManager.selectTheme("christmas")) christmasThemePrompt.visible = false; else console.warn("ASTRO_THEME:", astroThemeManager.lastError()) } }
                }
            }
        }
    }

    DeviceVerificationDialog {
        id: verificationDialog
        themeManager: astroThemeManager

        anchors.fill: parent
        z: 1000

        onAcceptRequested: {
            astroBackend.acceptVerificationRequest(userId, flowId)
        }

        onCancelRequested: {
            astroBackend.cancelVerificationRequest(userId, flowId)
        }

        onConfirmRequested: {
            astroBackend.confirmVerification(userId, flowId)
        }

        onMismatchRequested: {
            astroBackend.mismatchVerification(userId, flowId)
        }
    ExternalLinkConfirmation {
        id: externalLinkConfirmation
        themeManager: astroThemeManager
        onConfirmed: Qt.openUrlExternally(url)
    }

    }
}