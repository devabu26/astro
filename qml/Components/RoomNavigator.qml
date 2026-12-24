
import QtQuick 2.7
import QtQuick.Controls 2.3 as QQC2
import Lomiri.Components 1.3
import QtGraphicalEffects 1.0

Item {
    id: root

    // Boolean state
    readonly property bool desktopBuild:
        typeof astroDesktopBuild !== "undefined" && astroDesktopBuild
    readonly property bool hasOpenEntryMenu: openEntryMenuIndex >= 0

    // Integer state
    property int navigationRebuildGeneration: 0
    property int openEntryMenuIndex: -1

    // Real-valued state
    property real openEntryMenuY: 0
    readonly property real themeTextScale: themeManager ? themeManager.values["text.body_size"] / 1.8 : 1.0

    // String state
    readonly property string avatarRadiusMode: themeManager ? themeManager.values["avatars.radius"] : "circle"
    property string filterMode: "all"
    property string openEntryMenuName: ""
    property string openEntryMenuRoomId: ""
    property string searchText: ""
    property string selectedRoom: ""
    property string sortMode: "name"
    readonly property string themeFontFamily: themeManager ? themeManager.values["text.font_family"] : "Ubuntu"
    readonly property string themeHeadingFontFamily: themeManager ? themeManager.values["text.heading_font_family"] : themeFontFamily

    // Object and collection references
    property var backend
    property var expandedSpaceIds: []
    property var roomMuteStates: ({})
    property var roomsModel
    property var rtcCallStatesByRoom: ({})
    property var rtcMembershipsByRoom: ({})
    property var themeManager

    onThemeManagerChanged: {
        console.log("ASTRO_THEME_DIAG: RoomNavigator themeManager:",
            root.themeManager ? root.themeManager.themeId : "NULL",
            "navigation:", root.themeManager ? root.themeManager.values["navigation.background"] : "<no manager>")
    }

    function avatarRadius(size) {
        if (root.avatarRadiusMode === "square") return 0
        if (root.avatarRadiusMode === "rounded") return units.gu(1.2)
        return size / 2
    }

    // One room-options menu may be open at a time. Keeping its delegate
    // index here lets a transparent outside-click target dismiss it without
    // each delegate maintaining an independent popup state.
    function closeEntryMenu() {
        root.openEntryMenuIndex = -1
        root.openEntryMenuRoomId = ""
        root.openEntryMenuName = ""
    }
    function isRoomMuted(roomId) {
        var id = String(roomId || "")
        if (Object.prototype.hasOwnProperty.call(root.roomMuteStates, id))
            return root.roomMuteStates[id] === true
        return root.backend ? root.backend.roomNotificationsMuted(id) : false
    }
    function setRoomMutedLocally(roomId, muted) {
        var states = Object.assign({}, root.roomMuteStates)
        states[String(roomId)] = muted === true
        root.roomMuteStates = states
    }

    signal roomSelected(string roomId, string name, string preview)
    signal roomInformationRequested(string roomId, string name, string preview)
    signal roomInviteRequested(string roomId, string name)

    ListModel {
        id: navigationModel
    }

    // Build the next visible row set off-screen, then reconcile it with the
    // live model. This keeps delegates for unchanged rooms alive while a
    // Space is expanded or collapsed.
    ListModel {
        id: navigationBuildModel
    }

    // =========================================================
    // Search
    // =========================================================

    function roomMatchesSearch(room) {
        var query = root.searchText.toLowerCase().trim()

        if (query === "")
            return true

        var name = String(room.name || "").toLowerCase()
        var topic = String(room.topic || "").toLowerCase()
        var preview = String(room.preview || "").toLowerCase()
        var roomId = String(room.roomId || "").toLowerCase()

        return name.indexOf(query) !== -1 ||
               preview.indexOf(query) !== -1 ||
               roomId.indexOf(query) !== -1
    }

    // =========================================================
    // Space relationship helpers
    // =========================================================

    function parentIdsFor(room) {
        var parents = room.parentSpaceIds || []

        if (typeof parents === "string") {
            try {
                parents = JSON.parse(parents)
            } catch (error) {
                console.log(
                    "ASTRO: Invalid parent Space JSON:",
                    error
                )
                return []
            }
        }

        return parents || []
    }

    function hasParent(room, parentId) {
        var parents = parentIdsFor(room)

        for (var i = 0; i < parents.length; i++) {
            if (String(parents[i]) === String(parentId))
                return true
        }

        return false
    }

    // A room is in an ongoing call while at least one unexpired
    // MatrixRTC membership is present in its current state snapshot.
    function roomHasOngoingCall(roomId) {
        var memberships = root.rtcMembershipsByRoom[String(roomId)] || []
        // The local joined state is authoritative for our own call
        // presence. Membership snapshots can briefly lag behind it,
        // especially while a parent Space is collapsed.
        return roomCallJoinedByMe(roomId) ||
               (Array.isArray(memberships) && memberships.length > 0)
    }

    // True only when the logged-in Matrix user has joined this room's call.
    function roomCallJoinedByMe(roomId) {
        var state = root.rtcCallStatesByRoom[String(roomId)] || ({})
        return state.joinedByMe === true
    }

    // A Space inherits the joined-by-me state from any descendant room.
    function spaceHasCallJoinedByMe(spaceId, ancestors) {
        var visited = ancestors ? ancestors.slice() : []
        var id = String(spaceId)

        if (visited.indexOf(id) !== -1 || !root.roomsModel)
            return false

        visited.push(id)

        for (var i = 0; i < root.roomsModel.count; i++) {
            var child = root.roomsModel.get(i)

            if (!hasParent(child, id))
                continue

            if (child.kind === "space") {
                if (spaceHasCallJoinedByMe(child.roomId, visited))
                    return true
            } else if (child.kind === "room" || child.kind === "dm") {
                if (roomCallJoinedByMe(child.roomId))
                    return true
            }
        }

        return false
    }

    // A Space shows the same indicator when any descendant room,
    // including rooms nested in child Spaces, has an active call.
    function spaceHasOngoingCall(spaceId, ancestors) {
        var visited = ancestors ? ancestors.slice() : []
        var id = String(spaceId)

        if (visited.indexOf(id) !== -1 || !root.roomsModel)
            return false

        visited.push(id)

        for (var i = 0; i < root.roomsModel.count; i++) {
            var child = root.roomsModel.get(i)

            if (!hasParent(child, id))
                continue

            if (child.kind === "space") {
                if (spaceHasOngoingCall(child.roomId, visited))
                    return true
            } else if (child.kind === "room" || child.kind === "dm") {
                if (roomHasOngoingCall(child.roomId))
                    return true
            }
        }

        return false
    }

    function hasJoinedParent(room) {
        if (!root.roomsModel)
            return false

        var parents = parentIdsFor(room)

        for (var p = 0; p < parents.length; p++) {
            for (var i = 0; i < root.roomsModel.count; i++) {
                var candidate = root.roomsModel.get(i)

                if (candidate.kind === "space" &&
                    String(candidate.roomId) === String(parents[p])) {
                    return true
                }
            }
        }

        return false
    }

    function isExpanded(spaceId) {
        return expandedSpaceIds.indexOf(spaceId) !== -1
    }

    // A Space usually has no message timeline of its own, so its
    // latest_event_timestamp can be empty even while its child rooms are
    // active. For ordering, derive a Space's activity from the newest
    // descendant room (including rooms nested in child Spaces).
    function latestActivityForSpace(spaceId, ancestors) {
        var visited = ancestors ? ancestors.slice() : []

        if (visited.indexOf(String(spaceId)) !== -1)
            return 0

        visited.push(String(spaceId))

        var latest = 0

        if (!root.roomsModel)
            return latest

        for (var i = 0; i < root.roomsModel.count; i++) {
            var child = root.roomsModel.get(i)

            if (!hasParent(child, spaceId))
                continue

            if (child.kind === "space") {
                latest = Math.max(
                    latest,
                    latestActivityForSpace(child.roomId, visited)
                )
            } else {
                latest = Math.max(
                    latest,
                    Number(child.lastActivity || 0)
                )
            }
        }

        return latest
    }

    function activityForRoom(room) {
        if (room.kind === "space") {
            // Prefer the timestamp computed by Matrix SpaceService from
            // every descendant room. Fall back to the local graph walk for
            // spaces the SDK graph has not indexed yet.
            var aggregate = Number(room.spaceLastActivity || 0)
            if (aggregate > 0)
                return aggregate

            return latestActivityForSpace(room.roomId, [])
        }

        return Number(room.lastActivity || 0)
    }

    // Return room-model indexes in the selected order. Recent uses the
    // Matrix SDK's latest-event timestamp; Spaces inherit the newest
    // activity timestamp of any descendant room.
    function sortedRoomIndexes(kind) {
        var indexes = []

        if (!root.roomsModel)
            return indexes

        for (var i = 0; i < root.roomsModel.count; i++) {
            var room = root.roomsModel.get(i)

            if (!kind || room.kind === kind)
                indexes.push(i)
        }

        indexes.sort(function(leftIndex, rightIndex) {
            var left = root.roomsModel.get(leftIndex)
            var right = root.roomsModel.get(rightIndex)
            var leftName = String(left.name || "").toLowerCase()
            var rightName = String(right.name || "").toLowerCase()

            if (root.sortMode === "new" ||
                root.sortMode === "latest" ||
                root.sortMode === "recent" ||
                root.sortMode === "old") {
                var leftTime = activityForRoom(left)
                var rightTime = activityForRoom(right)

                if (leftTime !== rightTime) {
                    return root.sortMode === "old"
                            ? leftTime - rightTime
                            : rightTime - leftTime
                }
            } else if (root.sortMode === "members") {
                var leftMembers = Number(left.memberCount || 0)
                var rightMembers = Number(right.memberCount || 0)

                if (leftMembers !== rightMembers)
                    return rightMembers - leftMembers
            }

            if (leftName < rightName)
                return -1
            if (leftName > rightName)
                return 1

            return String(left.roomId || "").localeCompare(
                String(right.roomId || "")
            )
        })

        return indexes
    }

    function findNavigationRow(roomId, rowType) {
        for (var i = 0; i < navigationModel.count; i++) {
            var row = navigationModel.get(i)

            if (
                String(row.roomId || "") === String(roomId) &&
                row.rowType === rowType
            ) {
                return i
            }
        }

        return -1
    }

    function toggleSpace(spaceId) {
        var updated = expandedSpaceIds.slice()
        var index = updated.indexOf(spaceId)

        if (index === -1)
            updated.push(spaceId)
        else
            updated.splice(index, 1)

        expandedSpaceIds = updated
        rebuild()
    }

    function expandAllSpaces() {
        var updated = []

        if (root.roomsModel) {
            for (var i = 0; i < root.roomsModel.count; i++) {
                var room = root.roomsModel.get(i)

                if (room.kind === "space")
                    updated.push(room.roomId)
            }
        }

        expandedSpaceIds = updated
        rebuild()
    }

    function collapseAllSpaces() {
        expandedSpaceIds = []
        rebuild()
    }

    // =========================================================
    // Navigation model helpers
    // =========================================================

    function appendSection(title) {
        navigationBuildModel.append({
            rowType: "section",
            name: title
        })
    }

    function appendRoom(index, depth, rowType) {
        var room = root.roomsModel.get(index)

        navigationBuildModel.append({
            rowType: rowType,
            roomIndex: index,
            roomId: room.roomId,
            name: room.name,
            preview: room.preview,
            avatar: room.avatar,
            avatarUrl: room.avatarUrl,
            colour: room.colour,
            kind: room.kind,
            unreadCount: Number(room.unreadCount || 0),
            mentionCount: Number(room.mentionCount || 0),
            lastActivity: Number(room.lastActivity || 0),
            memberCount: Number(room.memberCount || 0),
            depth: depth,
            expanded: false
        })
    }

    function updateUnreadCounts(roomId, unreadCount, mentionCount) {
        for (var i = 0; i < navigationModel.count; i++) {
            var entry = navigationModel.get(i)

            if (entry.roomId === roomId && entry.rowType !== "space") {
                navigationModel.setProperty(
                    i, "unreadCount", unreadCount
                )
                navigationModel.setProperty(
                    i, "mentionCount", mentionCount
                )
            }
        }

        refreshSpaceUnreadCounts()
    }

    // =========================================================
    // Cumulative Space unread counts
    // =========================================================

    // Calculate unread totals recursively for a Space.
    // Each descendant room is counted only once per Space.

    function collectSpaceUnreadCounts(spaceId, ancestors, countedRooms) {
        if (ancestors.indexOf(spaceId) !== -1)
            return { unreadCount: 0, mentionCount: 0 }

        var nextAncestors = ancestors.slice()
        nextAncestors.push(spaceId)

        var totals = {
            unreadCount: 0,
            mentionCount: 0
        }

        for (var i = 0; i < root.roomsModel.count; i++) {
            var child = root.roomsModel.get(i)

            if (!hasParent(child, spaceId))
                continue

            if (child.kind === "space") {
                var nested = collectSpaceUnreadCounts(
                    child.roomId,
                    nextAncestors,
                    countedRooms
                )

                totals.unreadCount += nested.unreadCount
                totals.mentionCount += nested.mentionCount

            } else if (child.kind === "room") {
                if (countedRooms.indexOf(child.roomId) !== -1)
                    continue

                countedRooms.push(child.roomId)

                totals.unreadCount += Number(child.unreadCount || 0)
                totals.mentionCount += Number(child.mentionCount || 0)
            }
        }

        return totals
    }

    function spaceUnreadCounts(spaceId) {
        return collectSpaceUnreadCounts(spaceId, [], [])
    }

    function refreshSpaceUnreadCounts() {
        for (var i = 0; i < navigationModel.count; i++) {
            var entry = navigationModel.get(i)

            if (entry.rowType !== "space")
                continue

            var totals = spaceUnreadCounts(entry.roomId)

            navigationModel.setProperty(
                i, "unreadCount", totals.unreadCount
            )

            navigationModel.setProperty(
                i, "mentionCount", totals.mentionCount
            )
        }
    }

    // =========================================================
    // Append Space
    // =========================================================

    function appendSpace(index, depth, ancestors) {
        var space = root.roomsModel.get(index)
        var spaceId = space.roomId

        // Prevent infinite recursion if the Space graph contains
        // a cyclic relationship.

        if (ancestors.indexOf(spaceId) !== -1) {
            console.log(
                "ASTRO: Ignoring cyclic Space relationship:",
                space.name,
                spaceId
            )
            return
        }

        var expanded = isExpanded(spaceId)
        var unreadTotals = spaceUnreadCounts(spaceId)

        navigationBuildModel.append({
            rowType: "space",
            roomIndex: index,
            roomId: spaceId,
            name: space.name,
            preview: space.preview,
            avatar: space.avatar,
            avatarUrl: space.avatarUrl,
            colour: space.colour,
            kind: "space",
            unreadCount: unreadTotals.unreadCount,
            mentionCount: unreadTotals.mentionCount,
            depth: depth,
            expanded: expanded
        })

        if (!expanded)
            return

        var nextAncestors = ancestors.slice()
        nextAncestors.push(spaceId)

        // Add child Spaces and ordinary rooms.

        var childIndexes = sortedRoomIndexes()

        for (var childPosition = 0; childPosition < childIndexes.length; childPosition++) {
            var childIndex = childIndexes[childPosition]
            var child = root.roomsModel.get(childIndex)

            if (!hasParent(child, spaceId))
                continue

            if (child.kind === "space") {
                appendSpace(childIndex, depth + 1, nextAncestors)
            } else if (child.kind === "room") {
                appendRoom(childIndex, depth + 1, "room")
            }
        }
    }

    // =========================================================
    // Rebuild navigation
    // =========================================================

    function captureNavigationAnchor() {
        var anchor = {
            roomId: "",
            rowType: "",
            name: "",
            offset: 0,
            contentY: roomList.contentY
        }

        // Find the first visible conversation row rather than a section
        // heading, which may shift as spaces expand or collapse.
        for (var y = 2; y < roomList.height; y += 6) {
            var index = roomList.indexAt(2, y)
            if (index < 0 || index >= navigationModel.count)
                continue

            var row = navigationModel.get(index)
            if (!row || row.rowType === "section")
                continue

            var item = roomList.itemAt(2, y)
            if (!item)
                continue

            anchor.roomId = String(row.roomId || "")
            anchor.rowType = String(row.rowType || "")
            anchor.name = String(row.name || "")
            anchor.offset = item.y - roomList.contentY
            return anchor
        }

        return anchor
    }

    function restoreNavigationAnchor(anchor, generation) {
        if (!anchor || generation !== navigationRebuildGeneration)
            return

        var targetIndex = -1

        if (anchor.roomId !== "" && anchor.rowType !== "")
            targetIndex = findNavigationRow(anchor.roomId, anchor.rowType)

        // If the anchored child disappeared because its Space was
        // collapsed, keep the nearest visible parent Space in view.
        if (targetIndex < 0 && anchor.roomId !== "" && root.roomsModel) {
            for (var i = 0; i < root.roomsModel.count; ++i) {
                var room = root.roomsModel.get(i)
                if (String(room.roomId || "") !== anchor.roomId)
                    continue

                var parents = parentIdsFor(room)
                for (var p = 0; p < parents.length; ++p) {
                    targetIndex = findNavigationRow(String(parents[p]), "space")
                    if (targetIndex >= 0)
                        break
                }
                break
            }
        }

        if (targetIndex >= 0) {
            roomList.positionViewAtIndex(targetIndex, ListView.Beginning)
            Qt.callLater(function() {
                if (generation !== navigationRebuildGeneration)
                    return
                var targetItem = roomList.itemAt(2, 2)
                if (!targetItem)
                    return
                roomList.contentY = Math.max(
                    0,
                    Math.min(
                        roomList.contentY - anchor.offset,
                        Math.max(0, roomList.contentHeight - roomList.height)
                    )
                )
            })
        } else {
            // If the original item was removed for reasons other than
            // collapsing a parent, retain the old absolute position,
            // clamped to the rebuilt list's current bounds.
            roomList.contentY = Math.max(
                0,
                Math.min(
                    anchor.contentY,
                    Math.max(0, roomList.contentHeight - roomList.height)
                )
            )
        }
    }

    function navigationRowKey(row) {
        if (row.rowType === "section")
            return "section:" + String(row.name || "")
        return String(row.rowType || "") + ":" + String(row.roomId || "")
    }

    function reconcileNavigationModel() {
        var targetCount = navigationBuildModel.count

        // Keep the existing row/delegate whenever its identity is unchanged.
        // Move rows into their new sorted positions and update only changed
        // roles; insert/remove only the rows whose visibility actually changed.
        for (var targetIndex = 0; targetIndex < targetCount; ++targetIndex) {
            var targetRow = navigationBuildModel.get(targetIndex)
            var targetKey = navigationRowKey(targetRow)
            var existingIndex = -1

            for (var searchIndex = targetIndex;
                 searchIndex < navigationModel.count; ++searchIndex) {
                if (navigationRowKey(navigationModel.get(searchIndex)) === targetKey) {
                    existingIndex = searchIndex
                    break
                }
            }

            if (existingIndex >= 0) {
                if (existingIndex !== targetIndex)
                    navigationModel.move(existingIndex, targetIndex, 1)
                var currentRow = navigationModel.get(targetIndex)
                var roleNames = Object.keys(targetRow)
                for (var roleIndex = 0; roleIndex < roleNames.length; ++roleIndex) {
                    var roleName = roleNames[roleIndex]
                    if (currentRow[roleName] !== targetRow[roleName])
                        navigationModel.setProperty(targetIndex, roleName, targetRow[roleName])
                }
            } else {
                navigationModel.insert(targetIndex, targetRow)
            }
        }

        while (navigationModel.count > targetCount)
            navigationModel.remove(navigationModel.count - 1)
    }

    function rebuildModel() {
        buildNavigationModel()
        reconcileNavigationModel()
    }

    function rebuild() {
        ++navigationRebuildGeneration
        rebuildModel()
        // Do not force contentY or call positionViewAtIndex here. ListView
        // maintains the viewport around surviving delegates; forcing a
        // delayed anchor against a transient contentHeight caused large jumps.
    }

    function buildNavigationModel() {
        navigationBuildModel.clear()

        if (!root.roomsModel)
            return

        var i
        var room

        // -----------------------------------------------------
        // Search results
        //
        // Search is deliberately independent of the selected
        // filter, so a search can find rooms inside collapsed
        // Spaces and direct messages.
        // -----------------------------------------------------

        if (root.searchText.trim() !== "") {
            appendSection("SEARCH RESULTS")

            var resultCount = 0

            var searchIndexes = sortedRoomIndexes()

            for (var searchPosition = 0; searchPosition < searchIndexes.length; searchPosition++) {
                i = searchIndexes[searchPosition]
                room = root.roomsModel.get(i)

                if (!roomMatchesSearch(room))
                    continue

                appendRoom(
                    i,
                    0,
                    room.kind === "dm" ? "dm" : "room"
                )

                resultCount++
            }

            if (resultCount === 0)
                appendSection("NO MATCHING CONVERSATIONS")

            return
        }

        // -----------------------------------------------------
        // Count available entries
        // -----------------------------------------------------

        var spaceCount = 0
        var standaloneCount = 0
        var dmCount = 0
        var allRoomCount = 0

        for (i = 0; i < root.roomsModel.count; i++) {
            room = root.roomsModel.get(i)

            if (room.kind === "space" && !hasJoinedParent(room))
                spaceCount++

            if (room.kind === "room") {
                allRoomCount++

                if (!hasJoinedParent(room))
                    standaloneCount++
            }

            if (room.kind === "dm")
                dmCount++
        }

        // -----------------------------------------------------
        // Spaces filter
        // -----------------------------------------------------

        if (root.filterMode === "spaces") {
            appendSection("SPACES")

            if (spaceCount === 0) {
                appendSection("NO JOINED SPACES")
                return
            }

            var spaceIndexes = sortedRoomIndexes("space")
            for (var spacePosition = 0; spacePosition < spaceIndexes.length; spacePosition++) {
                i = spaceIndexes[spacePosition]
                room = root.roomsModel.get(i)
                if (!hasJoinedParent(room))
                    appendSpace(i, 0, [])
            }

            return
        }

        // -----------------------------------------------------
        // Direct messages filter
        // -----------------------------------------------------

        if (root.filterMode === "direct") {
            appendSection("DIRECT MESSAGES")

            if (dmCount === 0) {
                appendSection("NO DIRECT MESSAGES")
                return
            }

            var directIndexes = sortedRoomIndexes("dm")
            for (var directPosition = 0; directPosition < directIndexes.length; directPosition++) {
                i = directIndexes[directPosition]
                appendRoom(i, 0, "dm")
            }

            return
        }

        // -----------------------------------------------------
        // Ordinary rooms filter
        //
        // Include rooms nested inside Spaces as well as
        // standalone rooms. They are displayed as a flat list.
        // -----------------------------------------------------

        if (root.filterMode === "rooms") {
            appendSection("ROOMS")

            if (allRoomCount === 0) {
                appendSection("NO ROOMS")
                return
            }

            var roomIndexes = sortedRoomIndexes("room")
            for (var roomPosition = 0; roomPosition < roomIndexes.length; roomPosition++) {
                i = roomIndexes[roomPosition]
                appendRoom(i, 0, "room")
            }

            return
        }

        // -----------------------------------------------------
        // All conversations
        //
        // Preserve the original hierarchical navigation.
        // -----------------------------------------------------

        if (spaceCount > 0) {
            appendSection("SPACES")

            var topSpaceIndexes = sortedRoomIndexes("space")
            for (var topSpacePosition = 0; topSpacePosition < topSpaceIndexes.length; topSpacePosition++) {
                i = topSpaceIndexes[topSpacePosition]
                room = root.roomsModel.get(i)
                if (!hasJoinedParent(room))
                    appendSpace(i, 0, [])
            }
        }

        if (standaloneCount > 0) {
            appendSection("ROOMS")

            var standaloneIndexes = sortedRoomIndexes("room")
            for (var standalonePosition = 0; standalonePosition < standaloneIndexes.length; standalonePosition++) {
                i = standaloneIndexes[standalonePosition]
                room = root.roomsModel.get(i)
                if (!hasJoinedParent(room))
                    appendRoom(i, 0, "room")
            }
        }

        if (dmCount > 0) {
            appendSection("DIRECT MESSAGES")

            var allDirectIndexes = sortedRoomIndexes("dm")
            for (var allDirectPosition = 0; allDirectPosition < allDirectIndexes.length; allDirectPosition++) {
                i = allDirectIndexes[allDirectPosition]
                appendRoom(i, 0, "dm")
            }
        }
    }

    onRoomsModelChanged: rebuild()
    onFilterModeChanged: rebuild()
    onSortModeChanged: rebuild()
    onSearchTextChanged: rebuild()

    Component.onCompleted: rebuild()

    // =========================================================
    // Navigation list
    // =========================================================

    ListView {
        id: roomList

        anchors.fill: parent
        model: navigationModel
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        onMovementStarted: root.closeEntryMenu()
        maximumFlickVelocity: 2500
        flickDeceleration: 1500

        QQC2.ScrollBar.vertical: QQC2.ScrollBar {
            id: roomListScrollBar
            policy: root.desktopBuild
                    ? QQC2.ScrollBar.AlwaysOn
                    : QQC2.ScrollBar.AlwaysOff
            interactive: true
            width: units.dp(10)
            z: 20

            background: Rectangle {
                implicitWidth: units.dp(10)
                radius: width / 2
                color: root.themeManager
                       ? root.themeManager.values["scrollbar.track"]
                       : "#26FFFFFF"
            }

            contentItem: Rectangle {
                implicitWidth: units.dp(6)
                radius: width / 2
                color: (roomListScrollBar.hovered || roomListScrollBar.pressed)
                       ? (root.themeManager
                          ? root.themeManager.values["scrollbar.thumb_hover"]
                          : "#FFFFFF")
                       : (root.themeManager
                          ? root.themeManager.values["scrollbar.thumb"]
                          : "#D0D0D0")
            }
        }

        delegate: Item {
            id: entry

            // Explicit ListModel role access for Qt 5 compatibility.

            property bool entryHasOngoingCall:
                entryRowType === "space"
                ? root.spaceHasOngoingCall(entryRoomId, [])
                : root.roomHasOngoingCall(entryRoomId)
            property bool entryCallJoinedByMe:
                entryRowType === "space"
                ? root.spaceHasCallJoinedByMe(entryRoomId, [])
                : root.roomCallJoinedByMe(entryRoomId)
            property bool entryExpanded: model.expanded === true
            readonly property bool entryMenuOpen: root.openEntryMenuIndex === index

            property int entryUnreadCount: Number(model.unreadCount || 0)
            property int entryMentionCount: Number(model.mentionCount || 0)
            property int entryDepth: model.depth === undefined ? 0 : model.depth

            property real avatarSize:
                entryRowType === "room" && entryDepth > 0
                ? units.gu(4.5)
                : entryDepth > 0
                  ? units.gu(5.25)
                  : units.gu(6)

            property string entryRowType: model.rowType || ""
            property string entryName: model.name || ""
            property string entryPreview: model.preview || ""
            property string entryAvatar: model.avatar || ""
            property string entryAvatarUrl: model.avatarUrl || ""
            property string entryColour: model.colour || (root.themeManager ? root.themeManager.values["navigation.avatar_background"] : "#526575")
            property string entryKind: model.kind || ""
            property string entryRoomId: model.roomId || ""

            width: roomList.width

            height: entryRowType === "section"
                    ? units.gu(4)
                    : entryDepth === 0
                      ? units.gu(9)
                      : entryDepth === 1
                        ? units.gu(8)
                        : units.gu(7.5)

            // -------------------------------------------------
            // Section heading
            // -------------------------------------------------

            Text {

                font.family: root.themeFontFamily
                anchors {
                    left: parent.left
                    leftMargin: units.gu(2)
                    bottom: parent.bottom
                    bottomMargin: units.gu(0.5)
                }

                visible: entryRowType === "section"

                text: entryName
                color: root.themeManager ? root.themeManager.values["text.secondary"] : "#91a4b5"

                font.pixelSize: units.gu(1.4 * root.themeTextScale)
                font.bold: true
            }

            // -------------------------------------------------
            // Room or Space entry
            // -------------------------------------------------

            Rectangle {
                anchors {
                    fill: parent
                    margins: units.gu(0.5)
                }

                visible: entryRowType !== "section"

                radius: units.gu(1)

                color: root.selectedRoom === entryName &&
                       entryRowType !== "space"
                       ? (root.themeManager ? root.themeManager.values["navigation.selected_background"] : "#293c4c")
                       : "transparent"

                Row {
                    anchors {
                        fill: parent
                        leftMargin: units.gu(1) +
                                    entryDepth * units.gu(2)
                        rightMargin: units.gu(1)
                        topMargin: units.gu(1)
                        bottomMargin: units.gu(1)
                    }

                    spacing: units.gu(1.5)

                    // -----------------------------------------
                    // Space expand/collapse indicator
                    // -----------------------------------------

                    Text {

                        font.family: root.themeFontFamily
                        width: units.gu(2)
                        height: units.gu(6)

                        visible: entryRowType === "space"

                        text: entryExpanded ? "▾" : "▸"
                        color: root.themeManager ? root.themeManager.values["text.secondary"] : "#b4c4d1"

                        font.pixelSize: units.gu(2 * root.themeTextScale)

                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    // -----------------------------------------
                    // Room avatar and unread badge
                    // -----------------------------------------

                    Rectangle {
                        id: roomAvatar

                        width: avatarSize
                        height: avatarSize

                        radius: root.avatarRadius(avatarSize)

                        // Keep the badge visible outside the avatar.
                        clip: false

                        color: root.themeManager ? (entryKind === "space" ? root.themeManager.values["navigation.avatar_space_background"] : entryKind === "dm" ? root.themeManager.values["navigation.avatar_dm_background"] : root.themeManager.values["navigation.avatar_room_background"]) : entryColour

                        anchors.verticalCenter: parent.verticalCenter

                        Image {
                            id: roomAvatarImage

                            anchors.fill: parent
                            anchors.margins: units.gu(0.15)

                            fillMode: Image.PreserveAspectCrop

                            asynchronous: true
                            cache: true
                            smooth: true

                            source: entryAvatarUrl
                            visible: false

                            onStatusChanged: {
                                if (status === Image.Error) {
                                    console.log(
                                        "ASTRO: Could not display room avatar:",
                                        entryRoomId
                                    )
                                }
                            }
                        }

                        OpacityMask {
                            anchors.fill: roomAvatarImage
                            source: roomAvatarImage
                            visible: roomAvatarImage.status === Image.Ready

                            maskSource: Rectangle {
                                width: roomAvatarImage.width
                                height: roomAvatarImage.height
                                radius: root.avatarRadius(width)
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                            }
                        }

                        Text {

                            font.family: root.themeFontFamily
                            anchors.centerIn: parent

                            visible:
                                entryAvatarUrl === "" ||
                                roomAvatarImage.status !== Image.Ready

                            text: entryKind === "space" ? "◆" :
                                  entryKind === "dm" ? "●" :
                                  entryAvatar

                            color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                            font.bold: true

                            font.pixelSize:
                                entryRowType === "room" && entryDepth > 0
                                ? units.gu(1.9)
                                : entryKind === "room"
                                  ? units.gu(2.5)
                                  : units.gu(2.2)
                        }

                        // The avatar is a shortcut to the room/Space
                        // information page; the rest of the row keeps its
                        // existing select/expand behaviour.
                        MouseArea {
                            anchors.fill: parent
                            z: 20
                            onClicked: {
                                root.closeEntryMenu()
                                root.roomInformationRequested(
                                    entryRoomId,
                                    entryName,
                                    entryPreview
                                )
                            }
                        }

                        // -------------------------------------
                        // Unread count badge
                        // -------------------------------------
                        Rectangle {
                            id: avatarUnreadBadge

                            visible: entryUnreadCount > 0

                            width: Math.max(
                                units.gu(2.4),
                                avatarUnreadBadgeText.implicitWidth + units.gu(1.1)
                            )

                            height: units.gu(2.4)
                            radius: height / 2

                            color: entryMentionCount > 0
                                ? (root.themeManager ? root.themeManager.values["chat.status_mention"] : "#C94F58")
                                : (root.themeManager ? root.themeManager.values["chat.status_unread"] : "#526D85")

                            anchors {
                                right: parent.right
                                bottom: parent.bottom
                                rightMargin: -units.gu(0.5)
                                bottomMargin: -units.gu(0.5)
                            }

                            z: 10

                            scale: 1.0

                            SequentialAnimation {
                                id: unreadPulse

                                NumberAnimation {
                                    target: avatarUnreadBadge
                                    property: "scale"
                                    to: 1.3
                                    duration: 130
                                    easing.type: Easing.OutQuad
                                }

                                NumberAnimation {
                                    target: avatarUnreadBadge
                                    property: "scale"
                                    to: 0.9
                                    duration: 100
                                    easing.type: Easing.InOutQuad
                                }

                                NumberAnimation {
                                    target: avatarUnreadBadge
                                    property: "scale"
                                    to: 1.0
                                    duration: 130
                                    easing.type: Easing.OutBack
                                }
                            }

                            Connections {
                                target: entry

                                onEntryUnreadCountChanged: {
                                    if (avatarUnreadBadge.visible)
                                        unreadPulse.restart()
                                }
                            }

                            Text {

                                font.family: root.themeFontFamily
                                id: avatarUnreadBadgeText

                                anchors.centerIn: parent

                                text: entryUnreadCount > 99
                                    ? "99+"
                                    : String(entryUnreadCount)

                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                font.bold: true
                                font.pixelSize: units.gu(1.15 * root.themeTextScale)
                            }
                        }

                    }

                    // -----------------------------------------
                    // Name and preview
                    // -----------------------------------------

                    Column {
                        anchors.verticalCenter: parent.verticalCenter

                        width: parent.width -
                               avatarSize -
                               units.gu(2) -
                               (entryRowType === "space"
                                ? units.gu(2)
                                : entryRowType === "room" ? units.gu(5) : 0)

                        spacing: units.gu(0.5)

                        Text {

                            font.family: root.themeHeadingFontFamily
                            width: parent.width

                            text: entryName
                            color: root.selectedRoom === entryName && entryRowType !== "space"
                                   ? (root.themeManager ? root.themeManager.values["navigation.selected_text"] : "white")
                                   : (root.themeManager ? root.themeManager.values["navigation.text"] : "white")

                            font.bold: true
                            font.pixelSize:
                                entryDepth === 0
                                ? units.gu(1.8)
                                : entryRowType === "space"
                                  ? units.gu(1.65)
                                  : units.gu(1.5)

                            elide: Text.ElideRight
                        }

                        Row {
                            width: parent.width
                            spacing: units.gu(0.6)

                            // Keep the indicator's layout footprint fixed.
                            // The red glow is drawn with lightweight QML
                            // rectangles instead of DropShadow, which creates
                            // an off-screen effect layer for every delegate.
                            Item {
                                width: units.gu(0.9)
                                height: width
                                anchors.verticalCenter: parent.verticalCenter
                                visible: entryHasOngoingCall || entryCallJoinedByMe

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: entryCallJoinedByMe
                                           ? units.gu(1.8) : 0
                                    height: width
                                    radius: width / 2
                                    color: (root.themeManager ? root.themeManager.values["chat.call_joined_indicator"] : "#FF354F")
                                    opacity: 0.16
                                    visible: entryCallJoinedByMe
                                }

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: entryCallJoinedByMe
                                           ? units.gu(1.35) : 0
                                    height: width
                                    radius: width / 2
                                    color: (root.themeManager ? root.themeManager.values["chat.call_joined_indicator"] : "#FF354F")
                                    opacity: 0.28
                                    visible: entryCallJoinedByMe
                                }

                                Rectangle {
                                    id: activeCallIndicator

                                    anchors.centerIn: parent
                                    width: units.gu(0.9)
                                    height: width
                                    radius: width / 2
                                    color: entryCallJoinedByMe
                                           ? (root.themeManager ? root.themeManager.values["chat.call_joined_indicator"] : "#FF354F") : (root.themeManager ? root.themeManager.values["chat.call_ongoing_indicator"] : "#35C759")
                                }
                            }

                            Text {

                                font.family: root.themeFontFamily
                                width: parent.width -
                                       (entryHasOngoingCall
                                        ? units.gu(1.5)
                                        : 0)

                                text: entryPreview
                                color: root.themeManager ? root.themeManager.values["text.secondary"] : "#9aabba"

                                font.pixelSize:
                                    entryDepth === 0
                                    ? units.gu(1.5)
                                    : units.gu(1.25)

                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                // ---------------------------------------------
            Rectangle {
                id: roomOptionsButton
                anchors.right: parent.right
                anchors.rightMargin: units.gu(1)
                anchors.verticalCenter: parent.verticalCenter
                width: units.gu(4)
                height: units.gu(4)
                radius: units.gu(1)
                visible: entryRowType === "room"
                z: 5
                color: entryMenuOpen ? (root.themeManager ? root.themeManager.values["chat.menu_hover"] : "#40566A") : "transparent"
                Text { anchors.centerIn: parent; text: "⋯"; color: root.themeManager ? root.themeManager.values["text.primary"] : "white"; font.pixelSize: units.gu(2.6) }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        if (entry.entryMenuOpen) {
                            root.closeEntryMenu()
                        } else {
                            root.openEntryMenuIndex = index
                            root.openEntryMenuRoomId = entryRoomId
                            root.openEntryMenuName = entryName
                            root.openEntryMenuY =
                                entry.mapToItem(root, 0, 0).y + units.gu(5.5)
                        }
                    }
                }
            }



                // Entry interaction
                // ---------------------------------------------

                MouseArea {
                    anchors.fill: parent

                    onClicked: {
                        root.closeEntryMenu()
                        if (entryRowType === "space") {
                            root.toggleSpace(entryRoomId)
                        } else {
                            root.roomSelected(
                                entryRoomId,
                                entryName,
                                entryPreview
                            )
                        }
                    }
                }
            }
        }
    }

    // Render the room menu as a sibling of the clipped ListView.
    // Delegate-owned popups are clipped by the ListView viewport and can
    // disappear behind neighbouring room rows.
    Rectangle {
        id: roomOptionsMenu
        x: root.width - width - units.gu(1)
        y: Math.max(0, Math.min(root.openEntryMenuY,
                                root.height - height - units.gu(1)))
        width: units.gu(20)
        height: units.gu(9.5)
        radius: units.gu(1)
        visible: root.hasOpenEntryMenu
        z: 200
        color: root.themeManager ? root.themeManager.values["background.surface_raised"] : "#263744"
        border.color: root.themeManager ? root.themeManager.values["chat.menu_border"] : "#526575"
        border.width: units.dp(1)

        Column {
            anchors.fill: parent
            anchors.margins: units.gu(0.5)
            spacing: units.gu(0.5)

            Rectangle {
                width: parent.width
                height: (parent.height - parent.spacing) / 2
                radius: units.gu(0.7)
                color: inviteMouse.pressed ? (root.themeManager ? root.themeManager.values["chat.menu_hover"] : "#40566A") : "transparent"
                Text {
                    anchors.centerIn: parent
                    text: qsTranslate("RoomNavigator", "Invite…")
                    color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                    font.family: root.themeFontFamily
                    font.pixelSize: units.gu(1.5 * root.themeTextScale)
                }
                MouseArea {
                    id: inviteMouse
                    anchors.fill: parent
                    onClicked: {
                        var roomId = root.openEntryMenuRoomId
                        var roomName = root.openEntryMenuName
                        root.closeEntryMenu()
                        root.roomInviteRequested(roomId, roomName)
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: (parent.height - parent.spacing) / 2
                radius: units.gu(0.7)
                color: muteMouse.pressed ? (root.themeManager ? root.themeManager.values["chat.menu_hover"] : "#40566A") : "transparent"
                Text {
                    anchors.centerIn: parent
                    text: root.isRoomMuted(root.openEntryMenuRoomId) ? "🔕" : "🔔"
                    color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                    font.pixelSize: units.gu(2)
                }
                MouseArea {
                    id: muteMouse
                    anchors.fill: parent
                    onClicked: {
                        var roomId = root.openEntryMenuRoomId
                        var nextMuted = !root.isRoomMuted(roomId)
                        if (root.backend)
                            root.backend.setRoomNotificationsMuted(roomId, nextMuted)
                        else
                            console.warn("ASTRO_NOTIFICATIONS: backend unavailable")
                        root.closeEntryMenu()
                    }
                }
            }
        }
    }

    // Desktop mouse wheels and touchpads can deliver large accelerated
    // deltas. Normalise them to a smaller, predictable scroll distance.
    // No mouse buttons are accepted, so room clicks still reach delegates.
    MouseArea {
        anchors.fill: roomList
        z: 100
        acceptedButtons: Qt.NoButton
        hoverEnabled: true
        visible: root.desktopBuild

        onWheel: {
            var delta = wheel.pixelDelta.y !== 0
                        ? wheel.pixelDelta.y * 0.75
                        : wheel.angleDelta.y * 0.35
            roomList.contentY = Math.max(
                0,
                Math.min(roomList.contentY - delta,
                         Math.max(0, roomList.contentHeight - roomList.height)))
            wheel.accepted = true
        }
    }
}
