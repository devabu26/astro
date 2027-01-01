
import QtQuick 2.7
import Qt.labs.settings 1.0
import Lomiri.Components 1.3
import QtQuick.Layouts 1.3
import QtGraphicalEffects 1.0
import "Animations"
import "Components"

Item {
    id: root

    signal roomInformationRequested()
    signal userProfileRequested(string userId, string displayName, string avatarUrl)
    signal externalLinkRequested(string url)

    // =========================================================
    // Properties
    // =========================================================

    // Boolean state
    property bool creatingRoom: false
    property bool inviteDialogVisible: false
    property bool inviteInProgress: false
    property bool moreMenuVisible: false
    property bool roomsLoading: false
    property bool sortMenuVisible: false
    property bool initialRoomPopulationComplete: false
    property bool directRoomIndexReady: false
    property bool pendingRoomResponseFinished: false
    property bool roomOptionsMenuOpen: false
    readonly property bool christmasThemeActive: themeManager && themeManager.themeId === "christmas"
    readonly property bool desktopBuild:
        typeof astroDesktopBuild !== "undefined" && astroDesktopBuild
    property bool fullscreenLandscapeVideo:
        roomView.fullscreenVideoActive && width > height
    readonly property bool mediaViewerOpen: roomView.imageViewerOpen
    property bool roomAvatarRequestsEnabled: true
    property bool selectedRoomEncrypted: false
    property bool showConversation: false
    property bool showingCreate: false
    property bool showingCreateSpace: false
    property bool wideLayout: width >= units.gu(75)

    // Integer state
    property int notificationRequestSerial: 0
    property int pendingRoomIndex: 0
    property int rtcTimelineEventSerial: 0

    // Real-valued state
    readonly property real maximumSidebarWidthGu: 48
    readonly property real minimumSidebarWidthGu: 22
    readonly property real themeTextScale: themeManager ? themeManager.values["text.body_size"] / 1.8 : 1.0

    // String state
    readonly property string themeFontFamily: themeManager ? themeManager.values["text.font_family"] : "Ubuntu"
    property string inviteRoomId: ""
    property string inviteRoomName: ""
    property string inviteStatus: ""
    property string inviteUserId: ""
    property string pendingNotificationEventId: ""
    property string selectedPreview: "Your Matrix client starts here."
    property string storageResult: ""
    property string selectedRoom: "Welcome to Astro"
    property string selectedRoomAvatarUrl: ""
    property string selectedRoomId: ""
    property string selectedRoomKind: ""

    // Colour values
    readonly property color christmasMenuGold: "#FFD477"
    readonly property color christmasMenuRed: "#A8323C"
    readonly property color christmasMenuRedSelected: "#C94349"
    readonly property color christmasMenuText: "#FFF5E5"

    // Object and collection references
    property var backend
    property var chatPreferences
    property var generalPreferences
    property var mainRoot
    property var mediaPreferences
    property var pendingRoomIds: []
    property var pendingRoomQueue: []
    property var rtcAudioStatesByRoom: ({})
    property var rtcCallStatesByRoom: ({})
    property var rtcMembershipBaselineRooms: ({})
    property var rtcMembershipsByRoom: ({})
    property var rtcTimelineEventsByRoom: ({})
    property var themeManager

    onThemeManagerChanged: {
        console.log("ASTRO_THEME_DIAG: ChatPage themeManager:",
            root.themeManager ? root.themeManager.themeId : "NULL",
            "page:", root.themeManager ? root.themeManager.values["background.page"] : "<no manager>",
            "navigation:", root.themeManager ? root.themeManager.values["navigation.background"] : "<no manager>",
            "header:", root.themeManager ? root.themeManager.values["header.background"] : "<no manager>")
    }

    function recordRtcTimelineEvent(roomId, eventType, body) {
        if (!roomId || !body)
            return
        var updated = ({})
        for (var key in root.rtcTimelineEventsByRoom)
            updated[key] = root.rtcTimelineEventsByRoom[key]
        var events = (updated[roomId] || []).slice(0)
        root.rtcTimelineEventSerial += 1
        events.push({
            eventId: "rtc-local:" + roomId + ":" + root.rtcTimelineEventSerial,
            body: body,
            timestamp: Date.now(),
            type: eventType
        })
        if (events.length > 100)
            events.splice(0, events.length - 100)
        updated[roomId] = events
        root.rtcTimelineEventsByRoom = updated
    }

    function rtcParticipantMap(memberships) {
        var result = ({})
        for (var memberIndex = 0;
             memberIndex < memberships.length;
             memberIndex++) {
            var member = memberships[memberIndex]
            var sender = String(member.sender || "")
            if (sender && !result[sender])
                result[sender] = String(member.display_name || sender)
        }
        return result
    }


    // Keep the room ordering choice across app restarts. Qt.labs.settings
    // stores this in the application's private settings location.
    Settings {
        id: roomNavigationSettings
        category: "RoomNavigation"
        property string sortMode: "name"
        property real sidebarWidthGu: 32
    }

    function setSidebarWidthFromDrag(pixelX) {
        var widthGu = pixelX / units.gu(1)
        roomNavigationSettings.sidebarWidthGu = Math.max(
            minimumSidebarWidthGu,
            Math.min(maximumSidebarWidthGu, widthGu))
    }

    function savedRoomSortMode() {
        var savedMode = roomNavigationSettings.sortMode
        // Older releases called newest-first sorting "Recent"/"Latest".
        if (savedMode === "recent" || savedMode === "latest" ||
            savedMode === "new")
            return "new"
        if (savedMode === "old")
            return "old"
        if (savedMode === "members")
            return "members"
        return "name"
    }

    // Reset QML-persisted preferences when the user clears all local data.
    function resetLocalPreferences() {
        roomNavigationSettings.sortMode = "name"
    }

    // Remove provisional room data when no Matrix session can be restored.
    // This prevents an old account's cached list appearing after a new login.
    function clearRooms() {
        roomPopulationTimer.stop()
        roomLoadingTimeout.stop()
        pendingRoomQueue = []
        pendingRoomIndex = 0
        pendingRoomResponseFinished = false
        pendingRoomIds = []
        initialRoomPopulationComplete = false
        roomModel.clear()
        selectedRoomId = ""
        selectedRoom = "Welcome to Astro"
        selectedPreview = "Your Matrix client starts here."
        selectedRoomAvatarUrl = ""
        selectedRoomKind = ""
        selectedRoomEncrypted = false
        showConversation = false
        stopRoomLoading()
    }

    function rtcParticipantDisplayName(name, identity) {
        var displayName = String(name || "").trim()
        var matrixIdentity = String(identity || "").trim()

        if (displayName && displayName.charAt(0) !== "@")
            return displayName

        var source = displayName.charAt(0) === "@"
                ? displayName : matrixIdentity

        if (source.charAt(0) === "@") {
            var separator = source.indexOf(":")
            var localpart = separator > 1
                    ? source.substring(1, separator)
                    : source.substring(1)

            if (localpart.length > 0) {
                return localpart.charAt(0).toUpperCase() +
                       localpart.substring(1)
            }
        }

        return displayName || matrixIdentity || "Participant"
    }

    // Clear both the visible search field and the room navigator filter.
    // Reset any active input-method pre-edit first so stale composition text
    // cannot keep the displayed query or filtered room list alive.
    function clearChatSearch() {
        Qt.inputMethod.reset()
        chatSearchField.text = ""
        chatSearchField.cursorPosition = 0
        roomNavigator.searchText = ""
        roomNavigator.rebuild()
        chatSearchField.forceActiveFocus()
    }

    // Dismiss the search keyboard without clearing the search.
    function dismissSearchKeyboard() {
        chatSearchField.focus = false
        Qt.inputMethod.hide()
    }

    // =========================================================
    // Room data model
    // =========================================================

    // Background tap target. Kept behind the page controls so
    // room rows, buttons and other interactive elements retain
    // their normal click handling.
    MouseArea {
        anchors.fill: parent
        z: -1

        onClicked: {
            root.dismissSearchKeyboard()
        }
    }

    ListModel {
        id: roomModel
    }


    Timer {
        id: roomPopulationTimer
        interval: 65
        repeat: false
        onTriggered: root.populateRoomBatch()
    }

    // =========================================================
    // Matrix room loading state
    // =========================================================

    // Safety timeout: never leave the startup/loading animation active
    // indefinitely if the Matrix room-sync completion signal is missed.
    Timer {
        id: roomLoadingTimeout
        interval: 40000
        repeat: false

        onTriggered: {
            if (!root.roomsLoading)
                return

            console.warn(
                "ASTRO: Matrix room loading exceeded 40 seconds; hiding loading animation"
            )
            // A timeout is a terminal startup outcome too: do not leave
            // decorative effects disabled forever when the server is offline.
            root.initialRoomPopulationComplete = true
            root.stopRoomLoading()
        }
    }

    function startRoomLoading() {
        // Ignore duplicate start signals for the same sync cycle. The
        // safety deadline must be measured from the first start, not
        // extended every time the backend repeats its notification.
        if (roomsLoading) {
            console.log(
                "ASTRO: Matrix room synchronisation already active; keeping existing timeout"
            )
            return
        }

        roomsLoading = true
        roomLoadingTimeout.restart()

        console.log(
            "ASTRO: Matrix room synchronisation started (40-second maximum)"
        )
    }

    function stopRoomLoading() {
        roomLoadingTimeout.stop()
        roomsLoading = false

        console.log(
            "ASTRO: Matrix room synchronisation finished"
        )
    }

    // =========================================================
    // Room data loading
    // =========================================================


function roomNameForId(id) {
    if (!id)
        return ""

    for (var i = 0; i < roomModel.count; i++) {
        var room = roomModel.get(i)
        if (room.roomId === id)
            return room.name
    }

    return id
}

function roomChildrenForId(id) {
    var children = []
    for (var i = 0; i < roomModel.count; ++i) {
        var room = roomModel.get(i)
        var parents = room.parentSpaceIds || []
        if (typeof parents === "string") {
            try { parents = JSON.parse(parents) } catch (e) { parents = [] }
        }
        if (Array.isArray(parents) && parents.indexOf(id) !== -1) {
            children.push({
                roomId: room.roomId,
                name: room.name,
                kind: room.kind || "room",
                avatarUrl: room.avatarUrl || "",
                avatarMxcUri: room.avatarMxcUri || ""
            })
        }
    }
    children.sort(function(a, b) {
        return String(a.name || "").toLowerCase().localeCompare(
            String(b.name || "").toLowerCase()
        )
    })
    return children
}

function directRoomCandidates() {
    var candidates = []
    for (var i = 0; i < roomModel.count; ++i) {
        var room = roomModel.get(i)
        if (room.kind !== "dm")
            continue
        candidates.push({
            roomId: room.roomId,
            directUserIds: room.directUserIds || []
        })
    }
    return candidates
}

function sharedRoomCandidates() {
    var candidates = []
    for (var i = 0; i < roomModel.count; ++i) {
        var room = roomModel.get(i)
        if (!room.roomId || room.kind === "space")
            continue
        candidates.push({
            roomId: room.roomId,
            name: room.name || room.roomId,
            kind: room.kind || "room"
        })
    }
    return candidates
}

function roomParentForId(id) {
    for (var i = 0; i < roomModel.count; ++i) {
        var room = roomModel.get(i)
        if (room.roomId !== id)
            continue
        var parents = room.parentSpaceIds || []
        if (typeof parents === "string") {
            try { parents = JSON.parse(parents) } catch (e) { parents = [] }
        }
        if (!Array.isArray(parents))
            return null
        for (var p = 0; p < parents.length; ++p) {
            var parentId = String(parents[p] || "")
            if (!parentId)
                continue
            for (var j = 0; j < roomModel.count; ++j) {
                var parent = roomModel.get(j)
                if (parent.roomId === parentId) {
                    return {
                        roomId: parentId,
                        name: parent.name || parentId,
                        avatarUrl: parent.avatarUrl || "",
                        avatarMxcUri: parent.avatarMxcUri || ""
                    }
                }
            }
        }
        return null
    }
    return null
}

function openRoomInformationForId(id) {
    for (var i = 0; i < roomModel.count; ++i) {
        var room = roomModel.get(i)
        if (room.roomId !== id)
            continue
        root.selectedRoomId = room.roomId
        root.selectedRoom = room.name
        root.selectedPreview = room.preview || ""
        root.selectedRoomAvatarUrl = room.avatarUrl || ""
        root.selectedRoomKind = room.kind || "room"
        root.selectedRoomEncrypted = room.isEncrypted === true
        root.roomInformationRequested()
        return true
    }
    return false
}

function roomAvatarForId(id) {
    if (!id)
        return ""

    for (var i = 0; i < roomModel.count; i++) {
        var room = roomModel.get(i)
        if (room.roomId === id)
            return String(room.avatarUrl || "")
    }

    return ""
}

function roomAvatarMxcUriForId(id) {
    if (!id)
        return ""
    for (var i = 0; i < roomModel.count; ++i) {
        var room = roomModel.get(i)
        if (room.roomId === id)
            return String(room.avatarMxcUri || "")
    }
    return ""
}

function roomIsEncrypted(id) {
    if (!id)
        return false

    for (var i = 0; i < roomModel.count; i++) {
        var room = roomModel.get(i)
        if (room.roomId === id)
            return room.isEncrypted === true
    }

    // Fail closed when the room is not in the current room model.
    return false
}

function roomIsDirect(id) {
    if (!id)
        return false

    for (var i = 0; i < roomModel.count; i++) {
        var room = roomModel.get(i)
        if (room.roomId === id)
            return room.kind === "dm"
    }

    return false
}

function roomMemberCount(id) {
    if (!id)
        return 0

    for (var i = 0; i < roomModel.count; i++) {
        var room = roomModel.get(i)
        if (room.roomId === id)
            return Number(room.memberCount || 0)
    }

    return 0
}

function openNotification(roomId, eventId) {
    if (!roomId)
        return

    var found = false

    for (var i = 0; i < roomModel.count; i++) {
        var room = roomModel.get(i)

        if (room.roomId !== roomId)
            continue

        root.selectedRoomId = roomId
        root.selectedRoom = room.name
        root.selectedPreview = room.preview
        root.selectedRoomAvatarUrl = room.avatarUrl || ""
        root.selectedRoomKind = room.kind || "room"
        root.selectedRoomEncrypted = room.isEncrypted === true
        found = true
        break
    }

    // The room may not yet be present in the current room list.
    if (!found) {
        root.selectedRoomId = roomId
        root.selectedRoom = roomId
        root.selectedPreview = ""
        root.selectedRoomAvatarUrl = ""
        root.selectedRoomKind = "room"
        root.selectedRoomEncrypted = false
    }

    root.showConversation = true
    root.pendingNotificationEventId = eventId || ""
    root.notificationRequestSerial++

    // Always retrieve a fresh timeline snapshot. This also recovers
    // when a notification targets the room already displayed but
    // its current timeline is empty or failed to load.
    if (root.backend)
        root.backend.requestRoomTimeline(roomId)
}

function roomDataForModel(room) {
    // String values (keep kind before preview because preview depends on it).
    var roomName = room.name || room.room_id || "Unnamed room"
    var kind = room.kind || "room"
    var preview = room.topic || (
        kind === "space" ? "Matrix Space" :
        kind === "dm" ? qsTranslate("ChatPage", "Direct message") :
        "Matrix room"
    )

    // Numeric values
    var memberCount = Number(room.human_member_count || room.member_count || 0)

    if (kind === "space")
        preview = "Space · " + preview
    else if (kind === "dm")
        preview = memberCount > 2
                ? qsTranslate("ChatPage", "Group direct message · %1 people").arg(memberCount)
                : qsTranslate("ChatPage", "Direct message")

    return {
        name: roomName,
        preview: preview,
        avatar: roomName.length > 0
                ? roomName.charAt(0).toUpperCase() : "#",
        colour: kind === "space" ? (root.themeManager ? root.themeManager.values["chat.room_space"] : "#5265A4") :
                kind === "dm" ? (root.themeManager ? root.themeManager.values["chat.room_direct"] : "#398875") : (root.themeManager ? root.themeManager.values["chat.room_group"] : "#A16B9B"),
        roomId: room.room_id || "",
        avatarMxcUri: room.avatar_url || "",
        kind: kind,
        memberCount: memberCount,
        isEncrypted: room.is_encrypted === true,
        directUserIds: room.direct_user_ids || [],
        unreadCount: Number(room.unread_count || 0),
        mentionCount: Number(room.mention_count || 0),
        parentSpaceIds: JSON.stringify(room.parent_space_ids || []),
        lastActivity: Number(room.last_activity || 0),
        spaceLastActivity: Number(room.space_last_activity || 0)
    }
}

function applyRoomData(room) {
    var values = root.roomDataForModel(room)
    var roomId = values.roomId
    if (!roomId)
        return

    var existingIndex = -1
    for (var i = 0; i < roomModel.count; i++) {
        if (roomModel.get(i).roomId === roomId) {
            existingIndex = i
            break
        }
    }

    if (existingIndex >= 0) {
        // Keep an already downloaded avatar while refreshing room metadata.
        values.avatarUrl = roomModel.get(existingIndex).avatarUrl || ""
        roomModel.set(existingIndex, values)
    } else {
        values.avatarUrl = ""
        roomModel.append(values)
    }

    var mxcUri = room.avatar_url || ""
    if (root.roomAvatarRequestsEnabled &&
        root.backend && mxcUri !== "") {
        root.backend.requestRoomAvatar(roomId, mxcUri)
    }

    if (root.selectedRoomId === roomId) {
        root.selectedRoom = values.name
        root.selectedPreview = values.preview
        root.selectedRoomKind = values.kind
        root.selectedRoomEncrypted = values.isEncrypted
    }
}

function populateRoomBatch() {
    // A provisional snapshot is already local and encrypted by Astro. Apply
    // it in one pass so the complete conversation list can be painted as soon
    // as the cache-loaded signal arrives; do not make users wait through a
    // 65 ms timer for every three cached rooms. Keep paced batches for the
    // authoritative network response so large sync updates do not monopolise
    // the UI thread.
    var batchSize = pendingRoomResponseFinished
            ? 3
            : Math.max(1, pendingRoomQueue.length)
    var processed = 0

    while (pendingRoomIndex < pendingRoomQueue.length &&
           processed < batchSize) {
        var room = pendingRoomQueue[pendingRoomIndex]
        pendingRoomIndex++
        processed++

        if (!room || !room.room_id)
            continue

        root.applyRoomData(room)

        if (pendingRoomResponseFinished &&
            pendingRoomIds.indexOf(room.room_id) < 0) {
            pendingRoomIds.push(room.room_id)
        }
    }

    if (processed > 0)
        roomNavigator.rebuild()

    if (pendingRoomIndex < pendingRoomQueue.length) {
        roomPopulationTimer.start()
        return
    }

    // Cached snapshots are not authoritative for removals. Only the final
    // network snapshot may remove rooms that are no longer joined.
    if (pendingRoomResponseFinished) {
        for (var i = roomModel.count - 1; i >= 0; i--) {
            if (pendingRoomIds.indexOf(roomModel.get(i).roomId) < 0)
                roomModel.remove(i)
        }
        roomNavigator.rebuild()
        root.initialRoomPopulationComplete = true
        root.stopRoomLoading()
    }

    pendingRoomQueue = []
    pendingRoomIndex = 0
    pendingRoomIds = []
    pendingRoomResponseFinished = false
}

function loadRooms(json, finished) {
    try {
        var data = JSON.parse(json)

        if (!data || !Array.isArray(data.rooms)) {
            console.log("ASTRO: Invalid Matrix rooms response")
            if (finished) {
                root.initialRoomPopulationComplete = true
                root.stopRoomLoading()
            }
            return
        }

        if (finished)
            root.initialRoomPopulationComplete = false

        // A fresh snapshot supersedes any older entries not yet applied.
        roomPopulationTimer.stop()
        pendingRoomQueue = data.rooms.slice(0)
        pendingRoomIndex = 0
        pendingRoomResponseFinished = finished === true
        pendingRoomIds = []

        console.log(
            "ASTRO: Queued",
            pendingRoomQueue.length,
            "Matrix rooms and Spaces",
            "finished:", pendingRoomResponseFinished
        )

        // First batch appears immediately; later batches are paced to let
        // the UI render between insertions.
        root.populateRoomBatch()

    } catch (error) {
        console.log("ASTRO: Could not parse Matrix rooms:", error)
        if (finished) {
            root.initialRoomPopulationComplete = true
            root.stopRoomLoading()
        }
    }
}


    // Room avatar updates
    // =========================================================

    function updateRoomAvatar(roomId, dataUrl) {
        if (!roomId || !dataUrl)
            return

        for (var i = 0; i < roomModel.count; i++) {
            if (roomModel.get(i).roomId === roomId) {
                roomModel.setProperty(
                    i,
                    "avatarUrl",
                    dataUrl
                )

                if (root.selectedRoomId === roomId)
                    root.selectedRoomAvatarUrl = dataUrl

                roomNavigator.rebuild()

                return
            }
        }
    }

    // =========================================================
    // Backend room-avatar signals
    // =========================================================

    Connections {
        target: root.backend

        onRoomAvatarRetrieved: {
            root.updateRoomAvatar(roomId, dataUrl)
        }

        onRoomAvatarFailed: {
            console.log(
                "ASTRO: Room avatar retrieval failed:",
                roomId,
                error
            )
        }

        onMatrixLiveTimelineUpdated: {
            try {
                var result = JSON.parse(json)
                var counts = result.unread_counts || []

                console.log(
                    "ASTRO UNREAD DEBUG: Live signal received:",
                    counts.length,
                    "room count updates"
                )

                for (var c = 0; c < counts.length; c++) {
                    var item = counts[c]

                    console.log(
                        "ASTRO UNREAD DEBUG: Live room:",
                        item.room_id,
                        "Unread:", item.unread_count,
                        "Mentions:", item.mention_count
                    )

                    var roomIndex = -1

                    for (var i = 0; i < roomModel.count; i++) {
                        if (roomModel.get(i).roomId === item.room_id) {
                            roomIndex = i
                            break
                        }
                    }

                    if (roomIndex < 0)
                        continue

                    var unread = Number(item.unread_count || 0)
                    var mentions = Number(item.mention_count || 0)

                    roomModel.setProperty(
                        roomIndex, "unreadCount", unread
                    )
                    roomModel.setProperty(
                        roomIndex, "mentionCount", mentions
                    )

                    roomNavigator.updateUnreadCounts(
                        item.room_id, unread, mentions
                    )
                }
            } catch (error) {
                console.log(
                    "ASTRO: Could not update unread counts:",
                    error
                )
            }
        }

                onMatrixRtcMembershipsUpdated: {
            try {
                var result = JSON.parse(json)
                var updates = result.updates || []

                var updatedMemberships = ({})
                var updatedCallStates = ({})

                for (var roomId in root.rtcMembershipsByRoom) {
                    updatedMemberships[roomId] =
                        root.rtcMembershipsByRoom[roomId]
                }

                for (var roomId in root.rtcCallStatesByRoom) {
                    updatedCallStates[roomId] =
                        root.rtcCallStatesByRoom[roomId]
                }

                for (var i = 0; i < updates.length; i++) {
                    var item = updates[i]

                    if (!item.room_id)
                        continue

                    if (Array.isArray(item.memberships)) {
                        var previousMemberships =
                            root.rtcMembershipsByRoom[item.room_id] || []
                        var currentMemberships = item.memberships
                        var baselineEstablished =
                            root.rtcMembershipBaselineRooms[item.room_id] === true

                        if (baselineEstablished) {
                            var previousParticipants =
                                root.rtcParticipantMap(previousMemberships)
                            var currentParticipants =
                                root.rtcParticipantMap(currentMemberships)
                            var previousSenders = Object.keys(previousParticipants)
                            var currentSenders = Object.keys(currentParticipants)

                            if (previousSenders.length === 0 &&
                                    currentSenders.length > 0) {
                                root.recordRtcTimelineEvent(
                                    item.room_id, "started", "Call started"
                                )
                                for (var joinIndex = 0;
                                     joinIndex < currentSenders.length;
                                     joinIndex++) {
                                    var joiningSender = currentSenders[joinIndex]
                                    root.recordRtcTimelineEvent(
                                        item.room_id, "joined",
                                        currentParticipants[joiningSender] + " joined the call"
                                    )
                                }
                            } else if (previousSenders.length > 0 &&
                                       currentSenders.length === 0) {
                                for (var leaveIndex = 0;
                                     leaveIndex < previousSenders.length;
                                     leaveIndex++) {
                                    var leavingSender = previousSenders[leaveIndex]
                                    root.recordRtcTimelineEvent(
                                        item.room_id, "left",
                                        previousParticipants[leavingSender] + " left the call"
                                    )
                                }
                                root.recordRtcTimelineEvent(
                                    item.room_id, "ended", "Call ended"
                                )
                            } else {
                                for (var newIndex = 0;
                                     newIndex < currentSenders.length;
                                     newIndex++) {
                                    var newSender = currentSenders[newIndex]
                                    if (!previousParticipants[newSender]) {
                                        root.recordRtcTimelineEvent(
                                            item.room_id, "joined",
                                            currentParticipants[newSender] + " joined the call"
                                        )
                                    }
                                }
                                for (var oldIndex = 0;
                                     oldIndex < previousSenders.length;
                                     oldIndex++) {
                                    var oldSender = previousSenders[oldIndex]
                                    if (!currentParticipants[oldSender]) {
                                        root.recordRtcTimelineEvent(
                                            item.room_id, "left",
                                            previousParticipants[oldSender] + " left the call"
                                        )
                                    }
                                }
                            }
                        }

                        updatedMemberships[item.room_id] = currentMemberships
                        var baselines = ({})
                        for (var baselineRoom in root.rtcMembershipBaselineRooms)
                            baselines[baselineRoom] = true
                        baselines[item.room_id] = true
                        root.rtcMembershipBaselineRooms = baselines
                    }

                    updatedCallStates[item.room_id] = {
                        slotAvailable: item.slot_available === true,
                        joinedByMe: item.joined_by_me === true
                    }
                }

                if (updates.length > 0) {
                    root.rtcMembershipsByRoom = updatedMemberships
                    root.rtcCallStatesByRoom = updatedCallStates

                    // Incoming-call rings are only actionable while their
                    // caller still has a live MatrixRTC membership.
                    if (root.mainRoot && root.mainRoot.showPendingLiveIncomingCalls)
                        root.mainRoot.showPendingLiveIncomingCalls()

                    console.log(
                        "ASTRO RTC: Updated room call states:",
                        updates.length
                    )
                }
            } catch (error) {
                console.warn(
                    "ASTRO: Could not process MatrixRTC membership updates:",
                    error
                )
            }
        }

        onMatrixRtcAudioEventsUpdated: {
            try {
                var result = JSON.parse(json)
                var events = result.events || []
                var updatedStates = ({})

                for (var roomId in root.rtcAudioStatesByRoom) {
                    var previous = root.rtcAudioStatesByRoom[roomId]
                    updatedStates[roomId] = {
                        active: previous.active === true,
                        reconnecting: previous.reconnecting === true,
                        connectionState: previous.connectionState || "",
                        participants: (previous.participants || []).map(function(participant) {
                            return {
                                identity: participant.identity || "",
                                name: participant.name || "",
                                speaking: participant.speaking === true,
                                audioLevel: Number(participant.audioLevel || 0),
                                hasTrack: participant.hasTrack === true,
                                microphoneAvailable: participant.microphoneAvailable === true,
                                microphoneMuted: participant.microphoneMuted !== false,
                                encryptionStatus: participant.encryptionStatus || ""
                            }
                        }),
                        // E2EE notifications may precede participant-connected.
                        // Keep them separate so they never manufacture a tile.
                        pendingEncryptionStates: (previous.pendingEncryptionStates || []).map(function(entry) {
                            return {
                                identity: entry.identity || "",
                                encryptionStatus: entry.encryptionStatus || ""
                            }
                        }),
                        lastError: previous.lastError || ""
                    }
                }

                for (var i = 0; i < events.length; i++) {
                    var event = events[i]
                    var eventRoomId = event.room_id

                    if (!eventRoomId)
                        continue

                    if (!updatedStates[eventRoomId]) {
                        updatedStates[eventRoomId] = {
                            active: false,
                            reconnecting: false,
                            connectionState: "",
                            participants: [],
                            pendingEncryptionStates: [],
                            lastError: ""
                        }
                    }

                    var state = updatedStates[eventRoomId]
                    var participants = state.participants
                    var participantIndex = -1

                    for (var p = 0; p < participants.length; p++) {
                        if (participants[p].identity === event.identity) {
                            participantIndex = p
                            break
                        }
                    }

                    if (event.type === "participant_connected" ||
                            event.type === "participant_active") {
                        console.info("ASTRO_RTC_JOIN_DIAG: ChatPage participant event begin",
                                     "type:", event.type, "room:", eventRoomId,
                                     "identity:", event.identity,
                                     "existingCount:", participants.length,
                                     "existingIndex:", participantIndex)
                        var pendingEncryptionStatus = ""
                        for (var pendingIndex = 0;
                             pendingIndex < state.pendingEncryptionStates.length;
                             pendingIndex++) {
                            if (state.pendingEncryptionStates[pendingIndex].identity === event.identity) {
                                pendingEncryptionStatus =
                                    state.pendingEncryptionStates[pendingIndex].encryptionStatus
                                state.pendingEncryptionStates.splice(pendingIndex, 1)
                                break
                            }
                        }

                        var participant = {
                            identity: event.identity || "",
                            name: root.rtcParticipantDisplayName(
                                event.name, event.identity
                            ),
                            speaking: event.speaking === true,
                            audioLevel: Number(event.audio_level || 0),
                            hasTrack: participantIndex >= 0 &&
                                      participants[participantIndex].hasTrack === true,
                            microphoneAvailable: participantIndex >= 0 &&
                                      participants[participantIndex].microphoneAvailable === true,
                            microphoneMuted: participantIndex >= 0
                                ? participants[participantIndex].microphoneMuted !== false
                                : true,
                            encryptionStatus: participantIndex >= 0
                                ? (participants[participantIndex].encryptionStatus ||
                                   pendingEncryptionStatus)
                                : pendingEncryptionStatus
                        }

                        if (participantIndex >= 0)
                            participants[participantIndex] = participant
                        else
                            participants.push(participant)

                        console.info("ASTRO_RTC_JOIN_DIAG: ChatPage participant event applied",
                                     "identity:", participant.identity,
                                     "newCount:", participants.length,
                                     "hasTrack:", participant.hasTrack,
                                     "encryptionStatus:", participant.encryptionStatus)

                    } else if (event.type === "participant_disconnected") {
                        if (participantIndex >= 0)
                            participants.splice(participantIndex, 1)

                        // A late E2EE notification must not resurrect a departed
                        // participant if it is followed by a reconnect.
                        for (var staleIndex = state.pendingEncryptionStates.length - 1;
                             staleIndex >= 0; staleIndex--) {
                            if (state.pendingEncryptionStates[staleIndex].identity === event.identity)
                                state.pendingEncryptionStates.splice(staleIndex, 1)
                        }

                    } else if (event.type === "microphone_state_changed") {
                        if (participantIndex >= 0) {
                            participants[participantIndex].microphoneAvailable =
                                event.microphone_available === true
                            participants[participantIndex].microphoneMuted =
                                event.microphone_muted !== false
                        }
                    } else if (event.type === "track_subscribed") {
                        if (participantIndex >= 0) {
                            participants[participantIndex].hasTrack = true
                        } else if (event.identity) {
                            // A track subscription is authoritative evidence of a
                            // participant; apply any E2EE state received beforehand.
                            var trackEncryptionStatus = ""
                            for (var trackPendingIndex = 0;
                                 trackPendingIndex < state.pendingEncryptionStates.length;
                                 trackPendingIndex++) {
                                if (state.pendingEncryptionStates[trackPendingIndex].identity === event.identity) {
                                    trackEncryptionStatus =
                                        state.pendingEncryptionStates[trackPendingIndex].encryptionStatus
                                    state.pendingEncryptionStates.splice(trackPendingIndex, 1)
                                    break
                                }
                            }
                            participants.push({
                                identity: event.identity,
                                name: root.rtcParticipantDisplayName(
                                    event.name, event.identity
                                ),
                                speaking: false,
                                audioLevel: 0,
                                hasTrack: true,
                                microphoneAvailable: false,
                                microphoneMuted: true,
                                encryptionStatus: trackEncryptionStatus
                            })
                        }

                    } else if (event.type === "e2ee_state_changed") {
                        var encryptionStatus = String(event.encryption_state || "")
                        if (participantIndex >= 0) {
                            participants[participantIndex].encryptionStatus =
                                encryptionStatus
                        } else if (event.identity) {
                            // Frame-cryptor state is not proof of room membership.
                            // Cache it briefly until an authoritative participant or
                            // track event arrives; never create a participant tile here.
                            var pendingFound = false
                            for (var e2eeIndex = 0;
                                 e2eeIndex < state.pendingEncryptionStates.length;
                                 e2eeIndex++) {
                                if (state.pendingEncryptionStates[e2eeIndex].identity === event.identity) {
                                    state.pendingEncryptionStates[e2eeIndex].encryptionStatus =
                                        encryptionStatus
                                    pendingFound = true
                                    break
                                }
                            }
                            if (!pendingFound) {
                                state.pendingEncryptionStates.push({
                                    identity: event.identity,
                                    encryptionStatus: encryptionStatus
                                })
                                // Bound this queue in case a peer never joins.
                                if (state.pendingEncryptionStates.length > 32)
                                    state.pendingEncryptionStates.shift()
                            }
                        }

                    } else if (event.type === "track_unsubscribed") {
                        if (participantIndex >= 0) {
                            participants[participantIndex].hasTrack = false
                        }

                    } else if (event.type === "reconnecting") {
                        state.reconnecting = true

                    } else if (event.type === "reconnected") {
                        state.reconnecting = false
                        state.active = true

                    } else if (event.type === "connection_state_changed") {
                        state.connectionState = event.state || ""
                        var connectionState =
                            String(event.state || "").toLowerCase()

                        if (connectionState.indexOf("connected") >= 0) {
                            state.active = true
                            state.reconnecting = false
                        } else if (connectionState.indexOf("disconnected") >= 0) {
                            state.active = false
                            state.reconnecting = false
                        }

                    } else if (event.type === "disconnected") {
                        state.active = false
                        state.reconnecting = false
                        state.connectionState = "Disconnected"
                        state.participants = []
                        state.pendingEncryptionStates = []
                    }
                }

                if (events.length > 0) {
                    console.info("ASTRO_RTC_JOIN_DIAG: ChatPage publishing RTC state",
                                 "eventCount:", events.length,
                                 "roomCount:", Object.keys(updatedStates).length)
                    root.rtcAudioStatesByRoom = updatedStates
                    console.info("ASTRO_RTC_JOIN_DIAG: ChatPage RTC state published")
                }

            } catch (error) {
                console.warn(
                    "ASTRO: Could not process LiveKit audio events:",
                    error
                )
            }
        }

        onMatrixRtcAudioActionFinished: {
            var updatedStates = ({})

            for (var existingRoomId in root.rtcAudioStatesByRoom) {
                var previous = root.rtcAudioStatesByRoom[existingRoomId]
                updatedStates[existingRoomId] = {
                    active: previous.active === true,
                    reconnecting: previous.reconnecting === true,
                    connectionState: previous.connectionState || "",
                    participants: (previous.participants || []).slice(0),
                    pendingEncryptionStates: (previous.pendingEncryptionStates || []).map(function(entry) {
                        return {
                            identity: entry.identity || "",
                            encryptionStatus: entry.encryptionStatus || ""
                        }
                    }),
                    lastError: previous.lastError || ""
                }
            }

            if (!updatedStates[roomId]) {
                updatedStates[roomId] = {
                    active: false,
                    reconnecting: false,
                    connectionState: "",
                    participants: [],
                    pendingEncryptionStates: [],
                    lastError: ""
                }
            }

            updatedStates[roomId].lastError = error || ""
            root.rtcAudioStatesByRoom = updatedStates
        }

    }

    // =========================================================
    // Main application background
    // =========================================================

    Rectangle {
        id: applicationBackground

        anchors.fill: parent
        color: root.themeManager ? root.themeManager.values["background.page"] : "#101820"
        visible: backend.storageReady && !root.showingCreate

        Row {
            anchors.fill: parent
            spacing: 0

            // =================================================
            // Conversations sidebar
            // =================================================

            Rectangle {
                id: sidebar

                width: root.fullscreenLandscapeVideo
                       ? 0
                       : root.wideLayout
                         ? units.gu(root.desktopBuild
                                    ? Math.max(root.minimumSidebarWidthGu,
                                        Math.min(root.maximumSidebarWidthGu,
                                            roomNavigationSettings.sidebarWidthGu))
                                    : 32)
                         : parent.width

                height: parent.height
                color: root.themeManager ? root.themeManager.values["navigation.background"] : "#17232e"

                visible: !root.fullscreenLandscapeVideo &&
                         (root.wideLayout || !root.showConversation)

                Column {
                    anchors.fill: parent
                    spacing: 0

                    // =========================================
                    // Sidebar heading and More menu button
                    // =========================================

                    Item {
                        id: sidebarHeader
                        width: parent.width
                        height: actionsOnSecondLine ? units.gu(13) : units.gu(8)

                        // Distribute the free horizontal space between the
                        // create, sort and overflow controls. On narrow
                        // sidebars the gaps collapse instead of pushing the
                        // controls into the heading.
                        readonly property real actionButtonGap: Math.max(
                            0,
                            Math.min(
                                units.gu(2),
                                (width - units.gu(35)) / 2
                            )
                        )

                        // Use the actual laid-out positions, rather than
                        // estimating the button group width. Move the actions
                        // down as soon as the first button comes within 1gu of
                        // the Conversations title (including a touching edge).
                        readonly property bool actionsOnSecondLine:
                            conversationsTitle.x +
                            conversationsTitle.implicitWidth +
                            units.gu(1) >= createButton.x

                        // Keep the heading and its dropdown above the search/navigation controls.
                        z: 20

                        // Create shortcut sits immediately beside the room sort selector.
                        Rectangle {
                            id: createButton

                            anchors {
                                right: roomSortButton.left
                                rightMargin: parent.actionButtonGap
                                verticalCenter: parent.verticalCenter
                                verticalCenterOffset: parent.actionsOnSecondLine ? units.gu(2.5) : 0
                            }

                            width: units.gu(5)
                            height: units.gu(5)
                            radius: units.gu(1)
                            color: createMouse.pressed
                                   ? (root.themeManager ? root.themeManager.values["chat.menu_hover"] : "#40566A")
                                   : "transparent"

                            Text {
                                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                anchors.centerIn: parent
                                text: "+"
                                color: root.themeManager
                                       ? root.themeManager.values["text.primary"]
                                       : "#FFFFFF"
                                font.pixelSize: units.gu(2.5)
                            }

                            MouseArea {
                                id: createMouse
                                anchors.fill: parent
                                enabled: !root.mainRoot || !root.mainRoot.matrixRestoring
                                onClicked: {
                                    root.sortMenuVisible = false
                                    root.moreMenuVisible = false
                                    root.dismissSearchKeyboard()
                                    root.showingCreate = true
                                }
                            }
                        }

                        // Room ordering selector sits beside the existing overflow menu.
                        Rectangle {
                            id: roomSortButton

                            anchors {
                                right: moreButton.left
                                rightMargin: parent.actionButtonGap
                                verticalCenter: parent.verticalCenter
                                verticalCenterOffset: parent.actionsOnSecondLine ? units.gu(2.5) : 0
                            }

                            width: units.gu(8)
                            height: units.gu(5)
                            radius: units.gu(1)
                            color: root.sortMenuVisible ? (root.themeManager ? root.themeManager.values["chat.menu_hover"] : "#40566A") : "transparent"

                            Text {

                                font.family: root.themeFontFamily
                                anchors.centerIn: parent
                                text: roomNavigator.sortMode === "new" ? "New ▾" :
                                      roomNavigator.sortMode === "old" ? "Old ▾" :
                                      roomNavigator.sortMode === "members" ? "Members ▾" : "A–Z ▾"
                                color: (root.themeManager ? root.themeManager.values["chat.menu_muted"] : "#B4C4D1")
                                font.pixelSize: units.gu(1.35 * root.themeTextScale)
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    root.moreMenuVisible = false
                                    root.sortMenuVisible = !root.sortMenuVisible
                                }
                            }
                        }

                        Rectangle {
                            id: roomSortMenu

                            anchors {
                                top: parent.bottom
                                right: parent.right
                            }

                            width: units.gu(19)
                            height: units.gu(18)
                            radius: units.gu(1)
                            color: root.themeManager ? root.themeManager.values["background.surface_raised"] : (root.themeManager ? root.themeManager.values["chat.menu_background"] : "#263744")
                            border.color: (root.themeManager ? root.themeManager.values["chat.menu_border"] : "#526575")
                            border.width: units.dp(1)
                            visible: root.sortMenuVisible
                            z: 30

                            Column {
                                anchors.fill: parent
                                anchors.margins: units.gu(0.5)
                                spacing: units.gu(0.5)

                                Repeater {
                                    model: [
                                        { label: "A–Z", value: "name" },
                                        { label: "New", value: "new" },
                                        { label: "Old", value: "old" },
                                        { label: "Most members", value: "members" }
                                    ]

                                    delegate: Rectangle {
                                        width: parent.width
                                        height: units.gu(4)
                                        radius: units.gu(0.5)
                                        color: roomNavigator.sortMode === modelData.value
                                               ? (root.themeManager ? root.themeManager.values["chat.menu_hover"] : "#40566A") : (root.themeManager ? root.themeManager.values["chat.menu_separator"] : "#344B5C")

                                        Text {

                                            font.family: root.themeFontFamily
                                            anchors {
                                                left: parent.left
                                                leftMargin: units.gu(1.5)
                                                verticalCenter: parent.verticalCenter
                                            }
                                            text: modelData.label
                                            color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                            font.pixelSize: units.gu(1.5 * root.themeTextScale)
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            onClicked: {
                                                // Update both the live view and
                                                // the persisted preference.
                                                roomNavigator.sortMode = modelData.value
                                                roomNavigationSettings.sortMode = modelData.value
                                                root.sortMenuVisible = false
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Text {
                            id: conversationsTitle

                            font.family: root.themeFontFamily
                            anchors {
                                left: parent.left
                                leftMargin: units.gu(2)
                                verticalCenter: parent.verticalCenter
                                verticalCenterOffset: parent.actionsOnSecondLine ? -units.gu(2.5) : 0
                            }

                            text: qsTranslate("ChatPage", "CONVERSATIONS")
                            color: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"
                            font.pixelSize: units.gu(1.5 * root.themeTextScale)
                            font.bold: true
                        }

                        Rectangle {
                            id: moreButton

                            anchors {
                                right: parent.right
                                rightMargin: units.gu(1)
                                verticalCenter: parent.verticalCenter
                                verticalCenterOffset: parent.actionsOnSecondLine ? units.gu(2.5) : 0
                            }

                            width: units.gu(5)
                            height: units.gu(5)

                            radius: units.gu(1)

                            color: root.moreMenuVisible
                                   ? (root.themeManager ? root.themeManager.values["chat.menu_hover"] : "#40566A")
                                   : "transparent"

                            Text {

                                font.family: root.themeFontFamily
                                anchors.centerIn: parent

                                text: "⋯"
                                color: (root.themeManager ? root.themeManager.values["chat.menu_muted"] : "#B4C4D1")

                                font.pixelSize: units.gu(3 * root.themeTextScale)
                            }

                            MouseArea {
                                anchors.fill: parent

                                onClicked: {
                                    root.sortMenuVisible = false
                                    root.moreMenuVisible =
                                        !root.moreMenuVisible
                                }
                            }
                        }
                    }

                    // =========================================
                    // Matrix synchronisation status bar
                    // =========================================

                    Item {
                        id: matrixLoadingBar

                        width: parent.width
                        height: root.roomsLoading
                               ? units.gu(8)
                               : 0

                        visible: root.roomsLoading
                        clip: true

                        Text {

                            font.family: root.themeFontFamily
                            anchors {
                                left: parent.left
                                leftMargin: units.gu(7)
                                verticalCenter: parent.verticalCenter
                            }

                            text: qsTranslate("ChatPage", "Synchronising Matrix...")
                            color: (root.themeManager ? root.themeManager.values["chat.menu_muted"] : "#B4C4D1")
                            font.pixelSize: units.gu(1.6 * root.themeTextScale)
                        }
                    }

                    // =========================================
                    // Search and segmented navigation
                    // =========================================

                    Item {
                        id: chatNavigationControls

                        width: parent.width
                        height: units.gu(15)
                        z: 10

                        Column {
                            anchors {
                                fill: parent
                                leftMargin: units.gu(1)
                                rightMargin: units.gu(1)
                                topMargin: units.gu(0.5)
                            }

                            spacing: units.gu(0.6)

                            // ---------------------------------
                            // Search field
                            // ---------------------------------

                            Row {
                                width: parent.width
                                height: units.gu(5)

                                Rectangle {
                                    width: parent.width
                                    height: parent.height

                                    radius: units.gu(1)
                                    color: root.christmasThemeActive ? root.christmasMenuRed : (root.themeManager ? root.themeManager.values["background.surface_raised"] : (root.themeManager ? root.themeManager.values["chat.menu_background"] : "#263744"))
                                    border.color: root.christmasThemeActive ? root.christmasMenuGold : "transparent"
                                    border.width: root.christmasThemeActive ? units.dp(1.2) : 0

                                    TextInput {
                                        id: chatSearchField

                                        anchors {
                                            fill: parent
                                            leftMargin: units.gu(1)
                                            rightMargin: chatSearchField.displayText.length > 0
                                                         ? units.gu(5)
                                                         : units.gu(1)
                                        }

                                        color: root.christmasThemeActive ? root.christmasMenuText : (root.themeManager ? root.themeManager.values["text.primary"] : "white")
                                        selectionColor: root.themeManager ? root.themeManager.values["components.selection"] : "#477FA0"
                                        selectedTextColor: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                        font.family: root.themeFontFamily
                                        font.pixelSize: units.gu(1.6 * root.themeTextScale)
                                        verticalAlignment: TextInput.AlignVCenter
                                        clip: true

                                        // displayText includes uncommitted input-method
                                        // composition (preeditText), unlike text. Using it
                                        // keeps filtering and the placeholder in sync with
                                        // every visible character typed on the device.
                                        onDisplayTextChanged: {
                                            roomNavigator.searchText = displayText
                                        }

                                        Text {
                                            anchors.fill: parent
                                            text: qsTranslate("ChatPage", "Search rooms, people or Spaces")
                                            color: root.christmasThemeActive ? "#E9C9A0" : (root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5")
                                            font.family: root.themeFontFamily
                                            font.pixelSize: units.gu(1.6 * root.themeTextScale)
                                            verticalAlignment: Text.AlignVCenter
                                            visible: chatSearchField.displayText.length === 0
                                            enabled: false
                                        }
                                    }

                                    // The clear affordance is part of the search field:
                                    // it has no separate background, border or button surface.
                                    Item {
                                        width: units.gu(4.5)
                                        anchors {
                                            right: parent.right
                                            top: parent.top
                                            bottom: parent.bottom
                                        }

                                        opacity: chatSearchField.displayText.length > 0 ? 1 : 0
                                        enabled: chatSearchField.displayText.length > 0

                                        Behavior on opacity {
                                            NumberAnimation {
                                                duration: 160
                                                easing.type: Easing.OutCubic
                                            }
                                        }

                                        Text {
                                            anchors.centerIn: parent
                                            text: "×"
                                            color: root.christmasThemeActive ? root.christmasMenuText : (root.themeManager ? root.themeManager.values["chat.menu_muted"] : "#B4C4D1")
                                            font.family: root.themeFontFamily
                                            font.pixelSize: units.gu(3 * root.themeTextScale)
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            enabled: parent.enabled
                                            onClicked: {
                                                root.clearChatSearch()
                                            }
                                        }
                                    }
                                }
                            }

                            // ---------------------------------
                            // Segmented navigation background
                            // ---------------------------------

                            Rectangle {
                                id: navigationSegmentBackground

                                width: parent.width
                                height: units.gu(8)

                                radius: units.gu(1.5)
                                color: root.christmasThemeActive ? root.christmasMenuRed : (root.themeManager ? root.themeManager.values["background.surface_raised"] : (root.themeManager ? root.themeManager.values["chat.menu_background"] : "#263744"))
                                border.color: root.christmasThemeActive ? root.christmasMenuGold : "transparent"
                                border.width: root.christmasThemeActive ? units.dp(1.2) : 0

                                Row {
                                    anchors {
                                        fill: parent
                                        margins: units.gu(0.4)
                                    }

                                    spacing: units.gu(0.25)

                                    Repeater {
                                        model: [
                                            {
                                                label: qsTranslate("ChatPage", "All"),
                                                value: "all",
                                                icon: "view-list-symbolic"
                                            },
                                            {
                                                label: qsTranslate("ChatPage", "Spaces"),
                                                value: "spaces",
                                                icon: "view-grid-symbolic"
                                            },
                                            {
                                                label: qsTranslate("ChatPage", "Direct"),
                                                value: "direct",
                                                icon: "contact"
                                            },
                                            {
                                                label: qsTranslate("ChatPage", "Rooms"),
                                                value: "rooms",
                                                icon: "tag"
                                            }
                                        ]

                                        delegate: Rectangle {
                                            width: (
                                                parent.width -
                                                units.gu(0.75)
                                            ) / 4

                                            height: parent.height

                                            radius: units.gu(1.1)

                                            color: root.christmasThemeActive
                                                   ? (roomNavigator.filterMode === modelData.value ? root.christmasMenuRedSelected : root.christmasMenuRed)
                                                   : (roomNavigator.filterMode === modelData.value
                                                      ? (root.themeManager ? root.themeManager.values["chat.menu_hover"] : "#40566A")
                                                      : "transparent")
                                            border.color: root.christmasThemeActive ? root.christmasMenuGold : "transparent"
                                            border.width: root.christmasThemeActive ? units.dp(0.8) : 0

                                            Column {
                                                anchors.centerIn: parent

                                                spacing: units.gu(0.35)

                                                Icon {
                                                    anchors.horizontalCenter:
                                                        parent.horizontalCenter

                                                    name: modelData.icon

                                                    width: units.gu(2.4)
                                                    height: units.gu(2.4)

                                                    color:
                                                        roomNavigator.filterMode ===
                                                        modelData.value
                                                        ? (root.christmasThemeActive ? root.christmasMenuText : (root.themeManager ? root.themeManager.values["text.primary"] : "#17232E"))
                                                        : (root.christmasThemeActive ? root.christmasMenuText : (root.themeManager ? root.themeManager.values["text.secondary"] : "#AABAC7"))
                                                }

                                                Text {

                                                    font.family: root.themeFontFamily
                                                    anchors.horizontalCenter:
                                                        parent.horizontalCenter

                                                    text: modelData.label

                                                    color:
                                                        roomNavigator.filterMode ===
                                                        modelData.value
                                                        ? (root.christmasThemeActive ? root.christmasMenuText : (root.themeManager ? root.themeManager.values["text.primary"] : "#17232E"))
                                                        : (root.christmasThemeActive ? root.christmasMenuText : (root.themeManager ? root.themeManager.values["text.secondary"] : "#AABAC7"))

                                                    font.pixelSize:
                                                        units.gu(1.25)

                                                    font.bold:
                                                        roomNavigator.filterMode ===
                                                        modelData.value
                                                }
                                            }

                                            MouseArea {
                                                anchors.fill: parent

                                                onClicked: {
                                                    root.moreMenuVisible = false

                                                    roomNavigator.filterMode =
                                                        modelData.value
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Christmas baubles hang beneath the All / Spaces /
                            // Direct / Rooms filters. This is purely decorative
                            // and only appears while the Christmas theme is active.
                            Item {
                                id: christmasBaubles
                                width: parent.width
                                height: root.themeManager &&
                                        root.themeManager.themeId === "christmas"
                                        ? units.gu(5.2) : 0
                                visible: height > 0
                                clip: false

                                Repeater {
                                    // Two baubles in each colour, alternating
                                    // red, gold and green across the garland.
                                    model: [
                                        { colour: "#E85D62", highlight: "#FFD0C6" },
                                        { colour: "#F0C56B", highlight: "#FFF2C5" },
                                        { colour: "#4D9A62", highlight: "#BCE8B7" },
                                        { colour: "#E85D62", highlight: "#FFD0C6" },
                                        { colour: "#F0C56B", highlight: "#FFF2C5" },
                                        { colour: "#4D9A62", highlight: "#BCE8B7" }
                                    ]

                                    delegate: Item {
                                        id: baubleSwing
                                        width: christmasBaubles.width / 6
                                        height: christmasBaubles.height
                                        x: index * width
                                        y: -units.dp(2)

                                        // Pivot at the hanging point so the
                                        // bauble gently sways like a real ornament.
                                        transform: Rotation {
                                            id: baubleSwingRotation
                                            origin.x: baubleSwing.width / 2
                                            origin.y: 0
                                            angle: 0
                                        }

                                        SequentialAnimation {
                                            running: Qt.application.state === Qt.ApplicationActive &&
                                                     christmasBaubles.visible
                                            loops: Animation.Infinite
                                            NumberAnimation {
                                                target: baubleSwingRotation
                                                property: "angle"
                                                from: -1.5
                                                to: 1.5
                                                duration: 4200 + index * 260
                                                easing.type: Easing.InOutSine
                                            }
                                            NumberAnimation {
                                                target: baubleSwingRotation
                                                property: "angle"
                                                from: 1.5
                                                to: -1.5
                                                duration: 4200 + index * 260
                                                easing.type: Easing.InOutSine
                                            }
                                        }

                                        Rectangle {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            y: 0
                                            width: units.dp(1)
                                            height: units.gu(1.25)
                                            color: "#A88A50"
                                        }

                                        Rectangle {
                                            id: baubleCap
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            y: units.gu(1.15)
                                            width: units.gu(1.05)
                                            height: units.gu(0.45)
                                            radius: units.gu(0.12)
                                            color: "#D8B66D"
                                            border.color: "#F1D99B"
                                            border.width: units.dp(0.5)
                                        }

                                        Rectangle {
                                            id: bauble
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            y: units.gu(1.35)
                                            width: units.gu(2.15)
                                            height: units.gu(2.15)
                                            radius: width / 2
                                            // The Glow effect renders this item as its source.
                                            // Hide the standalone copy to avoid a second,
                                            // slightly offset bauble being drawn.
                                            visible: false
                                            border.color: modelData.highlight
                                            border.width: units.dp(0.7)
                                            gradient: Gradient {
                                                GradientStop { position: 0.0; color: modelData.highlight }
                                                GradientStop { position: 0.34; color: modelData.colour }
                                                GradientStop { position: 1.0; color: Qt.darker(modelData.colour, 1.8) }
                                            }

                                            Rectangle {
                                                x: width * 0.22
                                                y: height * 0.17
                                                width: bauble.width * 0.22
                                                height: bauble.height * 0.22
                                                radius: width / 2
                                                color: "#BFFFFFFF"
                                            }
                                        }

                                        // Give the glow its own larger bounds so the
                                        // light can bloom beyond the bauble's silhouette.
                                        Glow {
                                            id: baubleGlow
                                            anchors.fill: bauble
                                            z: -1
                                            source: bauble
                                            radius: 18
                                            samples: 33
                                            spread: 0.38
                                            transparentBorder: true
                                            // Every bauble, including both repeats of
                                            // each colour, gets its own matching glow.
                                            color: modelData.colour
                                            opacity: 0.78

                                            SequentialAnimation on opacity {
                                                running: Qt.application.state === Qt.ApplicationActive &&
                                                     christmasBaubles.visible
                                                loops: Animation.Infinite
                                                NumberAnimation {
                                                    to: 0.98
                                                    duration: 1900 + index * 170
                                                    easing.type: Easing.InOutSine
                                                }
                                                NumberAnimation {
                                                    to: 0.62
                                                    duration: 1900 + index * 170
                                                    easing.type: Easing.InOutSine
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // =====================================
                        // More submenu
                        // =====================================

                        Rectangle {
                            id: chatMoreMenu

                            anchors {
                                // chatNavigationControls starts immediately below
                                // sidebarHeader. Anchor to its top so this menu
                                // opens directly beneath the header actions,
                                // beside the room sort dropdown.
                                top: parent.top
                                right: parent.right
                                rightMargin: units.gu(1)
                            }

                            width: units.gu(23)
                            height: units.gu(11)

                            radius: units.gu(1)
                            color: root.themeManager ? root.themeManager.values["background.surface_raised"] : (root.themeManager ? root.themeManager.values["chat.menu_background"] : "#263744")

                            border.color: (root.themeManager ? root.themeManager.values["chat.menu_border"] : "#526575")
                            border.width: units.dp(1)

                            visible: root.moreMenuVisible
                            z: 20

                            Column {
                                anchors.fill: parent
                                anchors.margins: units.gu(0.5)

                                spacing: units.gu(0.5)

                                Rectangle {
                                    width: parent.width
                                    height: units.gu(4.5)

                                    radius: units.gu(0.5)
                                    color: (root.themeManager ? root.themeManager.values["chat.menu_separator"] : "#344B5C")

                                    Text {

                                        font.family: root.themeFontFamily
                                        anchors.centerIn: parent

                                        text: qsTranslate("ChatPage", "Expand all Spaces")
                                        color: root.themeManager ? root.themeManager.values["text.primary"] : "white"

                                        font.pixelSize: units.gu(1.5 * root.themeTextScale)
                                    }

                                    MouseArea {
                                        anchors.fill: parent

                                        onClicked: {
                                            roomNavigator.expandAllSpaces()
                                            root.moreMenuVisible = false
                                        }
                                    }
                                }

                                Rectangle {
                                    width: parent.width
                                    height: units.gu(4.5)

                                    radius: units.gu(0.5)
                                    color: (root.themeManager ? root.themeManager.values["chat.menu_separator"] : "#344B5C")

                                    Text {

                                        font.family: root.themeFontFamily
                                        anchors.centerIn: parent

                                        text: qsTranslate("ChatPage", "Collapse all Spaces")
                                        color: root.themeManager ? root.themeManager.values["text.primary"] : "white"

                                        font.pixelSize: units.gu(1.5 * root.themeTextScale)
                                    }

                                    MouseArea {
                                        anchors.fill: parent

                                        onClicked: {
                                            roomNavigator.collapseAllSpaces()
                                            root.moreMenuVisible = false
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // =========================================
                    // Matrix room navigation
                    // =========================================

                    // Dismiss a room's options menu when the user taps
                    // anywhere outside the menu in the chat page. The
                    // navigator remains above this layer and owns its menu.
                    MouseArea {
                        anchors.fill: parent
                        z: 0
                        visible: root.roomOptionsMenuOpen
                        onClicked: {
                            roomNavigator.closeEntryMenu()
                            root.roomOptionsMenuOpen = false
                        }
                    }

                    RoomNavigator {
                        id: roomNavigator
                        themeManager: root.themeManager
                        backend: root.backend
                        onHasOpenEntryMenuChanged:
                            root.roomOptionsMenuOpen = hasOpenEntryMenu

                        width: parent.width

                        height: parent.height -
                                units.gu(31) -
                                (sidebarHeader.height - units.gu(8)) -
                                (root.roomsLoading
                                 ? units.gu(8)
                                 : 0)

                        roomsModel: roomModel
                        selectedRoom: root.selectedRoom
                        sortMode: root.savedRoomSortMode()
                        rtcMembershipsByRoom: root.rtcMembershipsByRoom
                        rtcCallStatesByRoom: root.rtcCallStatesByRoom

                        onRoomInviteRequested: {
                            root.inviteRoomId = roomId
                            root.inviteRoomName = name
                            root.inviteUserId = ""
                            root.inviteStatus = ""
                            root.inviteInProgress = false
                            root.inviteDialogVisible = true
                        }

                        onRoomInformationRequested: {
                            if (root.mainRoot && root.mainRoot.matrixRestoring)
                                return

                            root.dismissSearchKeyboard()
                            root.selectedRoomId = roomId
                            root.selectedRoom = name
                            root.selectedPreview = preview
                            root.selectedRoomAvatarUrl = ""
                            root.selectedRoomKind = "room"
                            root.selectedRoomEncrypted = false

                            for (var i = 0; i < roomModel.count; i++) {
                                var room = roomModel.get(i)
                                if (room.roomId === roomId) {
                                    root.selectedRoomAvatarUrl = room.avatarUrl || ""
                                    root.selectedRoomKind = room.kind || "room"
                                    root.selectedRoomEncrypted = room.isEncrypted === true
                                    break
                                }
                            }

                            root.roomInformationRequested()
                        }

                        onRoomSelected: {
                            if (root.mainRoot && root.mainRoot.matrixRestoring)
                                return

                            root.dismissSearchKeyboard()

                            root.selectedRoomId = roomId
                            root.selectedRoom = name
                            root.selectedPreview = preview
                            root.selectedRoomAvatarUrl = ""
                            root.selectedRoomKind = "room"

                            for (var i = 0; i < roomModel.count; i++) {
                                if (roomModel.get(i).roomId === roomId) {
                                    root.selectedRoomAvatarUrl =
                                        roomModel.get(i).avatarUrl
                                    root.selectedRoomKind =
                                        roomModel.get(i).kind || "room"
                                    root.selectedRoomEncrypted =
                                        roomModel.get(i).isEncrypted === true
                                    break
                                }
                            }

                            root.showConversation = true

                            if (root.backend && roomId !== "") {
                                console.log(
                                    "ASTRO: Requesting timeline for",
                                    roomId
                                )

                                root.backend.requestRoomTimeline(roomId)
                            }
                        }
                    }

                    // =========================================
                    // Sidebar settings button
                    // =========================================

                    Rectangle {
                        width: parent.width
                        height: units.gu(8)

                        color: root.themeManager ? root.themeManager.values["header.background"] : "#1B2935"

                        Rectangle {
                            id: sidebarSettingsSurface

                            anchors {
                                fill: parent
                                margins: units.gu(1)
                            }

                            radius: units.gu(1.2)
                            color: settingsMouseArea.pressed || settingsMouseArea.containsMouse
                                   ? (root.themeManager ? root.themeManager.values["background.surface_raised"] : "#223342")
                                   : (root.themeManager ? root.themeManager.values["background.surface"] : "#17232E")
                            border.width: units.dp(1)
                            border.color: settingsMouseArea.containsMouse
                                          ? (root.themeManager ? root.themeManager.values["components.accent"] : "#A78BFA")
                                          : (root.themeManager ? root.themeManager.values["navigation.border"] : "#34495A")
                            opacity: !root.mainRoot || !root.mainRoot.matrixRestoring ? 1 : 0.55

                            Behavior on color {
                                ColorAnimation { duration: 130 }
                            }

                            Behavior on border.color {
                                ColorAnimation { duration: 130 }
                            }

                            Row {
                                anchors.centerIn: parent
                                spacing: units.gu(1.2)

                                Text {
                                    text: "⚙"
                                    color: root.themeManager ? root.themeManager.values["components.accent"] : "#A78BFA"
                                    font.family: root.themeFontFamily
                                    font.pixelSize: units.gu(2.4)
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Text {
                                    text: qsTranslate("ChatPage", "Settings")
                                    color: root.themeManager ? root.themeManager.values["text.primary"] : "#FFFFFF"
                                    font.family: root.themeFontFamily
                                    font.pixelSize: units.gu(1.7 * root.themeTextScale)
                                    font.weight: Font.Medium
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            MouseArea {
                                id: settingsMouseArea
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: !root.mainRoot || !root.mainRoot.matrixRestoring

                                onClicked: {
                                    if (root.mainRoot && root.mainRoot.openSettingsPage)
                                        root.mainRoot.openSettingsPage()
                                }
                            }
                        }
                    }
                }
            }

            // Resizable divider is desktop-only so Ubuntu Touch keeps
            // its established fixed-width wide layout.
            Item {
                id: sidebarResizeHandle
                width: root.desktopBuild && root.wideLayout &&
                       !root.fullscreenLandscapeVideo ? units.gu(1.2) : 0
                height: parent.height
                visible: width > 0
                z: 5

                Rectangle {
                    anchors.centerIn: parent
                    width: units.gu(0.25)
                    height: parent.height
                    color: resizeMouseArea.containsMouse || resizeMouseArea.pressed
                           ? (root.themeManager ? root.themeManager.values["components.accent"] : "#A78BFA")
                           : (root.themeManager && root.themeManager.values &&
                              root.themeManager.values["navigation.border"]
                              ? root.themeManager.values["navigation.border"]
                              : (root.themeManager && root.themeManager.values &&
                                 root.themeManager.values["navigation.separator"]
                                 ? root.themeManager.values["navigation.separator"] : "#405363"))
                    opacity: resizeMouseArea.containsMouse || resizeMouseArea.pressed ? 0.95 : 0.55
                    radius: width / 2
                }

                MouseArea {
                    id: resizeMouseArea
                    anchors.fill: parent
                    anchors.leftMargin: -units.gu(1)
                    anchors.rightMargin: -units.gu(1)
                    hoverEnabled: true
                    cursorShape: Qt.SplitHCursor

                    onPositionChanged: {
                        if (pressed) {
                            var point = mapToItem(root, mouse.x, mouse.y)
                            root.setSidebarWidthFromDrag(point.x)
                        }
                    }
                }
            }

            // =================================================
            // Conversation view
            // =================================================

            RoomView {
                id: roomView

                width: root.fullscreenLandscapeVideo
                       ? parent.width
                       : root.wideLayout
                         ? parent.width - sidebar.width - sidebarResizeHandle.width
                         : parent.width

                height: parent.height

                visible: root.wideLayout ||
                         root.showConversation

                backend: root.backend
                themeManager: root.themeManager
                mediaPreferences: root.mediaPreferences
                onExternalLinkRequested: root.externalLinkRequested(url)
                chatPreferences: root.chatPreferences
                generalPreferences: root.generalPreferences
                roomId: root.selectedRoomId
                conversationActive: root.showConversation
                roomName: root.selectedRoom
                avatarUrl: root.selectedRoomAvatarUrl
                isEncrypted: root.selectedRoomEncrypted
                rtcMemberships:
                    root.rtcMembershipsByRoom[root.selectedRoomId] || []
                rtcTimelineEvents:
                    root.rtcTimelineEventsByRoom[root.selectedRoomId] || []
                rtcCallState:
                    root.rtcCallStatesByRoom[root.selectedRoomId] || ({})
                rtcAudioState:
                    root.rtcAudioStatesByRoom[root.selectedRoomId] || ({})

                avatarFallbackColour: {
                       for (var i = 0; i < roomModel.count; i++) {
                            var room = roomModel.get(i)
                            if (room.roomId === root.selectedRoomId)
                                return room.colour || (root.themeManager ? root.themeManager.values["chat.room_group"] : "#A16B9B")
                            }
                            return (root.themeManager ? root.themeManager.values["chat.room_group"] : "#A16B9B")
                    }

                wideLayout: root.wideLayout
                targetEventId: root.pendingNotificationEventId
                targetRequestSerial: root.notificationRequestSerial

                onBackRequested: {
                    roomView.collapseRtcParticipants()
                    roomView.releaseTimelineForNavigation()
                    root.showConversation = false
                }

                onRoomLeft: {
                    root.selectedRoomId = ""
                    root.selectedRoom = "Welcome to Astro"
                    root.selectedPreview = ""
                    root.selectedRoomAvatarUrl = ""
                    root.selectedRoomKind = ""
                    root.selectedRoomEncrypted = false
                    root.showConversation = false
                    if (root.backend)
                        root.backend.refreshMatrixRooms()
                }

                onRoomInformationRequested: root.roomInformationRequested()
                onUserProfileRequested: root.userProfileRequested(userId, displayName, avatarUrl)

                onCallRequested: {
                    if (!root.mainRoot || root.mainRoot.matrixRestoring)
                        return

                    root.mainRoot.openCallPage(roomId, roomName, false)
                }

                onJoinCallRequested: {
                    if (!root.mainRoot || root.mainRoot.matrixRestoring)
                        return

                    root.mainRoot.openCallPage(roomId, roomName, true)
                }
            }
        }
    }

    CreatePage {
        id: createPage
        anchors.fill: parent
        z: 1000
        visible: root.showingCreate
        enabled: !root.mainRoot || !root.mainRoot.matrixRestoring
        backend: root.backend
        themeManager: root.themeManager

        onBackRequested: root.showingCreate = false
        onCreateSpaceRequested: {
            root.showingCreate = false
            root.creatingRoom = false
            root.showingCreateSpace = true
        }
        onCreateRoomRequested: {
            root.showingCreate = false
            root.creatingRoom = true
            root.showingCreateSpace = true
        }

        onChatCreated: {
            root.showingCreate = false
            root.selectedRoomId = roomId
            root.selectedRoom = userId
            root.selectedPreview = ""
            root.selectedRoomAvatarUrl = ""
            root.selectedRoomKind = "direct"
            root.selectedRoomEncrypted = createPage.encrypted
            root.showConversation = true
            if (root.backend)
                root.backend.refreshMatrixRooms()
        }
    }

    CreateSpacePage {
        id: createSpacePage
        anchors.fill: parent
        z: 1001
        visible: root.showingCreateSpace
        isRoom: root.creatingRoom
        backend: root.backend
        themeManager: root.themeManager

        availableSpaces: {
            var spaces = []
            for (var i = 0; i < roomModel.count; ++i) {
                var room = roomModel.get(i)
                if (room.kind === "space" && room.roomId)
                    spaces.push({ roomId: room.roomId, name: room.name })
            }
            return spaces
        }

        onBackRequested: {
            root.showingCreateSpace = false
            root.creatingRoom = false
        }

        onSpaceCreated: {
            root.showingCreateSpace = false
            root.creatingRoom = false
            root.backend.refreshMatrixRooms()
        }

        onRoomCreated: {
            root.showingCreateSpace = false
            root.creatingRoom = false
            root.backend.refreshMatrixRooms()
        }
    }

    Rectangle {
        id: inviteDialogBackdrop
        anchors.fill: parent
        z: 2000
        visible: root.inviteDialogVisible
        color: "#99000000"
        MouseArea { anchors.fill: parent; onClicked: {} }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - units.gu(4), units.gu(42))
            height: inviteDialogColumn.implicitHeight + units.gu(4)
            radius: units.gu(2)
            color: root.themeManager ? root.themeManager.values["background.surface_raised"] : "#263744"
            border.color: root.themeManager ? root.themeManager.values["chat.menu_border"] : "#526575"
            border.width: units.dp(1)

            Column {
                id: inviteDialogColumn
                anchors.fill: parent
                anchors.margins: units.gu(2)
                spacing: units.gu(1.4)

                Text {
                    text: qsTranslate("ChatPage", "Invite to ") + root.inviteRoomName
                    color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                    font.family: root.themeManager ? root.themeManager.values["text.heading_font_family"] : "Ubuntu"
                    font.pixelSize: units.gu(2.1)
                    font.bold: true
                    width: parent.width
                    wrapMode: Text.Wrap
                }
                Text {
                    text: qsTranslate("ChatPage", "Enter a Matrix username (for example, @alice:matrix.org).")
                    color: root.themeManager ? root.themeManager.values["text.secondary"] : "#B4C4D1"
                    font.pixelSize: units.gu(1.5)
                    width: parent.width
                    wrapMode: Text.Wrap
                }
                Rectangle {
                    width: parent.width
                    height: units.gu(5)
                    radius: units.gu(0.8)
                    color: root.themeManager ? root.themeManager.values["background.surface"] : "#1B2935"
                    border.color: root.themeManager ? root.themeManager.values["chat.menu_border"] : "#526575"
                    TextInput {
                        id: inviteUserField
                        anchors.fill: parent
                        anchors.margins: units.gu(1)
                        verticalAlignment: TextInput.AlignVCenter
                        color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                        selectionColor: root.themeManager ? root.themeManager.values["components.selection"] : "#477FA0"
                        font.pixelSize: units.gu(1.7)
                        text: root.inviteUserId
                        onTextChanged: root.inviteUserId = text
                    }
                }
                Rectangle {
                    width: parent.width
                    height: units.gu(5)
                    radius: units.gu(1)
                    color: root.themeManager ? root.themeManager.values["components.accent"] : "#477FA0"
                    opacity: root.inviteUserId.trim().length > 0 && !root.inviteInProgress ? 1 : 0.55
                    Text { anchors.centerIn: parent; text: root.inviteInProgress ? qsTranslate("ChatPage", "Inviting…") : qsTranslate("ChatPage", "Invite"); color: "white"; font.pixelSize: units.gu(1.7); font.bold: true }
                    MouseArea {
                        anchors.fill: parent
                        enabled: root.inviteUserId.trim().length > 0 && !root.inviteInProgress
                        onClicked: {
                            if (!root.backend) { root.inviteStatus = qsTranslate("ChatPage", "Matrix is not available."); return }
                            root.inviteInProgress = true
                            root.inviteStatus = ""
                            root.backend.inviteUserToRoom(root.inviteRoomId, root.inviteUserId.trim())
                        }
                    }
                }
                Rectangle {
                    width: parent.width
                    height: units.gu(4.5)
                    radius: units.gu(1)
                    color: root.themeManager ? root.themeManager.values["chat.menu_separator"] : "#344B5C"
                    Text { anchors.centerIn: parent; text: qsTranslate("ChatPage", "Copy invite link"); color: root.themeManager ? root.themeManager.values["text.primary"] : "white"; font.pixelSize: units.gu(1.55) }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            var link = "https://matrix.to/#/" + encodeURIComponent(root.inviteRoomId)
                            if (root.backend && root.backend.copyTextToClipboard(link))
                                root.inviteStatus = qsTranslate("ChatPage", "Room link copied. People may still need an invitation or permission to join.")
                            else
                                root.inviteStatus = qsTranslate("ChatPage", "Could not copy the room link.")
                        }
                    }
                }
                Text {
                    width: parent.width
                    visible: root.inviteStatus !== ""
                    text: root.inviteStatus
                    color: root.inviteStatus.indexOf("Could not") === 0 ? "#E58B8B" : (root.themeManager ? root.themeManager.values["text.secondary"] : "#B4C4D1")
                    font.pixelSize: units.gu(1.35)
                    wrapMode: Text.Wrap
                }
                Rectangle {
                    width: parent.width
                    height: units.gu(4)
                    radius: units.gu(1)
                    color: "transparent"
                    Text { anchors.centerIn: parent; text: qsTranslate("ChatPage", "Close"); color: root.themeManager ? root.themeManager.values["text.secondary"] : "#B4C4D1"; font.pixelSize: units.gu(1.5) }
                    MouseArea { anchors.fill: parent; onClicked: root.inviteDialogVisible = false }
                }
            }
        }
    }

    Connections {
        target: root.backend
        onMatrixRoomInviteFinished: {
            if (roomId !== root.inviteRoomId)
                return
            root.inviteInProgress = false
            root.inviteStatus = error === "" ? qsTranslate("ChatPage", "Invitation sent to %1").arg(userId) : error
            if (error === "" && root.backend)
                root.backend.refreshMatrixRooms()
        }
    }

    // =========================================================
    // Floating Matrix loading animation
    // =========================================================

    MatrixLoadingAnimation {
        id: matrixLoadingAnimation
        themeManager: root.themeManager

        anchors.fill: parent

        // The page is hidden while Settings or the call page is open.
        // Treat that as an interruption so the animation cannot keep running
        // against a hidden/zero-sized ChatPage and reappear at its origin.
        active: root.roomsLoading &&
                 root.visible &&
                 Qt.application.state === Qt.ApplicationActive

        targetX: units.gu(4)
        targetY: units.gu(12)
    }
}