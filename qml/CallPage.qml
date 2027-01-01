
import QtQuick 2.12
import QtQuick.Window 2.2
import QtMultimedia 5.12
import QtGraphicalEffects 1.0
import Lomiri.Components 1.3
import Astro.Backend 1.0

Item {
    id: root
    property bool audioStarted: false
    property bool autoHangup: false
    readonly property bool callActive:
        audioState.active === true || audioStarted
    property bool cameraResolutionMenuVisible: false
    property bool connectionTonePlayed: false
    property bool connectionToneRequested: false
    property bool directCall: false
    property bool displayModeMenuVisible: false
    property bool incomingCall: false
    property bool localSpeaking: false
    property bool membershipJoined: false
    property bool muted: false
    property bool nativeCameraRunning: false
    property bool pendingMuted: false
    property bool remoteAnswered: false
    property bool ringbackRequested: false
    property bool roomEncrypted: false
    property bool screenShareAudioGainMenuVisible: false
    property bool screenShareAudioRequested: false
    property bool screenShareChoiceVisible: false
    property bool screenShareStarted: false
    property bool callControlsVisible: true
    property bool poppedOutParticipantIsLocal: false
    property bool videoStarted: false
    property bool startWithVideo: false

    property int callDurationSeconds: 0
    property int cameraResolutionHeight: 640
    property int cameraResolutionWidth: 480

    property double callStartedAtMs: 0

    property real localAudioLevel: 0
    property real poppedOutParticipantX: 0
    property real poppedOutParticipantY: 0
    property real screenShareAudioGain: backend ? backend.rtcScreenShareAudioGain() : 1.0
    readonly property real themeTextScale: themeManager ? themeManager.values["text.body_size"] / 1.8 : 1.0

    property string actionError: ""
    property string displayMode: "grid"
    property string nativeCameraDeviceId: ""
    property string nativeCameraRoomId: ""
    property string peerAvatarUrl: ""
    property string pendingOperation: ""
    property string poppedOutParticipantIdentity: ""
    property string poppedOutParticipantKey: ""
    property string poppedOutParticipantName: ""
    property string ringbackSource: ""
    property string roomId: ""
    property string roomName: ""
    property string screenShareRoomId: ""
    readonly property string themeFontFamily: themeManager ? themeManager.values["text.font_family"] : "Ubuntu"
    readonly property string themeHeadingFontFamily: themeManager ? (themeManager.values["text.heading_font_family"] || themeManager.values["text.font_family"]) : "Ubuntu"

    property var audioPreferences: null

    // A video call joins MatrixRTC audio first, then starts the camera once
    // the call is active and no other media operation is in progress.
    Timer {
        id: startVideoWhenReadyTimer
        interval: 250
        repeat: true
        running: root.startWithVideo
        onTriggered: {
            if (!root.startWithVideo) {
                stop()
                return
            }
            if (root.callActive && root.pendingOperation.length === 0) {
                stop()
                root.startWithVideo = false
                root.toggleCamera()
            }
        }
    }
    property var audioState: ({})
    property var backend
    property var cameraResolutions: []
    property var memberships: []
    property var membershipState: ({})
    property var participantAvatarCache: ({})
    property var participantAvatarCacheUris: ({})
    property var participantAvatarRequests: ({})
    property var participantNameplatePositions: ({})
    readonly property var participants:
        audioState.participants || []
    property var recentSpeakerIdentities: []
    property var themeManager


    function participantNameplatePosition(identity) {
        return participantNameplatePositions[String(identity || "")] || ({ x: 0.02, y: 0.98 })
    }

    function saveParticipantNameplatePosition(identity, x, y, tileWidth, tileHeight, labelWidth, labelHeight) {
        identity = String(identity || "")
        if (!identity || tileWidth <= 0 || tileHeight <= 0)
            return
        var positions = Object.assign({}, participantNameplatePositions)
        positions[identity] = {
            x: Math.max(0, Math.min(1, x / Math.max(1, tileWidth - labelWidth))),
            y: Math.max(0, Math.min(1, y / Math.max(1, tileHeight - labelHeight)))
        }
        participantNameplatePositions = positions
    }

    signal backRequested()
    signal remoteVideoCleared(string identity, string source)

    // Active-speaker layout only adds value when there are multiple remote
    // participants to arrange. A single participant always uses the normal
    // full-stage grid tile.
    function participantDisplayList() {
        var remoteParticipants = participants || []
        var localTile = videoStarted
                ? { identity: "", name: "You", isLocal: true,
                    speaking: false, microphoneAvailable: true,
                    microphoneMuted: muted }
                : null
        if (displayMode === "grid")
            return localTile ? [localTile].concat(remoteParticipants) : remoteParticipants

        var ordered = []
        var seen = ({})
        var limit = displayMode === "focus" ? 1 : 4
        for (var h = 0; h < recentSpeakerIdentities.length; ++h) {
            var identity = String(recentSpeakerIdentities[h] || "")
            for (var p = 0; p < remoteParticipants.length; ++p) {
                if (String(remoteParticipants[p].identity || "") === identity && !seen[identity]) {
                    ordered.push(remoteParticipants[p]); seen[identity] = true; break
                }
            }
            if (ordered.length >= limit) break
        }
        for (var i = 0; i < remoteParticipants.length && ordered.length < limit; ++i) {
            var fallbackIdentity = String(remoteParticipants[i].identity || "")
            if (!seen[fallbackIdentity]) { ordered.push(remoteParticipants[i]); seen[fallbackIdentity] = true }
        }
        if (localTile && displayMode !== "focus")
            ordered.push(localTile)
        else if (ordered.length === 0 && localTile)
            ordered.push(localTile)
        return ordered
    }

    function callControlsMayAutoHide() {
        return callActive || membershipJoined
    }

    function updateCallControlsAutoHide() {
        if (callControlsMayAutoHide()) {
            callControlsHideTimer.restart()
        } else {
            callControlsHideTimer.stop()
            callControlsVisible = true
        }
    }

    function revealCallControls() {
        callControlsVisible = true
        updateCallControlsAutoHide()
    }

    function toggleCallControls() {
        if (callControlsVisible && callControlsMayAutoHide()) {
            callControlsHideTimer.stop()
            callControlsVisible = false
        } else {
            revealCallControls()
        }
    }

    function formattedCallDuration() {
        var total = Math.max(0, callDurationSeconds)
        var hours = Math.floor(total / 3600)
        var minutes = Math.floor((total % 3600) / 60)
        var seconds = total % 60
        function twoDigits(value) { return value < 10 ? "0" + value : String(value) }
        return hours > 0 ? twoDigits(hours) + ":" + twoDigits(minutes) + ":" + twoDigits(seconds)
                         : twoDigits(minutes) + ":" + twoDigits(seconds)
    }

    function participantKey(participant) {
        return participant && participant.isLocal === true
                ? "__local_camera__" : String(participant && participant.identity || "")
    }

    function isParticipantPoppedOut(participant) {
        return poppedOutParticipantKey.length > 0 &&
                participantKey(participant) === poppedOutParticipantKey
    }

    function participantGridCount() {
        var list = participantDisplayList()
        var count = 0
        for (var i = 0; i < list.length; ++i) {
            if (!isParticipantPoppedOut(list[i]))
                ++count
        }
        return count
    }

    function participantGridIndex(participantIndex) {
        var list = participantDisplayList()
        var visibleIndex = 0
        for (var i = 0; i < participantIndex; ++i) {
            if (!isParticipantPoppedOut(list[i]))
                ++visibleIndex
        }
        return visibleIndex
    }

    function popOutParticipant(participant) {
        if (!participant)
            return
        poppedOutParticipantKey = participantKey(participant)
        poppedOutParticipantIdentity = String(participant.identity || "")
        poppedOutParticipantIsLocal = participant.isLocal === true
        poppedOutParticipantName = participant.isLocal === true
                ? "You" : participantDisplayName(participant.identity, participant.name)
        poppedOutParticipantX = Math.max(units.gu(2), width - units.gu(22))
        poppedOutParticipantY = units.gu(10)
    }

    function restorePoppedOutParticipant() {
        poppedOutParticipantKey = ""
        poppedOutParticipantIdentity = ""
        poppedOutParticipantIsLocal = false
        poppedOutParticipantName = ""
    }

    function recordRecentSpeakers() {
        if (displayMode !== "activeSpeaker" || !callActive) return
        var next = recentSpeakerIdentities.slice(0)
        for (var i = 0; i < participants.length; ++i) {
            var participant = participants[i]
            if (!participant || participant.speaking !== true) continue
            var identity = String(participant.identity || "")
            if (!identity) continue
            var existing = next.indexOf(identity)
            if (existing >= 0) next.splice(existing, 1)
            next.unshift(identity)
        }
        var activeIdentities = ({})
        for (var p = 0; p < participants.length; ++p)
            activeIdentities[String(participants[p].identity || "")] = true
        next = next.filter(function(identity) { return activeIdentities[identity] === true })
        if (next.join("|") !== recentSpeakerIdentities.join("|")) recentSpeakerIdentities = next
    }

    // Theme files are user-editable and older themes may not define every
    // call-specific colour. Never pass an undefined value to Qt's QColor
    // property conversion; use a valid literal fallback instead.
    function themeColor(key, fallback) {
        if (themeManager && themeManager.values) {
            var value = themeManager.values[key]
            if (typeof value === "string" && value.length > 0)
                return value
        }
        return fallback
    }

    function participantProfile(identity) {
        identity = String(identity || "")
        if (!identity)
            return null

        for (var i = 0; i < memberships.length; ++i) {
            var membership = memberships[i]
            if (!membership)
                continue

            var sender = String(membership.sender || "")
            if (!sender)
                continue

            // The legacy MatrixRTC /sfu/get flow gives LiveKit the
            // identity "<matrix_user_id>:<device_id>". Membership
            // profiles are keyed by the Matrix user ID alone.
            if (identity === sender ||
                    identity.indexOf(sender + ":") === 0)
                return membership
        }

        return null
    }

    function participantAvatarMxc(identity) {
        var profile = participantProfile(identity)
        return profile && profile.avatar_url
                ? String(profile.avatar_url) : ""
    }

    function participantDisplayName(identity, fallbackName) {
        var profile = participantProfile(identity)
        return profile && profile.display_name
                ? String(profile.display_name)
                : String(fallbackName || identity || "Participant")
    }

    function participantAvatarRequestKey(identity, mxcUri) {
        return "call-avatar:" +
                encodeURIComponent(roomId) + ":" +
                encodeURIComponent(String(identity || "")) + ":" +
                encodeURIComponent(String(mxcUri || ""))
    }

    function requestParticipantAvatar(identity, mxcUri) {
        identity = String(identity || "")
        mxcUri = String(mxcUri || "")
        if (!backend || !roomId || !identity || !mxcUri)
            return

        if (participantAvatarCache[identity] &&
                participantAvatarCacheUris[identity] === mxcUri)
            return

        if (participantAvatarRequests[identity] === mxcUri)
            return

        var requests = Object.assign({}, participantAvatarRequests)
        requests[identity] = mxcUri
        participantAvatarRequests = requests

        console.info(
            "ASTRO_CALL_AVATAR: requesting",
            "identity:", identity,
            "hasMxc:", true
        )
        backend.requestSenderAvatar(
            participantAvatarRequestKey(identity, mxcUri), mxcUri
        )
    }

    function requestVisibleParticipantAvatars() {
        for (var i = 0; i < participants.length; ++i) {
            var identity = String(participants[i].identity || "")
            var mxcUri = participantAvatarMxc(identity)
            if (identity && mxcUri)
                requestParticipantAvatar(identity, mxcUri)
            else if (identity)
                console.info(
                    "ASTRO_CALL_AVATAR: no MatrixRTC profile yet",
                    "identity:", identity,
                    "membershipCount:", memberships.length
                )
        }
    }

    function finishParticipantAvatarRequest(identity, mxcUri, dataUrl) {
        var requests = Object.assign({}, participantAvatarRequests)
        if (requests[identity] === mxcUri)
            delete requests[identity]
        participantAvatarRequests = requests

        // Ignore stale responses after a room change or avatar update.
        if (roomId === "" || participantAvatarMxc(identity) !== mxcUri)
            return

        if (!dataUrl)
            return

        var cache = Object.assign({}, participantAvatarCache)
        var cacheUris = Object.assign({}, participantAvatarCacheUris)
        cache[identity] = dataUrl
        cacheUris[identity] = mxcUri
        participantAvatarCache = cache
        participantAvatarCacheUris = cacheUris

        console.info(
            "ASTRO_CALL_AVATAR: loaded",
            "identity:", identity
        )
    }

    onMembershipsChanged: requestVisibleParticipantAvatars()
    onParticipantsChanged: {
        requestVisibleParticipantAvatars()
        if (poppedOutParticipantKey.length > 0 && !poppedOutParticipantIsLocal) {
            var stillPresent = false
            for (var i = 0; i < participants.length; ++i) {
                if (String(participants[i].identity || "") === poppedOutParticipantIdentity) {
                    stillPresent = true
                    break
                }
            }
            if (!stillPresent)
                restorePoppedOutParticipant()
        }
    }
    onCallActiveChanged: {
        if (callActive) {
            if (callStartedAtMs <= 0)
                callStartedAtMs = Date.now()
            callDurationSeconds = Math.max(0, Math.floor((Date.now() - callStartedAtMs) / 1000))
        } else {
            callStartedAtMs = 0
            callDurationSeconds = 0
        }
        updateCallControlsAutoHide()
    }
    onMembershipJoinedChanged: updateCallControlsAutoHide()
    onMutedChanged: {
        if (muted) {
            localAudioLevel = 0
            localSpeaking = false
        }
    }

    onRoomIdChanged: {
        recentSpeakerIdentities = []
        restorePoppedOutParticipant()
        displayModeMenuVisible = false
        localAudioLevel = 0
        localSpeaking = false
        participantAvatarCache = ({})
        participantAvatarRequests = ({})
        noAnswerTimer.stop()
        root.stopRingback()
        remoteAnswered = false
        if (backend && screenShareRoomId.length > 0)
            backend.stopRtcScreenShare(screenShareRoomId)
        screenShareRoomId = ""
        screenShareAudioRequested = false
        screenShareChoiceVisible = false

        for (var i = 0; i < participants.length; ++i) {
            remoteVideoCleared(participants[i].identity, "camera")
            remoteVideoCleared(participants[i].identity, "screenshare")
        }

        actionError = ""
        pendingOperation = ""

        videoStarted = false
        screenShareStarted = false

        if (audioState.active === true) {
            audioStarted = true
            membershipJoined = true
        } else {
            audioStarted = false
            membershipJoined = membershipState.joinedByMe === true
            muted = false
        }
    }

    Connections {
        target: root.backend
        ignoreUnknownSignals: true

        onSenderAvatarRetrieved: {
            var parts = requestKey.substring("call-avatar:".length).split(":")
            if (parts.length !== 3)
                return

            var responseRoom = decodeURIComponent(parts[0])
            var identity = decodeURIComponent(parts[1])
            var mxcUri = decodeURIComponent(parts[2])
            if (responseRoom !== root.roomId)
                return

            root.finishParticipantAvatarRequest(identity, mxcUri, dataUrl)
        }

        onSenderAvatarFailed: {
            var parts = requestKey.substring("call-avatar:".length).split(":")
            if (parts.length !== 3)
                return

            var responseRoom = decodeURIComponent(parts[0])
            var identity = decodeURIComponent(parts[1])
            var mxcUri = decodeURIComponent(parts[2])
            if (responseRoom !== root.roomId)
                return

            var requests = Object.assign({}, root.participantAvatarRequests)
            if (requests[identity] === mxcUri) {
                delete requests[identity]
                root.participantAvatarRequests = requests
            }
            console.warn(
                "ASTRO_CALL_AVATAR: download failed",
                "identity:", identity,
                "error:", error
            )
        }
    }

    function startCall() {
        if (!backend || !roomId || pendingOperation.length > 0)
            return

        actionError = ""

        if (audioState.active === true) {
            audioStarted = true
            membershipJoined = true
            return
        }

        remoteAnswered = false
        connectionTonePlayed = false

        // Ringback belongs to the outgoing call attempt, not to the later
        // LiveKit audio-start callback. Start it before joining so the caller
        // hears feedback while MatrixRTC and LiveKit are connecting.
        if (directCall && !incomingCall) {
            startRingback()
        }

        if (membershipJoined) {
            // The room participant control may already have joined MatrixRTC.
            // Reuse that membership instead of issuing a duplicate join.
            startAudio()
        } else {
            pendingOperation = "join"
            if (incomingCall)
                backend.acceptRtcCall(roomId)
            else
                backend.joinRtcRoom(roomId)
        }
    }

    function stopAfterExternalMembershipLeave() {
        if (!backend || !roomId)
            return

        // The room participant panel can leave MatrixRTC independently of
        // this page. Once the shared membership snapshot confirms that leave,
        // close the associated LiveKit session and clear all local media UI.
        noAnswerTimer.stop()
        root.stopRingback()
        connectionToneRequested = false
        connectionDing.stop()

        if (screenShareRoomId === roomId)
            backend.stopRtcScreenShare(roomId)

        if (audioStarted || audioState.active === true ||
                videoStarted || screenShareStarted) {
            pendingOperation = "stopAfterExternalLeave"
            backend.stopRtcAudio(roomId)
        } else {
            membershipJoined = false
            audioStarted = false
            videoStarted = false
            screenShareStarted = false
            screenShareAudioRequested = false
            screenShareRoomId = ""
            muted = false
            actionError = ""
            backRequested()
        }
    }

    onMembershipStateChanged: {
        var joined = membershipState.joinedByMe === true

        // Membership can also be changed from the room participant panel.
        // Do not overwrite an in-flight local join/leave operation.
        if (pendingOperation === "join" || pendingOperation === "leave" ||
                pendingOperation === "stopAfterExternalLeave")
            return

        if (membershipJoined && !joined) {
            membershipJoined = false
            stopAfterExternalMembershipLeave()
        } else {
            membershipJoined = joined
        }
    }

    function applyAudioProcessingPreferences() {
        if (!backend || !roomId || !audioPreferences ||
                audioState.active !== true)
            return

        backend.setRtcAudioProcessingOptions(
            roomId,
            audioPreferences.echoCancellationEnabled !== false,
            audioPreferences.noiseSuppressionEnabled !== false,
            audioPreferences.highPassFilterEnabled !== false,
            audioPreferences.automaticMicrophoneGainEnabled === true
        )
    }

    function startAudio() {
        if (!backend || !roomId || pendingOperation.length > 0)
            return

        pendingOperation = "start"
        backend.startRtcAudio(
            roomId,
            !audioPreferences || audioPreferences.echoCancellationEnabled !== false,
            !audioPreferences || audioPreferences.noiseSuppressionEnabled !== false,
            !audioPreferences || audioPreferences.highPassFilterEnabled !== false,
            !!audioPreferences && audioPreferences.automaticMicrophoneGainEnabled === true
        )
    }

    Connections {
        target: root.audioPreferences
        ignoreUnknownSignals: true
        onEchoCancellationEnabledChanged: root.applyAudioProcessingPreferences()
        onNoiseSuppressionEnabledChanged: root.applyAudioProcessingPreferences()
        onHighPassFilterEnabledChanged: root.applyAudioProcessingPreferences()
        onAutomaticMicrophoneGainEnabledChanged: root.applyAudioProcessingPreferences()
    }

    function toggleMute() {
        if (!backend || !audioStarted ||
                pendingOperation.length > 0)
            return

        actionError = ""
        pendingMuted = !muted
        pendingOperation = "mute"
        backend.setRtcAudioMuted(roomId, pendingMuted)
    }

    function restoreCameraResolution() {
        if (!backend)
            return

        var savedWidth = backend.rtcCameraResolutionWidth()
        var savedHeight = backend.rtcCameraResolutionHeight()
        if (savedWidth >= 2 && savedHeight >= 2) {
            cameraResolutionWidth = savedWidth
            cameraResolutionHeight = savedHeight
            console.info("ASTRO_RTC_CAMERA: restored outgoing resolution",
                         savedWidth, "x", savedHeight)
        }
    }

    function selectCameraResolution(width, height) {
        var changed = cameraResolutionWidth !== width ||
                      cameraResolutionHeight !== height
        cameraResolutionWidth = width
        cameraResolutionHeight = height
        if (backend)
            backend.setRtcCameraResolution(width, height)
        cameraResolutionMenuVisible = false
        console.info("ASTRO_RTC_CAMERA: selected outgoing resolution", width, "x", height)

        if (changed && videoStarted && backend && roomId &&
                pendingOperation.length === 0) {
            pendingOperation = "changeResolutionStop"
            actionError = ""
            backend.stopRtcVideo(roomId)
        }
    }

    function toggleCameraResolutionMenu() {
        cameraResolutionMenuVisible = !cameraResolutionMenuVisible
        if (cameraResolutionMenuVisible && backend) {
            cameraResolutions = backend.rtcCameraResolutions() || []
            console.info("ASTRO_RTC_CAMERA: available resolutions for current camera:",
                         cameraResolutions.join(", "))
        }
    }


    function toggleScreenShareAudioGainMenu() {
        screenShareAudioGainMenuVisible = !screenShareAudioGainMenuVisible
        if (screenShareAudioGainMenuVisible && backend)
            screenShareAudioGain = backend.rtcScreenShareAudioGain()
    }

    function setScreenShareAudioGain(gain) {
        screenShareAudioGain = Math.max(0.0, Math.min(3.0, Number(gain)))
        if (backend)
            backend.setRtcScreenShareAudioGain(screenShareAudioGain)
    }

    function toggleCamera() {
        if (!backend || !roomId ||
                pendingOperation.length > 0 ||
                !callActive)
            return

        actionError = ""

        if (videoStarted) {
            pendingOperation = "stopVideo"
            backend.stopRtcVideo(roomId)
        } else {
            pendingOperation = "startVideo"
            backend.startRtcVideo(roomId, cameraResolutionWidth, cameraResolutionHeight)
        }
    }

    function toggleScreenShare() {
        if (!backend || !roomId ||
                pendingOperation.length > 0 || !callActive)
            return

        actionError = ""
        if (screenShareStarted) {
            pendingOperation = "stopScreenShare"

            screenShareStarted = false
            screenShareAudioRequested = false
            screenShareRoomId = ""
            dispatchScreenShareStop()
        } else {
            screenShareChoiceVisible = true
        }
    }

    function dispatchScreenShareStop() {
        if (pendingOperation !== "stopScreenShare" || !backend || !roomId)
            return
        backend.stopRtcScreenShare(roomId)
    }

    function beginScreenShare(includeDeviceAudio) {
        if (!backend || !roomId || pendingOperation.length > 0)
            return

        screenShareChoiceVisible = false
        screenShareRoomId = roomId
        screenShareAudioRequested = includeDeviceAudio
        pendingOperation = "startScreenShare"
        backend.startRtcScreenShare(roomId, 480, 854, includeDeviceAudio)
    }

    function switchCamera() {
        if (!videoStarted || pendingOperation.length > 0 || !backend)
            return

        actionError = ""
        pendingOperation = "switchCamera"
        backend.switchRtcCamera(roomId)
    }

    function hangUp() {
        if (!backend || !roomId ||
                pendingOperation.length > 0)
            return

        actionError = ""
        noAnswerTimer.stop()
        root.stopRingback()
        connectionToneRequested = false
        connectionDing.stop()
        screenShareChoiceVisible = false

        // Closing the LiveKit room tears down the C++ camera and published track.
        stopAudioOrLeave()
    }

    function stopAudioOrLeave() {
        if (!backend || !roomId ||
                pendingOperation.length > 0)
            return

        if (audioStarted || audioState.active === true ||
                screenShareStarted || videoStarted) {
            pendingOperation = "stop"
            backend.stopRtcAudio(roomId)
        } else {
            leaveMembership()
        }
    }

    function leaveMembership() {
        if (!backend || !roomId ||
                pendingOperation.length > 0)
            return

        pendingOperation = "leave"
        backend.leaveRtcRoom(roomId)
    }

    function statusText() {
        if (pendingOperation === "join")
            return qsTranslate("CallPage", "Joining call...")

        if (pendingOperation === "start")
            return qsTranslate("CallPage", "Connecting audio...")

        if (pendingOperation === "mute")
            return pendingMuted
                    ? "Muting microphone..."
                    : "Unmuting microphone..."

        if (pendingOperation === "startVideo")
            return qsTranslate("CallPage", "Starting camera...")

        if (pendingOperation === "startScreenShare")
            return qsTranslate("CallPage", "Starting screen share...")

        if (pendingOperation === "stopScreenShare")
            return qsTranslate("CallPage", "Stopping screen share...")

        if (pendingOperation === "stopScreenShareForHangup")
            return qsTranslate("CallPage", "Stopping screen share before leaving...")

        if (pendingOperation === "stopVideo")
            return qsTranslate("CallPage", "Stopping camera...")

        if (pendingOperation === "switchCamera")
            return qsTranslate("CallPage", "Switching camera...")

        if (pendingOperation === "stopVideoForHangup")
            return qsTranslate("CallPage", "Stopping camera before leaving...")

        if (pendingOperation === "stop")
            return qsTranslate("CallPage", "Disconnecting audio...")

        if (pendingOperation === "leave")
            return qsTranslate("CallPage", "Leaving call...")

        if (audioState.reconnecting === true)
            return qsTranslate("CallPage", "Reconnecting...")

        if (audioState.active === true)
            return qsTranslate("CallPage", qsTranslate("CallPage", "Connected"))

        if (audioStarted)
            return qsTranslate("CallPage", "Connecting...")

        if (membershipJoined)
            return qsTranslate("CallPage", "Call presence joined")

        return qsTranslate("CallPage", "Not connected")
    }

    function participantInitial(name) {
        name = String(name || "P").trim()
        return name.length > 0
                ? name.charAt(0).toUpperCase()
                : "P"
    }

    function stopRingback() {
        console.info("ASTRO_RTC_JOIN_DIAG: stopRingback begin",
                     "playing:", ringbackAudio.playing, "status:", ringbackAudio.status)
        ringbackRequested = false
        ringbackAudio.stop()
        console.info("ASTRO_RTC_JOIN_DIAG: stopRingback complete",
                     "playing:", ringbackAudio.playing)
    }

    function playConnectionTone() {
        console.info("ASTRO_RTC_JOIN_DIAG: playConnectionTone begin",
                     "alreadyPlayed:", connectionTonePlayed,
                     "ringbackPlaying:", ringbackAudio.playing,
                     "connectionStatus:", connectionDing.status)
        if (connectionTonePlayed) {
            console.info("ASTRO_RTC_JOIN_DIAG: playConnectionTone skipped; already played")
            return
        }

        connectionTonePlayed = true
        connectionToneRequested = true
        stopRingback()

        // Play immediately when the WAV is already loaded. Otherwise the
        // SoundEffect status handler below starts it once loading completes.
        if (connectionDing.status === SoundEffect.Ready) {
            connectionDing.play()
            connectionToneRequested = false
        }

        console.info("ASTRO_RTC_JOIN_DIAG: playConnectionTone complete",
                     "playing:", connectionDing.playing,
                     "status:", connectionDing.status)
    }

    function startRingback(restartPlayback) {
        if (!directCall || remoteAnswered)
            return

        if (ringbackSource.length === 0 && backend)
            ringbackSource = backend.rtcRingbackToneUrl()

        if (ringbackSource.length === 0) {
            console.warn("ASTRO_CALL_RINGBACK: no ringback audio source is available")
            return
        }

        // Keep the request flag set while restarting: the WAV may still be
        // loading, in which case onStatusChanged starts it once it is ready.
        if (restartPlayback === true)
            ringbackAudio.stop()

        ringbackRequested = true

        console.info(
            "ASTRO_CALL_RINGBACK: requested",
            "source:", ringbackSource,
            "soundEffectStatus:", ringbackAudio.status,
            "playing:", ringbackAudio.playing,
            "restart:", restartPlayback === true
        )

        if (ringbackAudio.status === SoundEffect.Ready &&
                !ringbackAudio.playing) {
            ringbackAudio.play()
        }

        if (!noAnswerTimer.running)
            noAnswerTimer.restart()
    }

    // A single playback of the same cached WAV marks a successful connection.
    SoundEffect {
        id: connectionDing
        source: root.backend ? root.backend.rtcConnectionToneUrl() : ""
        loops: 1
        // Keep the connection confirmation gentle; the previous full-volume
        // high-pitched chime was uncomfortable on device speakers.
        volume: 0.35

        onStatusChanged: {
            if (root.connectionToneRequested && status === SoundEffect.Ready) {
                play()
                root.connectionToneRequested = false
            }
        }
    }

    SoundEffect {
        id: remoteHangupTone
        source: root.backend ? root.backend.rtcHangupToneUrl() : ""
        loops: 1
        volume: 0.25
    }

    // SoundEffect uses Qt's short-WAV sound-effects backend rather than
    // QMediaPlayer/MediaHub, which failed to recognise this valid PCM WAV.
    SoundEffect {
        id: ringbackAudio
        source: root.ringbackSource
        loops: SoundEffect.Infinite
        volume: 1.0

        onStatusChanged: {
            console.info(
                "ASTRO_CALL_RINGBACK: sound effect status",
                status,
                "source:", source,
                "playing:", playing,
                "requested:", root.ringbackRequested
            )

            if (root.ringbackRequested &&
                    status === SoundEffect.Ready &&
                    !playing) {
                console.info("ASTRO_CALL_RINGBACK: WAV ready; starting SoundEffect")
                play()
            } else if (status === SoundEffect.Error) {
                console.warn(
                    "ASTRO_CALL_RINGBACK: SoundEffect could not load WAV",
                    "source:", source
                )
            }
        }

        onPlayingChanged: {
            console.info(
                "ASTRO_CALL_RINGBACK: SoundEffect playing:",
                playing
            )
        }
    }

    Timer {
        id: noAnswerTimer
        interval: 90000
        repeat: false
        onTriggered: {
            if (!root.directCall || root.remoteAnswered)
                return

            // Group direct messages may keep the call open for other people.
            // Stop the outgoing ringback after the normal wait, but do not
            // automatically leave the group call.
            if (!root.autoHangup) {
                root.stopRingback()
                return
            }

            // In a one-to-one call, local LiveKit audio may already be
            // connected while we are still waiting for the other person.
            // If nobody has answered by the end of ringback, tear down the
            // whole call rather than leaving an empty, connected session.
            if (root.pendingOperation.length > 0) {
                root.startRingback(true)
                restart()
                return
            }

            console.info(
                "ASTRO_CALL_RINGBACK: no answer timeout; ending one-to-one call",
                "audioStarted:", root.audioStarted,
                "audioActive:", root.audioState.active === true
            )
            root.stopRingback()
            root.actionError = qsTranslate("CallPage", "No answer")
            root.hangUp()
        }
    }

    // Keep observing the native window after calls and screen sharing stop:
    // Mir exposure loss can outlive the RTC operation that triggered it.
    RenderLifecycleMonitor {
        monitoringEnabled: root.visible
    }

    // Keep the QML event-loop heartbeat for the whole call, including after
    // the stop callback. This distinguishes a blocked QML thread from a
    // stalled Qt Quick scenegraph/render thread.
    Timer {
        interval: 2000
        repeat: true
        running: root.visible
        onTriggered: console.info(
            "ASTRO_SCREEN_SHARE_DIAG: QML heartbeat",
            "operation:", root.pendingOperation,
            "active:", root.screenShareStarted,
            "visible:", root.visible,
            "appState:", Qt.application.state
        )
    }

    Component.onCompleted: {
        restoreCameraResolution()
        revealCallControls()
        console.info(
            "ASTRO_CALL_RINGBACK: audio capabilities",
            "source:", ringbackSource
        )
        if (backend && directCall) {
            ringbackSource = backend.rtcRingbackToneUrl()
            console.info("ASTRO_CALL_RINGBACK: resolved source", ringbackSource)
        }
    }

    onBackendChanged: restoreCameraResolution()

    onDirectCallChanged: {
        if (directCall && backend && ringbackSource.length === 0)
            ringbackSource = backend.rtcRingbackToneUrl()
    }

    onVideoStartedChanged: {
        if (!videoStarted && poppedOutParticipantIsLocal)
            restorePoppedOutParticipant()

        if (videoStarted) {
            // Native libhybris owns capture directly. It bypasses the QtUbuntu
            // QCamera control that unloads when the app is backgrounded.
            if (backend && roomId) {
                nativeCameraRunning = false
                nativeCameraRoomId = roomId
                backend.startRtcBackgroundCamera(nativeCameraRoomId, "")
            }
        } else {
            nativeCameraRunning = false
            nativeCameraDeviceId = ""
            if (backend && (nativeCameraRoomId || roomId))
                backend.stopRtcBackgroundCamera(nativeCameraRoomId || roomId)
            nativeCameraRoomId = ""
        }
    }

    Component.onDestruction: {
        noAnswerTimer.stop()
        root.stopRingback()
        if (backend && (nativeCameraRoomId || roomId))
            backend.stopRtcBackgroundCamera(nativeCameraRoomId || roomId)
        if (backend && screenShareRoomId.length > 0)
            backend.stopRtcScreenShare(screenShareRoomId)
    }

    onAudioStateChanged: {
        for (var avatarIndex = 0; avatarIndex < participants.length; ++avatarIndex) {
            var avatarIdentity = participants[avatarIndex].identity || ""
            requestParticipantAvatar(
                avatarIdentity, participantAvatarMxc(avatarIdentity)
            )
        }

        // Do not infer that the remote party answered from the participant
        // model here: it can be populated during local session setup. The
        // LiveKit participant_connected/active events below are authoritative.

        if (audioState.active === true) {
            audioStarted = true
            membershipJoined = true
        } else if (audioState.connectionState === "Disconnected" &&
                   pendingOperation.length === 0) {
            if (backend && screenShareRoomId.length > 0)
                backend.stopRtcScreenShare(screenShareRoomId)
            audioStarted = false
            localAudioLevel = 0
            localSpeaking = false
            membershipJoined = membershipState.joinedByMe === true
            videoStarted = false
            screenShareStarted = false
            screenShareAudioRequested = false
            screenShareChoiceVisible = false
            screenShareRoomId = ""
            muted = false
            for (var i = 0; i < participants.length; ++i) {
                remoteVideoCleared(participants[i].identity, "camera")
                remoteVideoCleared(participants[i].identity, "screenshare")
            }
        }
    }



    Connections {
        target: root.backend
        ignoreUnknownSignals: true

        onMatrixRtcBackgroundCameraActionFinished: {
            if (roomId !== root.roomId)
                return

            root.nativeCameraRunning = running
            root.nativeCameraDeviceId = running ? (deviceId || "") : ""
            if (error && error.length > 0) {
                root.nativeCameraRunning = false
                root.nativeCameraDeviceId = ""
                root.actionError = error
                console.warn("ASTRO_RTC_CAMERA: native camera start failed:", error)
            }
        }
    }

    Connections {
        target: root.backend
        ignoreUnknownSignals: true

        onMatrixRtcActionFinished: {
            if (roomId !== root.roomId)
                return

            if (root.pendingOperation === "join") {
                root.pendingOperation = ""

                if (error && error.length > 0) {
                    root.actionError = error
                    return
                }

                root.membershipJoined = true
                root.startAudio()

            } else if (root.pendingOperation === "leave") {
                root.pendingOperation = ""

                if (error && error.length > 0) {
                    root.actionError = error
                    return
                }

                root.membershipJoined = false
                root.audioStarted = false
                root.videoStarted = false
                root.screenShareStarted = false
                root.screenShareAudioRequested = false
                root.screenShareRoomId = ""
                root.muted = false
                root.actionError = ""
                root.backRequested()
            }
        }

        onMatrixRtcAudioActionFinished: {
            if (roomId !== root.roomId)
                return

            var operation = root.pendingOperation
            root.pendingOperation = ""

            if (error && error.length > 0) {
                root.actionError = error
                if (operation === "join" || operation === "start") {
                    noAnswerTimer.stop()
                    root.stopRingback()
                }
                if (operation === "stop") {
                    // Even if LiveKit shutdown reports an error, withdraw
                    // MatrixRTC membership so the user is not trapped in the call.
                    root.audioStarted = false
                    root.videoStarted = false
                    root.screenShareStarted = false
                    root.screenShareAudioRequested = false
                    root.screenShareRoomId = ""
                    root.leaveMembership()
                } else if (operation === "stopAfterExternalLeave") {
                    // MatrixRTC membership was already removed by the room
                    // participant control. Do not issue a second leave.
                    root.membershipJoined = false
                    root.audioStarted = false
                    root.videoStarted = false
                    root.screenShareStarted = false
                    root.screenShareAudioRequested = false
                    root.screenShareRoomId = ""
                    root.muted = false
                    root.backRequested()
                }
                return
            }

            root.actionError = ""

            if (operation === "start") {
                root.audioStarted = true
                root.muted = false

                // Group calls do not necessarily receive a new remote
                // participant_connected event when the local user joins.
                // Confirm the successful local LiveKit start instead. Direct
                // calls keep their existing remote-participant connection cue.
                if (!root.directCall)
                    root.playConnectionTone()

                // Do not restart ringback here: the timeout must never turn a
                // successfully established local LiveKit session into hangup.

            } else if (operation === "mute") {
                root.muted = root.pendingMuted

            } else if (operation === "stop") {
                root.audioStarted = false
                root.muted = false
                root.leaveMembership()

            } else if (operation === "stopAfterExternalLeave") {
                // The room participant control already left MatrixRTC. Only
                // finish closing LiveKit/media here; never leave a second time.
                root.membershipJoined = false
                root.audioStarted = false
                root.videoStarted = false
                root.screenShareStarted = false
                root.screenShareAudioRequested = false
                root.screenShareRoomId = ""
                root.muted = false
                root.actionError = ""
                root.backRequested()
            }
        }

        onMatrixRtcVideoActionFinished: {
            if (roomId !== root.roomId)
                return

            var operation = root.pendingOperation
            root.pendingOperation = ""

            if (error && error.length > 0) {
                root.actionError = error
                return
            }

            root.actionError = ""

            if (operation === "startVideo") {
                root.videoStarted = true

            } else if (operation === "stopVideo") {
                root.videoStarted = false

            } else if (operation === "changeResolutionStop") {
                // Stopping the track first lets LiveKit create a new source
                // with the selected dimensions. The false transition also
                // releases the native camera before the new capture starts.
                root.videoStarted = false
                root.pendingOperation = "changeResolutionStart"
                root.backend.startRtcVideo(
                    root.roomId,
                    root.cameraResolutionWidth,
                    root.cameraResolutionHeight
                )

            } else if (operation === "changeResolutionStart") {
                root.videoStarted = true

            } else if (operation === "switchCamera") {
                root.videoStarted = true

            } else if (operation === "stopVideoForHangup") {
                root.videoStarted = false
                root.stopAudioOrLeave()
            }
        }
    }

    Connections {
        target: root.backend
        ignoreUnknownSignals: true

        onMatrixRtcScreenShareActionFinished: {
            console.info(
                "ASTRO_SCREEN_SHARE_DIAG: QML completion handler entered",
                "roomMatches:", roomId === root.roomId,
                "operation:", root.pendingOperation,
                "error:", error
            )
            if (roomId !== root.roomId) {
                console.info("ASTRO_SCREEN_SHARE_DIAG: ignored completion for another room")
                return
            }

            var operation = root.pendingOperation
            if (operation !== "startScreenShare" &&
                    operation !== "stopScreenShare" &&
                    operation !== "stopScreenShareForHangup") {
                console.info(
                    "ASTRO_SCREEN_SHARE_DIAG: ignored stale completion",
                    "operation:", operation,
                    "error:", error
                )
                return
            }

            root.pendingOperation = ""
            if (error && error.length > 0) {
                root.actionError = error
                if (operation === "startScreenShare") {
                    root.screenShareStarted = false
                    root.screenShareAudioRequested = false
                    root.screenShareRoomId = ""
                } else if (operation === "stopScreenShare" ||
                           operation === "stopScreenShareForHangup") {
                    // Local capture has already been stopped. A signalling
                    // error must not leave the UI claiming that capture is
                    // still running or invite another stop against dead state.
                    root.screenShareStarted = false
                    root.screenShareAudioRequested = false
                    root.screenShareRoomId = ""
                } else {
                    root.screenShareStarted = false
                    root.screenShareAudioRequested = false
                    root.screenShareRoomId = ""
                }
                console.info(
                    "ASTRO_SCREEN_SHARE_DIAG: QML completion handler finished with error",
                    "operation:", operation,
                    "pendingOperation:", root.pendingOperation,
                    "screenShareStarted:", root.screenShareStarted
                )
                return
            }

            root.actionError = ""

            if (operation === "startScreenShare") {
                root.screenShareStarted = true
            } else if (operation === "stopScreenShare") {
                root.screenShareStarted = false
                root.screenShareAudioRequested = false
                root.screenShareRoomId = ""
            } else if (operation === "stopScreenShareForHangup") {
                root.screenShareStarted = false
                root.screenShareAudioRequested = false
                root.screenShareRoomId = ""
                if (root.videoStarted) {
                    root.pendingOperation = "stopVideoForHangup"
                    root.backend.stopRtcVideo(root.roomId)
                } else {
                    root.stopAudioOrLeave()
                }
            }

            console.info(
                "ASTRO_SCREEN_SHARE_DIAG: QML completion handler finished",
                "operation:", operation,
                "pendingOperation:", root.pendingOperation,
                "screenShareStarted:", root.screenShareStarted,
                "screenShareRoomId:", root.screenShareRoomId
            )
        }

        onMatrixRtcAudioEventsUpdated: {
            try {
                var payload = JSON.parse(json)
                var events = payload.events || []
                for (var i = 0; i < events.length; ++i) {
                    var event = events[i]
                    if (event.room_id !== root.roomId)
                        continue

                    if (event.type === "local_audio_level") {
                        var level = Number(event.audio_level || 0)
                        root.localAudioLevel = root.muted || !root.callActive ||
                                !isFinite(level)
                                ? 0 : Math.max(0, Math.min(1, level))
                        root.localSpeaking = !root.muted && root.callActive &&
                                event.speaking === true
                        continue
                    }

                    if (event.type === "participant_connected" ||
                            event.type === "participant_active") {
                        console.info("ASTRO_RTC_JOIN_DIAG: CallPage participant event begin",
                                     "type:", event.type, "identity:", event.identity,
                                     "room:", event.room_id, "participantTiles:", root.participants.length)
                        root.remoteAnswered = true
                        console.info("ASTRO_RTC_JOIN_DIAG: remoteAnswered set")
                        noAnswerTimer.stop()
                        console.info("ASTRO_RTC_JOIN_DIAG: noAnswerTimer stopped")
                        if (event.type === "participant_connected")
                            root.playConnectionTone()
                        else
                            root.stopRingback()
                        console.info("ASTRO_RTC_JOIN_DIAG: CallPage participant event complete",
                                     "identity:", event.identity,
                                     "participantTiles:", root.participants.length)
                    }

                    if (event.type === "camera_muted") {
                        // LiveKit may keep a muted camera track subscribed. Clear
                        // its last decoded frame just as we do on unsubscribe, so
                        // the avatar fallback is shown instead of a frozen image.
                        root.remoteVideoCleared(event.identity, "camera")
                    } else if (event.type === "track_unsubscribed") {
                        if (event.is_camera === true)
                            root.remoteVideoCleared(event.identity, "camera")
                        if (event.is_screenshare === true)
                            root.remoteVideoCleared(event.identity, "screenshare")
                    } else if (event.type === "participant_disconnected") {
                        root.remoteVideoCleared(event.identity, "camera")
                        root.remoteVideoCleared(event.identity, "screenshare")

                        // In a direct call, the remote participant leaving is
                        // the remote hang-up signal. End our local MatrixRTC /
                        // LiveKit session too, rather than leaving the caller
                        // stranded in an empty call.
                        if (root.autoHangup && root.remoteAnswered &&
                                (root.audioStarted ||
                                 root.audioState.active === true) &&
                                root.pendingOperation.length === 0) {
                            console.info(
                                "ASTRO_CALL: remote participant hung up; ending local call",
                                "identity:", event.identity
                            )
                            root.stopRingback()
                            noAnswerTimer.stop()
                            remoteHangupTone.play()
                            root.hangUp()
                        }
                    }
                }
            } catch (error) {
                console.warn("Could not process LiveKit video cleanup:", error)
            }
        }
    }

    // Any participant tile can be popped out into this movable overlay.
    // Its original grid tile is temporarily removed, avoiding duplicate
    // subscriptions/renderers for the same participant stream.
    Item {
        id: poppedOutVideo
        z: 50
        x: root.poppedOutParticipantX
        y: root.poppedOutParticipantY
        width: units.gu(20)
        height: width * 4 / 3
        visible: root.poppedOutParticipantKey.length > 0 &&
                 (root.poppedOutParticipantIsLocal
                  ? root.videoStarted
                  : root.participants.some(function(p) {
                        return String(p.identity || "") === root.poppedOutParticipantIdentity
                    }))

        Rectangle {
            anchors.fill: parent
            color: root.themeColor("call.surface", "#182630")
            radius: units.gu(0.8)
        }

        RtcVideoItem {
            id: poppedOutVideoRenderer
            anchors.fill: parent
            backend: root.backend
            roomId: root.roomId
            identity: root.poppedOutParticipantIdentity
            source: "camera"
            visible: true
        }

        // Keep the participant identity visible until the popped-out
        // renderer has decoded its first camera frame. The grid tile has
        // this fallback already; the floating renderer needs its own copy.
        Item {
            id: poppedOutAvatarFallback
            anchors.fill: parent
            z: 2
            visible: !poppedOutVideoRenderer ||
                     poppedOutVideoRenderer.hasFrame !== true

            property string participantName: root.poppedOutParticipantIsLocal
                ? "You"
                : root.participantDisplayName(
                      root.poppedOutParticipantIdentity,
                      root.poppedOutParticipantName)

            Component.onCompleted: {
                if (!root.poppedOutParticipantIsLocal)
                    root.requestParticipantAvatar(
                        root.poppedOutParticipantIdentity,
                        root.participantAvatarMxc(root.poppedOutParticipantIdentity))
            }
            onParticipantNameChanged: {
                if (!root.poppedOutParticipantIsLocal)
                    root.requestParticipantAvatar(
                        root.poppedOutParticipantIdentity,
                        root.participantAvatarMxc(root.poppedOutParticipantIdentity))
            }

            Column {
                anchors.centerIn: parent
                width: parent.width
                spacing: units.gu(1)

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width * 0.48, units.gu(10))
                    height: width
                    radius: width / 2
                    color: root.themeColor("call.action_background", "#426B8A")
                    clip: true

                    Text {
                        anchors.centerIn: parent
                        text: root.participantInitial(
                                  poppedOutAvatarFallback.participantName)
                        color: root.themeColor("text.primary", "white")
                        font.pixelSize: parent.width * 0.38
                        font.bold: true
                        visible: poppedOutAvatarImage.status !== Image.Ready
                    }

                    Image {
                        id: poppedOutAvatarImage
                        anchors.fill: parent
                        source: root.poppedOutParticipantIsLocal ? "" :
                            (root.participantAvatarCache[
                                root.poppedOutParticipantIdentity] || "")
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        visible: status === Image.Ready
                    }
                }

                Text {
                    width: parent.width - units.gu(2)
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: poppedOutAvatarFallback.participantName
                    color: root.themeColor("text.primary", "white")
                    font.family: root.themeFontFamily
                    font.pixelSize: units.gu(1.5 * root.themeTextScale)
                    font.bold: true
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                }
            }
        }

        Connections {
            target: root
            onRemoteVideoCleared: {
                if (!root.poppedOutParticipantIsLocal &&
                        identity === root.poppedOutParticipantIdentity &&
                        source === "camera" && poppedOutVideoRenderer)
                    poppedOutVideoRenderer.clearFrame()
            }
        }

        MouseArea {
            id: poppedOutVideoDrag
            anchors.fill: parent
            anchors.bottomMargin: units.gu(4)
            drag.target: poppedOutVideo
            drag.axis: Drag.XAndYAxis
            drag.minimumX: 0
            drag.maximumX: Math.max(0, root.width - poppedOutVideo.width)
            drag.minimumY: 0
            drag.maximumY: Math.max(0, root.height - poppedOutVideo.height)
            property real lastPointerX: 0
            property real lastPointerY: 0
            property real velocityX: 0
            property real velocityY: 0
            property double lastSampleTime: 0
            property real flickTargetX: poppedOutVideo.x
            property real flickTargetY: poppedOutVideo.y

            onPressed: {
                poppedOutVideoFlick.stop()
                var point = mapToItem(root, mouse.x, mouse.y)
                lastPointerX = point.x
                lastPointerY = point.y
                lastSampleTime = Date.now()
                velocityX = 0
                velocityY = 0
            }

            onPositionChanged: {
                if (!pressed)
                    return
                var point = mapToItem(root, mouse.x, mouse.y)
                var now = Date.now()
                var elapsed = now - lastSampleTime
                if (elapsed > 0) {
                    velocityX = velocityX * 0.55 +
                            ((point.x - lastPointerX) / elapsed) * 0.45
                    velocityY = velocityY * 0.55 +
                            ((point.y - lastPointerY) / elapsed) * 0.45
                }
                lastPointerX = point.x
                lastPointerY = point.y
                lastSampleTime = now
            }

            onReleased: {
                var limit = 2.4
                flickTargetX = Math.max(0, Math.min(
                    root.width - poppedOutVideo.width,
                    poppedOutVideo.x + Math.max(-limit, Math.min(limit, velocityX)) * 190))
                flickTargetY = Math.max(0, Math.min(
                    root.height - poppedOutVideo.height,
                    poppedOutVideo.y + Math.max(-limit, Math.min(limit, velocityY)) * 190))
                if (Math.abs(flickTargetX - poppedOutVideo.x) +
                        Math.abs(flickTargetY - poppedOutVideo.y) > units.gu(1))
                    poppedOutVideoFlick.start()
            }

            ParallelAnimation {
                id: poppedOutVideoFlick
                NumberAnimation {
                    target: poppedOutVideo
                    property: "x"
                    to: poppedOutVideoDrag.flickTargetX
                    duration: 420
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: poppedOutVideo
                    property: "y"
                    to: poppedOutVideoDrag.flickTargetY
                    duration: 420
                    easing.type: Easing.OutCubic
                }
            }
        }

        Rectangle {
            z: 2
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: units.gu(4)
            color: "#B8172530"
            radius: units.gu(0.7)
            Text {
                anchors.left: parent.left
                anchors.leftMargin: units.gu(1)
                anchors.right: restorePoppedOutButton.left
                anchors.rightMargin: units.gu(1)
                anchors.verticalCenter: parent.verticalCenter
                text: root.poppedOutParticipantName
                color: "white"
                font.family: root.themeFontFamily
                font.pixelSize: units.gu(1.3 * root.themeTextScale)
                elide: Text.ElideRight
            }
            Rectangle {
                id: restorePoppedOutButton
                anchors.right: parent.right
                anchors.rightMargin: units.gu(0.5)
                anchors.verticalCenter: parent.verticalCenter
                width: units.gu(3)
                height: units.gu(3)
                radius: units.gu(0.5)
                color: root.themeColor("call.control_idle", "#40596D")
                Text { anchors.centerIn: parent; text: "×"; color: "white"; font.pixelSize: units.gu(2.2) }
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.restorePoppedOutParticipant()
                }
            }
        }

        // Render the outline after the video renderer and overlays so the
        // popped-out tile keeps a crisp border above live camera frames.
        Rectangle {
            anchors.fill: parent
            z: 20
            color: "transparent"
            radius: units.gu(0.8)
            border.width: units.gu(0.25)
            border.color: root.themeColor("call.border", "#8DA5B5")
        }
    }

    Rectangle {
        anchors.fill: parent
        visible: root.showingCallPage
        color: root.themeManager ? root.themeManager.values["background.page"] : (root.themeManager ? root.themeManager.values["call.video_surface"] : "#101820")
    }

    Column {
        anchors.fill: parent
        visible: root.showingCallPage
        spacing: 0

        // Header
        Rectangle {
            width: parent.width
            height: units.gu(8)
            color: (root.themeManager ? root.themeManager.values["call.surface_raised"] : "#172530")

            Row {
                anchors.fill: parent
                anchors.leftMargin: units.gu(2)
                anchors.rightMargin: units.gu(2)
                spacing: units.gu(2)

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: units.gu(5)
                    height: units.gu(5)
                    radius: units.gu(1)
                    color: (root.themeManager ? root.themeManager.values["call.surface_alt"] : "#263B4A")

                    Text {

                        font.family: root.themeFontFamily
                        anchors.centerIn: parent
                        text: "‹"
                        color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                        font.pixelSize: units.gu(4 * root.themeTextScale)
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            // Navigation must never end an active call.
                            // Only the explicit Leave button invokes hangUp().
                            root.backRequested()
                        }
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - units.gu(20)
                    spacing: units.gu(0.3)

                    Text {

                        font.family: root.themeHeadingFontFamily
                        width: parent.width
                        text: root.roomName || qsTranslate("CallPage", "Voice call")
                        color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                        font.pixelSize: units.gu(2 * root.themeTextScale)
                        font.bold: true
                        elide: Text.ElideRight
                    }

                    Row {
                        spacing: units.gu(1)
                        Text {
                            font.family: root.themeFontFamily
                            text: qsTranslate("CallPage", "MatrixRTC")
                            color: root.themeManager ? root.themeManager.values["text.secondary"] : "#91a4b5"
                            font.pixelSize: units.gu(1.3 * root.themeTextScale)
                        }
                        Text {
                            font.family: root.themeFontFamily
                            visible: root.callActive
                            text: root.formattedCallDuration()
                            color: root.themeColor("call.success_bright", "#8DE0AD")
                            font.pixelSize: units.gu(1.3 * root.themeTextScale)
                            font.weight: Font.DemiBold
                        }
                    }
                }

                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: units.gu(0.8)

                    Text {
                        font.family: root.themeFontFamily
                        // Encrypted rooms fail closed: an active call can only
                        // start after its local LiveKit E2EE key provider is installed.
                        visible: root.callActive && root.roomEncrypted
                        text: "🔒"
                        color: root.themeColor("call.accent", "#B9D8F2")
                        font.pixelSize: units.gu(2 * root.themeTextScale)
                        verticalAlignment: Text.AlignVCenter
                    }

                    Rectangle {
                        id: displayModeButton
                        width: units.gu(7)
                        height: units.gu(5)
                        radius: units.gu(0.8)
                        color: root.displayModeMenuVisible ? root.themeColor("call.control_active", "#52718A") : root.themeColor("call.surface_alt", "#263B4A")
                        Column {
                            anchors.centerIn: parent
                            spacing: 0
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "▦"; color: root.themeColor("text.primary", "white"); font.pixelSize: units.gu(1.8 * root.themeTextScale) }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: qsTranslate("CallPage", "Display"); color: root.themeColor("text.primary", "white"); font.pixelSize: units.gu(1.0 * root.themeTextScale) }
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                root.displayModeMenuVisible = !root.displayModeMenuVisible
                                root.cameraResolutionMenuVisible = false
                            }
                        }
                    }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: units.gu(2)
                        height: units.gu(2)
                        radius: width / 2
                        color: root.callActive ? (root.themeManager ? root.themeManager.values["call.success"] : "#52C78A") : (root.themeManager ? root.themeManager.values["call.muted"] : "#71808C")
                    }
                }
            }
        }

        // Main call stage
        Rectangle {
            width: parent.width
            // Give the participant stage the controls' space when the
            // control tray is hidden, so video can use the full area below
            // the call header.
            height: Math.max(0, parent.height -
                    units.gu(8) -
                    (root.callControlsVisible ? units.gu(19) : 0))

            Behavior on height {
                NumberAnimation {
                    duration: 260
                    easing.type: Easing.InOutQuad
                }
            }
            color: (root.themeManager ? root.themeManager.values["call.video_surface"] : "#101820")

            Column {
                anchors.centerIn: parent
                width: parent.width - units.gu(4)
                spacing: units.gu(2)

                // Keep the pulse ring outside the clipped avatar item.
                // The inner Rectangle uses the same simple clipping pattern
                // as RoomView's known-good conversation avatar.
                Item {
                    id: callPeerAvatar
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: units.gu(15)
                    height: units.gu(15)
                    visible: root.participants.length === 0

                    Rectangle {
                        id: outgoingCallPulse
                        anchors.centerIn: parent
                        width: parent.width
                        height: parent.height
                        radius: width / 2
                        color: "transparent"
                        border.width: units.dp(2)
                        border.color: root.themeColor("call.accent", "#299BFF")
                        opacity: 0
                        scale: 1.0
                        visible: root.directCall && !root.incomingCall &&
                                 (root.pendingOperation === "join" ||
                                  root.pendingOperation === "start" || root.callActive) &&
                                 !root.remoteAnswered

                        SequentialAnimation {
                            running: outgoingCallPulse.visible
                            loops: Animation.Infinite
                            ParallelAnimation {
                                NumberAnimation {
                                    target: outgoingCallPulse
                                    property: "scale"
                                    from: 1.0
                                    to: 1.42
                                    duration: 3000
                                    easing.type: Easing.OutCubic
                                }
                                NumberAnimation {
                                    target: outgoingCallPulse
                                    property: "opacity"
                                    from: 0.9
                                    to: 0.0
                                    duration: 3000
                                    easing.type: Easing.OutCubic
                                }
                            }
                            PropertyAction { target: outgoingCallPulse; property: "scale"; value: 1.0 }
                            PropertyAction { target: outgoingCallPulse; property: "opacity"; value: 0.0 }
                        }
                    }

                    Rectangle {
                        id: callPeerAvatarClip
                        anchors.fill: parent
                        radius: width / 2
                        color: root.remoteAnswered
                               ? root.themeColor("call.video_surface_alt", "#263F52")
                               : "#59636B"
                        clip: true

                        Text {
                            anchors.centerIn: parent
                            text: root.participantInitial(root.roomName || "A")
                            color: root.remoteAnswered
                                   ? root.themeColor("call.video_text", "#D8E7F1")
                                   : "#D0D3D5"
                            font.family: root.themeFontFamily
                            font.pixelSize: units.gu(6 * root.themeTextScale)
                            font.bold: true
                            visible: callPeerAvatarSource.status !== Image.Ready
                        }

                        Image {
                            id: callPeerAvatarSource
                            anchors.fill: parent
                            source: root.peerAvatarUrl
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                            visible: false
                        }

                        // Restore the circular alpha mask that previously
                        // produced the correct avatar shape.
                        OpacityMask {
                            id: callPeerAvatarMask
                            anchors.fill: parent
                            source: callPeerAvatarSource
                            maskSource: Rectangle {
                                width: callPeerAvatarClip.width
                                height: callPeerAvatarClip.height
                                radius: width / 2
                                color: "white"
                            }
                            visible: callPeerAvatarSource.status === Image.Ready
                        }

                        // Darken the unanswered avatar without changing its
                        // colours or running a separate image effect.
                        Rectangle {
                            anchors.fill: parent
                            radius: width / 2
                            color: "black"
                            opacity: root.remoteAnswered ? 0.0 : 0.45
                            visible: callPeerAvatarSource.status === Image.Ready
                        }
                    }
                }

                Text {

                    font.family: root.themeFontFamily
                    width: parent.width
                    text: root.participants.length === 0
                          ? (root.roomName || "Your call")
                          : root.participants.length +
                            (root.participants.length === 1
                             ? " participant"
                             : " participants")
                    color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                    font.pixelSize: units.gu(2.4 * root.themeTextScale)
                    font.bold: true
                    horizontalAlignment: Text.AlignHCenter
                    visible: root.participants.length === 0
                }

                Text {

                    font.family: root.themeFontFamily
                    width: parent.width
                    text: root.statusText()
                    color: root.callActive ? (root.themeManager ? root.themeManager.values["call.success_bright"] : "#8DE0AD") : (root.themeManager ? root.themeManager.values["call.muted_text"] : "#A9BAC6")
                    font.pixelSize: units.gu(1.7 * root.themeTextScale)
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                }

                Text {

                    font.family: root.themeFontFamily
                    width: parent.width
                    visible: root.videoStarted
                    text: qsTranslate("CallPage", "Camera is publishing")
                    color: (root.themeManager ? root.themeManager.values["call.success_bright"] : "#8DE0AD")
                    font.pixelSize: units.gu(1.4 * root.themeTextScale)
                    horizontalAlignment: Text.AlignHCenter
                }

                Text {

                    font.family: root.themeFontFamily
                    width: parent.width
                    visible: root.actionError.length > 0
                    text: root.actionError
                    color: (root.themeManager ? root.themeManager.values["call.danger"] : "#FFAAA5")
                    font.pixelSize: units.gu(1.4 * root.themeTextScale)
                    wrapMode: Text.WordWrap
                    horizontalAlignment: Text.AlignHCenter
                }
            }

            // Keep the participant list scrollable for larger group calls.
            // Only tiles intersecting the viewport create native video renderers;
            // scrolling therefore does not create an unbounded set of surfaces.
            Flickable {
                id: participantFlickable
                anchors.fill: parent
                contentWidth: width
                contentHeight: participantGrid.y + participantGrid.height + participantGrid.anchors.margins
                clip: true
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds

                Flow {
                    id: participantGrid
                    anchors.margins: root.displayMode === "activeSpeaker" || root.participants.length === 1
                                    ? 0 : units.gu(2)
                    width: participantFlickable.width - 2 * anchors.margins
                    x: anchors.margins
                    y: anchors.margins
                    spacing: units.gu(1)
                    height: childrenRect.height

                    Repeater {
                    model: root.participantDisplayList()

                    delegate: Rectangle {
                        id: participantTile
                        property string participantIdentity: String(modelData.identity || "")
                        property bool localParticipant: modelData.isLocal === true
                        property bool poppedOut: root.isParticipantPoppedOut(modelData)
                        property bool activeSpeakerLayout: root.displayMode !== "grid"
                        property bool participantSpeaking: localParticipant
                            ? root.localSpeaking : modelData.speaking === true
                        property int displayedParticipantCount: root.participantGridCount()
                        property int visibleParticipantIndex: root.participantGridIndex(index)
                        visible: !poppedOut
                        width: poppedOut ? 0 : (activeSpeakerLayout
                            ? (visibleParticipantIndex === 0 ? parent.width : (parent.width - 2 * parent.spacing) / 3)
                            : (displayedParticipantCount === 1 ? parent.width
                               : (parent.width - ((parent.width >= units.gu(65) ? 3 : 2) - 1) * parent.spacing) /
                                 (parent.width >= units.gu(65) ? 3 : 2)))
                        height: poppedOut ? 0 : (activeSpeakerLayout
                                ? (visibleParticipantIndex === 0 ? Math.max(units.gu(22), participantFlickable.height * 0.62)
                                               : Math.max(units.gu(10), participantFlickable.height * 0.25))
                                : (displayedParticipantCount === 1
                                   ? participantFlickable.height - 2 * participantGrid.anchors.margins
                                   : Math.max(units.gu(14), Math.min(participantFlickable.height * 0.48, width * 0.72))))
                        radius: displayedParticipantCount === 1 ? 0 : units.gu(1)
                        clip: true
                        color: participantSpeaking
                            ? root.themeColor("call.action_joined", "#294C43")
                            : root.themeColor("call.surface_alt", "#263B4A")
                        border.width: displayedParticipantCount === 1
                                    ? 0
                                    : (participantSpeaking
                                        ? units.gu(0.2) : 0)
                        border.color: root.themeColor("call.video_border", "#65D69B")

                        // Give each visible participant an independently filtered
                        // renderer. The enclosing Flickable activates only viewport tiles.
                        Loader {
                            id: remoteVideoLoader
                            anchors.fill: parent
                            // Activate only while this tile intersects the viewport.
                            // The renderer is destroyed when scrolled well out of view.
                            active: (root.callActive ||
                                     (participantTile.localParticipant && root.videoStarted)) &&
                                    !participantTile.poppedOut &&
                                    parent.y + parent.height > participantFlickable.contentY &&
                                    parent.y < participantFlickable.contentY + participantFlickable.height
                            visible: status === Loader.Ready
                            sourceComponent: Component {
                                RtcVideoItem {
                                    anchors.fill: parent
                                    backend: root.backend
                                    roomId: root.roomId
                                    identity: modelData.identity || ""
                                    source: "camera"
                                    visible: true
                                }
                            }
                        }

                        Item {
                            id: remoteScreenVideo
                            property bool hasFrame: false
                            function clearFrame() {}
                            anchors.fill: parent
                            visible: false
                        }

                        Connections {
                            target: root
                            onRemoteVideoCleared: {
                                if (identity !== modelData.identity)
                                    return

                                if (source === "camera") {
                                    Qt.callLater(function() {
                                        if (remoteVideoLoader.item)
                                            remoteVideoLoader.item.clearFrame()
                                    })
                                } else if (source === "screenshare") {
                                    // A screen-share track can temporarily occupy the
                                    // participant's video presentation. Clear the tile's
                                    // active renderer as well as the legacy screen-share
                                    // placeholder so the avatar is shown immediately.
                                    // If the camera track is still active, its next frame
                                    // will naturally replace the avatar again.
                                    Qt.callLater(function() {
                                        if (remoteVideoLoader.item)
                                            remoteVideoLoader.item.clearFrame()
                                        if (remoteScreenVideo)
                                            remoteScreenVideo.clearFrame()
                                    })
                                }
                            }
                        }

                        // Participant avatar and identity remain visible until
                        // that participant's own video renderer has a decoded frame.
                        Row {
                            anchors.centerIn: parent
                            spacing: units.gu(1)
                            // Video takes over the tile once its first frame arrives.
                            visible: !remoteVideoLoader.item ||
                                     remoteVideoLoader.item.hasFrame !== true

                            property real avatarSize: participantTile.displayedParticipantCount === 1
                                ? Math.min(Math.min(parent.width, parent.height) * 0.44,
                                           units.gu(32))
                                : units.gu(8)
                            property string participantIdentity: String(modelData.identity || "")
                            property string participantMxc: root.participantAvatarMxc(participantIdentity)

                            Component.onCompleted: root.requestParticipantAvatar(
                                participantIdentity, participantMxc)
                            onParticipantMxcChanged: root.requestParticipantAvatar(
                                participantIdentity, participantMxc)

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.avatarSize
                                height: parent.avatarSize
                                radius: width / 2
                                color: root.themeColor("call.action_background", "#426B8A")
                                clip: true

                                Text {
                                    anchors.centerIn: parent
                                    text: root.participantInitial(
                                        root.participantDisplayName(
                                            parent.parent.participantIdentity, modelData.name))
                                    color: root.themeColor("text.primary", "white")
                                    font.pixelSize: parent.parent.avatarSize * 0.38
                                    font.bold: true
                                    visible: participantAvatarImage.status !== Image.Ready
                                }

                                Image {
                                    id: participantAvatarImage
                                    anchors.fill: parent
                                    source: root.participantAvatarCache[
                                        parent.parent.participantIdentity] || ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: true
                                    visible: status === Image.Ready
                                }
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: units.gu(0.5)

                                // Encryption-state labels are shown with the
                                // avatar fallback, never over a live video frame.
                                Text {
                                    visible: {
                                        var status = String(modelData.encryptionStatus || "").toLowerCase()
                                        return status === "decryptionfailed" ||
                                               status === "encryptionfailed" ||
                                               status === "internalerror"
                                    }
                                    text: qsTranslate("CallPage", "🔒 Encryption failed")
                                    color: root.themeColor("call.danger_bright", "#FF6B6B")
                                    font.family: root.themeFontFamily
                                    font.pixelSize: units.gu(1.35 * root.themeTextScale)
                                    font.bold: true
                                }

                                Text {
                                    visible: String(modelData.encryptionStatus || "").toLowerCase() === "missingkey"
                                    text: qsTranslate("CallPage", "🔒 Waiting for encryption key")
                                    color: root.themeColor("call.warning_bright", "#FFC66D")
                                    font.family: root.themeFontFamily
                                    font.pixelSize: units.gu(1.3 * root.themeTextScale)
                                }

                                Text {
                                    text: participantTile.participantSpeaking ? qsTranslate("CallPage", "Speaking") : qsTranslate("CallPage", "Connected")
                                    color: participantTile.participantSpeaking
                                        ? root.themeColor("call.success_bright", "#8DE0AD")
                                        : root.themeColor("call.muted_text", "#A9BAC6")
                                    font.family: root.themeFontFamily
                                    font.pixelSize: units.gu(1.4 * root.themeTextScale)
                                }
                            }
                        }

                        Rectangle {
                            id: popOutParticipantButton
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: units.gu(0.7)
                            z: 30
                            width: units.gu(3.6)
                            height: width
                            radius: units.gu(0.7)
                            color: "#B8172530"
                            Text {
                                anchors.centerIn: parent
                                text: "↗"
                                color: "white"
                                font.pixelSize: units.gu(1.9)
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: root.popOutParticipant(modelData)
                            }
                        }

                        // Match the renderer's centred KeepAspectRatio rectangle.
                        // The nameplate is parented to this item so it cannot be
                        // dragged into the tile's letterboxed background.
                        Item {
                            id: participantVideoArea
                            anchors.centerIn: parent
                            property real frameAspectRatio:
                                remoteVideoLoader.item && remoteVideoLoader.item.frameHeight > 0
                                ? remoteVideoLoader.item.frameWidth / remoteVideoLoader.item.frameHeight
                                : parent.width / Math.max(1, parent.height)
                            width: Math.min(parent.width, parent.height * frameAspectRatio)
                            height: Math.min(parent.height, parent.width / Math.max(0.001, frameAspectRatio))
                            visible: remoteVideoLoader.item && remoteVideoLoader.item.hasFrame === true
                        }

                        // A draggable nameplate stays entirely inside the visible
                        // incoming picture, not the surrounding participant tile.
                        Rectangle {
                            id: participantNameplate
                            parent: participantVideoArea
                            z: 20
                            property string participantName:
                                root.participantDisplayName(participantTile.participantIdentity, modelData.name)
                            property var savedPosition:
                                root.participantNameplatePosition(participantTile.participantIdentity)
                            x: Math.max(0, Math.min(parent.width - width,
                                savedPosition.x * Math.max(0, parent.width - width)))
                            y: Math.max(0, Math.min(parent.height - height,
                                savedPosition.y * Math.max(0, parent.height - height)))
                            width: Math.min(parent.width - units.gu(2), Math.max(units.gu(12),
                                nameplateText.implicitWidth + units.gu(3.5)))
                            height: units.gu(4.4)
                            radius: units.gu(0.65)
                            color: root.themeColor("call.nameplate_background", "#172530")
                            border.width: units.gu(0.1)
                            border.color: root.themeColor("call.border", "#8DA5B5")
                            opacity: 0.94

                            Text {
                                id: nameplateText
                                anchors.fill: parent
                                anchors.leftMargin: units.gu(1.5)
                                anchors.rightMargin: microphoneStateIcon.width + units.gu(2.2)
                                verticalAlignment: Text.AlignVCenter
                                horizontalAlignment: Text.AlignHCenter
                                text: participantNameplate.participantName
                                color: root.themeColor("call.nameplate_text", "#FFFFFF")
                                font.family: root.themeFontFamily
                                font.pixelSize: units.gu(1.5 * root.themeTextScale)
                                font.bold: true
                                elide: Text.ElideRight
                            }

                            Text {
                                id: microphoneStateIcon
                                anchors.right: parent.right
                                anchors.rightMargin: units.gu(0.8)
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.microphoneAvailable === true &&
                                      modelData.microphoneMuted === false ? "🎤" : "🔇"
                                color: modelData.microphoneAvailable === true &&
                                       modelData.microphoneMuted === false
                                    ? root.themeColor("call.nameplate_text", "#FFFFFF")
                                    : root.themeColor("call.warning_bright", "#FFC66D")
                                font.pixelSize: units.gu(1.7 * root.themeTextScale)
                                opacity: 0.98
                            }

                            MouseArea {
                                id: nameplateDrag
                                anchors.fill: parent
                                drag.target: participantNameplate
                                drag.axis: Drag.XAndYAxis
                                drag.minimumX: 0
                                drag.maximumX: Math.max(0, participantVideoArea.width - participantNameplate.width)
                                drag.minimumY: 0
                                drag.maximumY: Math.max(0, participantVideoArea.height - participantNameplate.height)
                                property real lastPointerX: 0
                                property real lastPointerY: 0
                                property real velocityX: 0
                                property real velocityY: 0
                                property double lastSampleTime: 0
                                property real flickTargetX: participantNameplate.x
                                property real flickTargetY: participantNameplate.y

                                onPressed: {
                                    nameplateFlick.stop()
                                    var point = mapToItem(participantTile, mouse.x, mouse.y)
                                    lastPointerX = point.x
                                    lastPointerY = point.y
                                    lastSampleTime = Date.now()
                                    velocityX = 0
                                    velocityY = 0
                                }
                                onPositionChanged: {
                                    if (!pressed)
                                        return
                                    var point = mapToItem(participantTile, mouse.x, mouse.y)
                                    var now = Date.now()
                                    var elapsed = now - lastSampleTime
                                    if (elapsed > 0) {
                                        velocityX = velocityX * 0.55 +
                                                ((point.x - lastPointerX) / elapsed) * 0.45
                                        velocityY = velocityY * 0.55 +
                                                ((point.y - lastPointerY) / elapsed) * 0.45
                                    }
                                    lastPointerX = point.x
                                    lastPointerY = point.y
                                    lastSampleTime = now
                                }
                                onReleased: {
                                    var limit = 2.0
                                    flickTargetX = Math.max(0, Math.min(
                                        participantVideoArea.width - participantNameplate.width,
                                        participantNameplate.x + Math.max(-limit, Math.min(limit, velocityX)) * 150))
                                    flickTargetY = Math.max(0, Math.min(
                                        participantVideoArea.height - participantNameplate.height,
                                        participantNameplate.y + Math.max(-limit, Math.min(limit, velocityY)) * 150))
                                    if (Math.abs(flickTargetX - participantNameplate.x) +
                                            Math.abs(flickTargetY - participantNameplate.y) > units.gu(1))
                                        nameplateFlick.start()
                                    else
                                        root.saveParticipantNameplatePosition(
                                            participantTile.participantIdentity,
                                            participantNameplate.x, participantNameplate.y,
                                            participantVideoArea.width, participantVideoArea.height,
                                            participantNameplate.width, participantNameplate.height)
                                }

                                ParallelAnimation {
                                    id: nameplateFlick
                                    NumberAnimation {
                                        target: participantNameplate
                                        property: "x"
                                        to: nameplateDrag.flickTargetX
                                        duration: 380
                                        easing.type: Easing.OutCubic
                                    }
                                    NumberAnimation {
                                        target: participantNameplate
                                        property: "y"
                                        to: nameplateDrag.flickTargetY
                                        duration: 380
                                        easing.type: Easing.OutCubic
                                    }
                                    onStopped: root.saveParticipantNameplatePosition(
                                        participantTile.participantIdentity,
                                        participantNameplate.x, participantNameplate.y,
                                        participantVideoArea.width, participantVideoArea.height,
                                        participantNameplate.width, participantNameplate.height)
                                }
                            }
                        }
                    }
                    }
                }
            }

            // Attach to the stage viewport, not the Flickable's contentItem.
            // The contentItem can be shorter than the viewport, which would
            // leave taps outside the current content extent unable to reveal
            // the controls. A parent-level TapHandler observes taps across
            // the complete stage while leaving Flickable drags and child
            // controls available.
            TapHandler {
                onTapped: root.toggleCallControls()
            }
        }

        // Controls
        Rectangle {
            id: callControlsPanel
            z: 100
            width: parent.width
            // Collapse the tray with its controls. The participant stage
            // above expands into this space while the tray is hidden.
            height: root.callControlsVisible ? units.gu(19) : 0
            opacity: 1
            enabled: root.callControlsVisible

            Behavior on height {
                NumberAnimation {
                    duration: 260
                    easing.type: Easing.InOutQuad
                }
            }
            color: (root.themeManager ? root.themeManager.values["call.surface_raised"] : "#172530")

            Column {
                anchors.fill: parent
                opacity: root.callControlsVisible ? 1 : 0
                enabled: root.callControlsVisible
                Behavior on opacity {
                    NumberAnimation { duration: 320; easing.type: Easing.InOutQuad }
                }
                anchors.margins: units.gu(2)
                spacing: units.gu(1)

                Row {
                    width: parent.width
                    height: units.gu(8)
                    spacing: units.gu(1)

                    // Microphone
                    Rectangle {
                        width: (parent.width - units.gu(4)) / 5
                        height: units.gu(7)
                        radius: units.gu(1)
                        color: root.muted ? (root.themeManager ? root.themeManager.values["call.danger_muted"] : "#8A5555") : (root.themeManager ? root.themeManager.values["call.action_joined"] : "#294C43")
                        opacity: root.callActive ? 1 : 0.4

                        // Keep the halo and microphone glyph in one fixed-size
                        // frame. The mute slash is an overlay, not a Column child,
                        // so changing mute state cannot move the microphone.
                        Column {
                            anchors.centerIn: parent
                            spacing: units.gu(0.1)

                            Item {
                                id: microphoneIconFrame
                                width: units.gu(4.8)
                                height: units.gu(4.8)
                                anchors.horizontalCenter: parent.horizontalCenter

                                // The halo is centred on the emoji itself, not on
                                // the taller microphone control tile.
                                Rectangle {
                                    width: units.gu(3.4) +
                                           units.gu(1.4) * Math.max(
                                               root.localAudioLevel,
                                               root.localSpeaking ? 0.35 : 0
                                           )
                                    height: width
                                    anchors.centerIn: parent
                                    radius: width / 2
                                    color: "transparent"
                                    border.width: units.gu(0.24)
                                    border.color: root.themeManager
                                        ? root.themeManager.values["call.success_bright"]
                                        : "#8DE0AD"
                                    opacity: root.muted || !root.callActive
                                        ? 0
                                        : root.localSpeaking ? 1.0 : 0.32

                                    Behavior on width {
                                        NumberAnimation {
                                            duration: 110
                                            easing.type: Easing.OutQuad
                                        }
                                    }

                                    Behavior on opacity {
                                        NumberAnimation { duration: 140 }
                                    }
                                }

                                Text {
                                    anchors.centerIn: parent
                                    font.family: root.themeFontFamily
                                    // Keep the same glyph and fixed position when muted.
                                    text: "🎙"
                                    color: root.themeManager
                                        ? root.themeManager.values["text.primary"]
                                        : "white"
                                    font.pixelSize: units.gu(2.5 * root.themeTextScale)
                                }

                                Text {
                                    visible: root.muted
                                    anchors.centerIn: parent
                                    text: "╱"
                                    color: root.themeManager
                                        ? root.themeManager.values["call.danger_bright"]
                                        : "#FF8585"
                                    font.pixelSize: units.gu(3.2 * root.themeTextScale)
                                    font.bold: true
                                }
                            }

                            Text {
                                font.family: root.themeFontFamily
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: root.muted
                                    ? "Muted"
                                    : root.localSpeaking ? qsTranslate("CallPage", "Speaking") : "Mic"
                                color: root.localSpeaking && !root.muted
                                    ? (root.themeManager
                                       ? root.themeManager.values["call.success_bright"]
                                       : "#8DE0AD")
                                    : (root.themeManager
                                       ? root.themeManager.values["text.primary"]
                                       : "white")
                                font.pixelSize: units.gu(1.2 * root.themeTextScale)
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: root.callActive &&
                                     root.pendingOperation.length === 0
                            onClicked: root.toggleMute()
                        }
                    }

                    // Camera
                    Rectangle {
                        id: cameraControl
                        width: (parent.width - units.gu(4)) / 5
                        height: units.gu(7)
                        radius: units.gu(1)
                        color: root.videoStarted ? (root.themeManager ? root.themeManager.values["call.action_joined"] : "#294C43") : (root.themeManager ? root.themeManager.values["call.surface_alt"] : "#263B4A")
                        opacity: root.callActive ? 1 : 0.4

                        Column {
                            anchors.centerIn: parent
                            spacing: units.gu(0.4)

                            Text {

                                font.family: root.themeFontFamily
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "📷"
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                font.pixelSize: units.gu(2.5 * root.themeTextScale)
                            }

                            Text {

                                font.family: root.themeFontFamily
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: !root.videoStarted
                                      ? "Camera"
                                      : (root.nativeCameraRunning
                                         ? "Camera on" : "Starting…")
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                font.pixelSize: units.gu(1.2 * root.themeTextScale)
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: root.callActive &&
                                     root.pendingOperation.length === 0
                            onClicked: root.toggleCamera()
                        }

                        Rectangle {
                            width: units.gu(2.5)
                            height: units.gu(2.5)
                            anchors.right: parent.right
                            anchors.top: parent.top
                            radius: units.gu(0.5)
                            color: root.cameraResolutionMenuVisible ? (root.themeManager ? root.themeManager.values["call.control_active"] : "#52718A") : (root.themeManager ? root.themeManager.values["call.control_idle"] : "#40596D")
                            z: 2

                            Text {

                                font.family: root.themeFontFamily
                                anchors.centerIn: parent
                                text: "⌃"
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                font.pixelSize: units.gu(1.8 * root.themeTextScale)
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: root.toggleCameraResolutionMenu()
                            }
                        }
                    }

                    // Share the Ubuntu Touch display
                    Rectangle {
                        id: screenShareControl
                        width: (parent.width - units.gu(4)) / 5
                        height: units.gu(7)
                        radius: units.gu(1)
                        color: root.screenShareStarted ? (root.themeManager ? root.themeManager.values["call.action_joined"] : "#294C43") : (root.themeManager ? root.themeManager.values["call.surface_alt"] : "#263B4A")
                        opacity: root.callActive ? 1 : 0.4

                        Column {
                            anchors.centerIn: parent
                            spacing: units.gu(0.4)

                            Text {

                                font.family: root.themeFontFamily
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: root.screenShareStarted ? "●" : "▣"
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                font.pixelSize: units.gu(2.5 * root.themeTextScale)
                            }

                            Text {

                                font.family: root.themeFontFamily
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: root.screenShareStarted ? qsTranslate("CallPage", "Sharing") : qsTranslate("CallPage", "Share")
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                font.pixelSize: units.gu(1.2 * root.themeTextScale)
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: root.callActive &&
                                     root.pendingOperation.length === 0
                            onClicked: root.toggleScreenShare()
                        }

                        Rectangle {
                            width: units.gu(2.5)
                            height: units.gu(2.5)
                            anchors.right: parent.right
                            anchors.top: parent.top
                            radius: units.gu(0.5)
                            visible: root.screenShareStarted && root.screenShareAudioRequested
                            color: root.screenShareAudioGainMenuVisible
                                   ? root.themeColor("call.control_active", "#52718A")
                                   : root.themeColor("call.control_idle", "#40596D")
                            z: 2

                            Text {
                                anchors.centerIn: parent
                                text: "⌃"
                                color: root.themeColor("text.primary", "white")
                                font.pixelSize: units.gu(1.8 * root.themeTextScale)
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: root.toggleScreenShareAudioGainMenu()
                            }
                        }
                    }

                    // Switch between available camera devices
                    Rectangle {
                        width: (parent.width - units.gu(4)) / 5
                        height: units.gu(7)
                        radius: units.gu(1)
                        color: (root.themeManager ? root.themeManager.values["call.surface_alt"] : "#263B4A")
                        opacity: root.nativeCameraRunning ? 1 : 0.35

                        Column {
                            anchors.centerIn: parent
                            spacing: units.gu(0.4)

                            Text {

                                font.family: root.themeFontFamily
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "⟳"
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                font.pixelSize: units.gu(2.5 * root.themeTextScale)
                            }

                            Text {

                                font.family: root.themeFontFamily
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: qsTranslate("CallPage", "Flip")
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                font.pixelSize: units.gu(1.2 * root.themeTextScale)
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: root.nativeCameraRunning &&
                                     root.pendingOperation.length === 0
                            onClicked: root.switchCamera()
                        }
                    }

                    // One state-aware action replaces separate Join and Leave buttons.
                    Rectangle {
                        width: (parent.width - units.gu(4)) / 5
                        height: units.gu(7)
                        radius: units.gu(1)
                        color: (root.callActive || root.membershipJoined)
                               ? (root.themeManager ? root.themeManager.values["call.danger_muted"] : "#853F43")
                               : (root.themeManager ? root.themeManager.values["call.action_success"] : "#315D48")
                        opacity: root.pendingOperation.length > 0 ? 0.65 : 1

                        Column {
                            anchors.centerIn: parent
                            spacing: units.gu(0.4)

                            Text {
                                font.family: root.themeFontFamily
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: root.pendingOperation === "join" ||
                                      root.pendingOperation === "start"
                                      ? "…"
                                      : (root.callActive || root.membershipJoined)
                                        ? "×" : "📞"
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                font.pixelSize: units.gu(2.5 * root.themeTextScale)
                            }

                            Text {
                                font.family: root.themeFontFamily
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: root.pendingOperation === "join" ||
                                      root.pendingOperation === "start"
                                      ? "Joining…"
                                      : (root.pendingOperation === "stop" ||
                                         root.pendingOperation === "leave" ||
                                         root.pendingOperation === "stopAfterExternalLeave" ||
                                         root.pendingOperation === "stopVideoForHangup" ||
                                         root.pendingOperation === "stopScreenShareForHangup")
                                        ? "Leaving…"
                                        : (root.callActive || root.membershipJoined)
                                          ? "Leave Call" : "Join Call"
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                font.pixelSize: units.gu(1.2 * root.themeTextScale)
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: root.pendingOperation.length === 0
                            onClicked: {
                                if (root.callActive || root.membershipJoined)
                                    root.hangUp()
                                else
                                    root.startCall()
                            }
                        }
                    }
                }

                Text {

                    font.family: root.themeFontFamily
                    width: parent.width
                    text: root.muted
                          ? "Your microphone is muted"
                          : root.screenShareStarted
                            ? (root.screenShareAudioRequested
                               ? "Screen sharing with device audio connected"
                               : "Screen sharing connected")
                            : root.videoStarted
                              ? "Audio and camera connected"
                              : root.callActive
                                ? "Audio connected"
                                : "Not in a call"
                    color: root.themeManager ? root.themeManager.values["text.secondary"] : "#91a4b5"
                    font.pixelSize: units.gu(1.3 * root.themeTextScale)
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }
    }
    Timer {
        id: callControlsHideTimer
        interval: 5000
        repeat: false
        onTriggered: {
            // Never hide join/accept controls while the user is still
            // preparing to enter a call. Auto-hide starts only after local
            // MatrixRTC membership or active call audio is established.
            if (!root.callControlsMayAutoHide()) {
                root.callControlsVisible = true
                stop()
                return
            }
            if (root.displayModeMenuVisible || root.cameraResolutionMenuVisible ||
                    root.screenShareAudioGainMenuVisible || root.screenShareChoiceVisible) {
                restart()
                return
            }
            root.callControlsVisible = false
        }
    }

    // Dismiss the display menu when the user taps elsewhere. Keep this
    // below the menu itself and propagate the click so underlying call
    // controls remain usable on the same tap.
    MouseArea {
        anchors.fill: parent
        z: 1099
        visible: root.displayModeMenuVisible
        propagateComposedEvents: true
        onClicked: {
            // The Display button sits beneath this outside-tap layer. Let its
            // own MouseArea receive the tap so it can toggle the menu closed;
            // otherwise this handler closes it first and the button reopens it.
            var buttonPoint = displayModeButton.mapFromItem(root, mouse.x, mouse.y)
            if (buttonPoint.x >= 0 && buttonPoint.y >= 0 &&
                    buttonPoint.x < displayModeButton.width &&
                    buttonPoint.y < displayModeButton.height) {
                mouse.accepted = false
                return
            }
            root.displayModeMenuVisible = false
            mouse.accepted = false
        }
    }

    // Display-mode menu: layout selection and local camera preview visibility.
    Rectangle {
        id: displayModeMenu
        z: 1100
        visible: root.displayModeMenuVisible
        width: Math.min(root.width - units.gu(4), units.gu(34))
        height: units.gu(29)
        radius: units.gu(1)
        color: root.themeColor("call.surface_raised", "#172530")
        border.color: root.themeColor("call.border", "#60798C")
        border.width: 1
        x: Math.max(units.gu(2), root.width - width - units.gu(2))
        y: units.gu(9)
        Column {
            id: displayModeColumn
            anchors.fill: parent
            anchors.margins: units.gu(1)
            spacing: units.gu(0.7)
            Text { width: parent.width; text: qsTranslate("CallPage", "Display mode"); color: root.themeColor("text.primary", "white"); font.family: root.themeFontFamily; font.bold: true; font.pixelSize: units.gu(1.7 * root.themeTextScale) }
            Repeater {
                model: [
                    { value: "grid", label: "Grid view", detail: "Show all participants" },
                    { value: "activeSpeaker", label: "Speaker view", detail: "Prioritise the active speaker" },
                    { value: "focus", label: "Focus view", detail: "Show one participant prominently" }
                ]
                delegate: Rectangle {
                    width: displayModeColumn.width
                    height: units.gu(6)
                    radius: units.gu(0.6)
                    color: root.displayMode === modelData.value ? root.themeColor("call.action_joined", "#294C43") : root.themeColor("call.surface_alt", "#263B4A")
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: units.gu(1)
                        spacing: units.gu(0.2)
                        Text { text: modelData.label + (root.displayMode === modelData.value ? "  ✓" : ""); color: root.themeColor("text.primary", "white"); font.family: root.themeFontFamily; font.pixelSize: units.gu(1.4 * root.themeTextScale) }
                        Text { text: modelData.detail; color: root.themeColor("text.secondary", "#B8C8D4"); font.family: root.themeFontFamily; font.pixelSize: units.gu(1.1 * root.themeTextScale) }
                    }
                    MouseArea { anchors.fill: parent; onClicked: { root.displayMode = modelData.value; root.displayModeMenuVisible = false; root.recordRecentSpeakers() } }
                }
            }
            Text {
                width: parent.width
                text: qsTranslate("CallPage", "Your camera appears as a regular tile. Use ↗ on any tile to pop it out.")
                color: root.themeColor("text.secondary", "#B8C8D4")
                font.family: root.themeFontFamily
                font.pixelSize: units.gu(1.2 * root.themeTextScale)
                wrapMode: Text.WordWrap
            }
        }
    }
    Timer {
        interval: 350
        repeat: true
        running: root.callActive && root.displayMode === "activeSpeaker"
        onTriggered: root.recordRecentSpeakers()
    }
    Timer {
        interval: 1000
        repeat: true
        running: root.callActive
        onTriggered: {
            if (root.callStartedAtMs <= 0)
                root.callStartedAtMs = Date.now()
            root.callDurationSeconds = Math.max(0, Math.floor((Date.now() - root.callStartedAtMs) / 1000))
        }
    }

    // Camera resolution picker, populated from the selected camera's
    // native libhybris preview-size enumeration.
    Rectangle {
        id: cameraResolutionMenu
        // Parent the overlay to the controls panel so the trigger and popup
        // share a coordinate space. A negative local y intentionally lets
        // the popup extend above the panel into the call stage.
        parent: callControlsPanel
        z: 1000
        visible: root.cameraResolutionMenuVisible
        width: units.gu(29)
        height: Math.min(root.height * 0.7, units.gu(40))
        radius: units.gu(1)
        color: root.themeManager ? root.themeManager.values["call.surface_raised"] : "#172530"
        border.color: (root.themeManager ? root.themeManager.values["call.border"] : "#60798C")
        border.width: 1
        // Centre the picker over the camera control rather than aligning
        // its left edge with the button. Keep it immediately above the button.
        x: Math.max(0, Math.min(callControlsPanel.width - width,
                                cameraControl.mapToItem(callControlsPanel,
                                    cameraControl.width / 2, 0).x - width / 2))
        y: cameraControl.mapToItem(callControlsPanel, 0, 0).y
           - height - units.gu(0.4)

        Column {
            anchors.fill: parent
            anchors.margins: units.gu(1)
            spacing: units.gu(0.5)

            Text {

                font.family: root.themeFontFamily
                id: cameraResolutionHeading
                width: parent.width
                text: qsTranslate("CallPage", "Available camera resolutions")
                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                font.bold: true
                font.pixelSize: units.gu(1.7 * root.themeTextScale)
            }

            Text {

                font.family: root.themeFontFamily
                width: parent.width
                visible: root.cameraResolutions.length === 0
                text: qsTranslate("CallPage", "No preview sizes reported by this camera.")
                color: root.themeManager ? root.themeManager.values["call.video_text"] : "#D8E7F1"
                wrapMode: Text.WordWrap
                font.pixelSize: units.gu(1.3 * root.themeTextScale)
            }

            ListView {
                id: cameraResolutionList
                width: parent.width
                height: Math.max(0, parent.height -
                                 cameraResolutionHeading.height -
                                 cameraResolutionFooter.height -
                                 units.gu(2))
                clip: true
                model: root.cameraResolutions
                spacing: units.gu(0.4)

                delegate: Rectangle {
                    property var dimensions: modelData.split("x")
                    property int resolutionWidth: parseInt(dimensions[0])
                    property int resolutionHeight: parseInt(dimensions[1])

                    width: cameraResolutionList.width
                    height: units.gu(4.5)
                    radius: units.gu(0.6)
                    color: root.cameraResolutionWidth === resolutionWidth &&
                           root.cameraResolutionHeight === resolutionHeight
                           ? (root.themeManager ? root.themeManager.values["call.action_success"] : "#315D48") : (root.themeManager ? root.themeManager.values["call.surface_alt"] : "#263B4A")

                    Text {

                        font.family: root.themeFontFamily
                        anchors.fill: parent
                        anchors.leftMargin: units.gu(1)
                        verticalAlignment: Text.AlignVCenter
                        text: modelData + "  ·  " +
                              (root.cameraResolutionWidth === resolutionWidth &&
                               root.cameraResolutionHeight === resolutionHeight
                               ? "Selected ✓" : "Select")
                        color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                        font.pixelSize: units.gu(1.35 * root.themeTextScale)
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.selectCameraResolution(
                                       resolutionWidth, resolutionHeight)
                    }
                }
            }

            Text {

                font.family: root.themeFontFamily
                id: cameraResolutionFooter
                width: parent.width
                text: root.videoStarted
                      ? "Selecting a size restarts outgoing video."
                      : "Sizes are specific to this camera."
                color: root.themeManager ? root.themeManager.values["text.secondary"] : "#b8c8d4"
                wrapMode: Text.WordWrap
                font.pixelSize: units.gu(1.15 * root.themeTextScale)
            }
        }
    }
    // Live gain control for audio captured from the device playback monitor.
    Rectangle {
        id: screenShareAudioGainMenu
        parent: callControlsPanel
        z: 1001
        visible: root.screenShareAudioGainMenuVisible &&
                 root.screenShareStarted && root.screenShareAudioRequested
        width: units.gu(29)
        height: units.gu(16)
        radius: units.gu(1)
        color: root.themeColor("call.surface_raised", "#172530")
        border.color: root.themeColor("call.border", "#60798C")
        border.width: 1
        x: Math.max(0, Math.min(callControlsPanel.width - width,
                                screenShareControl.mapToItem(callControlsPanel,
                                    screenShareControl.width / 2, 0).x - width / 2))
        y: screenShareControl.mapToItem(callControlsPanel, 0, 0).y
           - height - units.gu(0.4)

        Column {
            anchors.fill: parent
            anchors.margins: units.gu(1)
            spacing: units.gu(0.8)

            Text {
                width: parent.width
                text: qsTranslate("CallPage", "Shared device audio")
                color: root.themeColor("text.primary", "white")
                font.family: root.themeFontFamily
                font.bold: true
                font.pixelSize: units.gu(1.7 * root.themeTextScale)
            }

            Row {
                width: parent.width
                Text {
                    width: parent.width * 0.65
                    text: qsTranslate("CallPage", "Outgoing level")
                    color: root.themeColor("text.secondary", "#b8c8d4")
                    font.family: root.themeFontFamily
                    font.pixelSize: units.gu(1.35 * root.themeTextScale)
                }
                Text {
                    width: parent.width * 0.35
                    horizontalAlignment: Text.AlignRight
                    text: Math.round(root.screenShareAudioGain * 100) + "%"
                    color: root.themeColor("call.accent", "#B9D8F2")
                    font.family: root.themeFontFamily
                    font.bold: true
                    font.pixelSize: units.gu(1.5 * root.themeTextScale)
                }
            }

            Slider {
                width: parent.width
                minimumValue: 0.0
                maximumValue: 3.0
                stepSize: 0.05
                live: true
                value: root.screenShareAudioGain
                onValueChanged: root.setScreenShareAudioGain(value)
            }

            Row {
                width: parent.width
                Text {
                    width: parent.width / 2
                    text: qsTranslate("CallPage", "0% Muted")
                    color: root.themeColor("text.secondary", "#b8c8d4")
                    font.family: root.themeFontFamily
                    font.pixelSize: units.gu(1.1 * root.themeTextScale)
                }
                Text {
                    width: parent.width / 2
                    text: qsTranslate("CallPage", "300% Boost")
                    horizontalAlignment: Text.AlignRight
                    color: root.themeColor("text.secondary", "#b8c8d4")
                    font.family: root.themeFontFamily
                    font.pixelSize: units.gu(1.1 * root.themeTextScale)
                }
            }

            Text {
                width: parent.width
                text: qsTranslate("CallPage", "0% mutes shared device audio. Boosting can cause clipping when the source is already loud.")
                color: root.themeColor("text.secondary", "#b8c8d4")
                wrapMode: Text.WordWrap
                font.family: root.themeFontFamily
                font.pixelSize: units.gu(1.05 * root.themeTextScale)
            }
        }
    }

    // Ask before starting display capture so device playback is never shared implicitly.
    Item {
        anchors.fill: parent
        visible: root.screenShareChoiceVisible
        z: 2000

        Rectangle {
            anchors.fill: parent
            color: (root.themeManager ? root.themeManager.values["overlay.scrim"] : "#99000000")

            MouseArea {
                anchors.fill: parent
                onClicked: {}
            }
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - units.gu(4), units.gu(42))
            height: choiceColumn.height + units.gu(4)
            radius: units.gu(1)
            color: root.themeManager ? root.themeManager.values["header.background"] : "#1B2935"

            Column {
                id: choiceColumn
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: units.gu(2)
                }
                spacing: units.gu(1.5)

                Text {

                    font.family: root.themeFontFamily
                    width: parent.width
                    text: qsTranslate("CallPage", "Share your screen")
                    color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                    font.pixelSize: units.gu(2.3 * root.themeTextScale)
                    font.bold: true
                    horizontalAlignment: Text.AlignHCenter
                }

                Text {

                    font.family: root.themeFontFamily
                    width: parent.width
                    text: qsTranslate("CallPage", "Would you also like to share audio playing on this device? Your microphone setting is unchanged.")
                    color: root.themeManager ? root.themeManager.values["call.video_text"] : "#D8E7F1"
                    font.pixelSize: units.gu(1.5 * root.themeTextScale)
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                }

                Button {
                    width: parent.width
                    text: qsTranslate("CallPage", "Share screen only")
                    onClicked: root.beginScreenShare(false)
                }

                Button {
                    width: parent.width
                    text: qsTranslate("CallPage", "Share screen + device audio")
                    color: (root.themeManager ? root.themeManager.values["call.action_success"] : "#287A55")
                    onClicked: root.beginScreenShare(true)
                }

                Button {
                    width: parent.width
                    text: qsTranslate("CallPage", "Cancel")
                    onClicked: root.screenShareChoiceVisible = false
                }
            }
        }
    }

}
