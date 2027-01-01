import QtQuick 2.15
import Lomiri.Components 1.3
import "Components"
import "Components/Rooms"

Item {
    id: root
    property bool showingMembers: false
    property bool showingChildren: false
    property bool membersLoading: false
    property bool componentReady: false
    property bool membersPrefetchStarted: false
    property bool membersPrefetchInFlight: false
    property string cachedMembersResponse: ""
    property string cachedMembersError: ""

    property string avatarUrl: ""
    property string avatarMxcUri: ""
    property bool avatarViewerOpen: false
    property string viewedAvatarUrl: ""
    property string viewedAvatarMediaSourceJson: ""
    property string roomName: ""
    property string roomId: ""
    property string roomKind: "room"
    property string membersError: ""
    property bool membersSearchVisible: false
    property string membersSearchQuery: ""

    property var childRooms: []
    property var parentSpace: null
    property var backend
    property var themeManager
    property var membersQueue: []
    property int nextMemberIndex: 0
    property int membersLoadGeneration: 0
    property int pendingAvatarCount: 0
    property var membersAvatarRequestUsers: ({})
    property var membersAvatarData: ({})

    signal backRequested()
    signal childRoomInformationRequested(string roomId)
    signal userProfileRequested(string userId, string displayName, string avatarUrl, string avatarMxcUri)

    ListModel {
        id: membersListModel
    }

    ListModel {
        id: filteredMembersModel
    }

    onRoomIdChanged: {
        showingMembers = false
        showingChildren = false
        membersPrefetchStarted = false
        membersPrefetchInFlight = false
        cachedMembersResponse = ""
        cachedMembersError = ""
        membersListModel.clear()
        filteredMembersModel.clear()
        membersAppendTimer.stop()
        membersQueue = []
        nextMemberIndex = 0
        pendingAvatarCount = 0
        membersAvatarRequestUsers = ({})
        membersAvatarData = ({})
        if (componentReady)
            requestRoomMembersInBackground()
    }

    Component.onCompleted: {
        componentReady = true
        requestRoomMembersInBackground()
    }

    readonly property string fontFamily: themeManager ? themeManager.values["text.font_family"] : "Ubuntu"
    readonly property real textScale: themeManager ? themeManager.values["text.body_size"] / 1.8 : 1.0
    readonly property color primaryText: themeManager ? themeManager.values["text.primary"] : "white"
    readonly property color secondaryText: themeManager ? themeManager.values["text.secondary"] : "#AAB7C2"
    readonly property color surface: themeManager ? themeManager.values["background.surface_raised"] : "#223342"
    readonly property color pageColor: themeManager ? themeManager.values["background.page"] : "#101820"
    readonly property color cardBorder: themeManager ? themeManager.values["components.border"] : "#30414E"

    function memberMatchesSearch(member, query) {
        var needle = (query || "").trim().toLocaleLowerCase()
        if (needle.length === 0)
            return true
        var name = String(member.display_name || "").toLocaleLowerCase()
        var userId = String(member.user_id || "").toLocaleLowerCase()
        return name.indexOf(needle) !== -1 || userId.indexOf(needle) !== -1
    }

    function rebuildFilteredMembers() {
        filteredMembersModel.clear()
        var needle = membersSearchQuery.trim().toLocaleLowerCase()
        for (var i = 0; i < membersListModel.count; ++i) {
            var member = membersListModel.get(i)
            if (memberMatchesSearch(member, needle))
                filteredMembersModel.append(member)
        }
    }

    // Start the member request as soon as Room Information is entered.
    // The response is retained until the Members view is opened.
    function requestRoomMembersInBackground() {
        if (membersPrefetchStarted || !roomId)
            return

        membersPrefetchStarted = true
        if (backend) {
            membersPrefetchInFlight = true
            backend.requestRoomMembers(roomId)
        } else {
            membersPrefetchInFlight = false
            cachedMembersError = qsTranslate("RoomInformationPage", "Matrix backend is unavailable")
        }
    }

    function handleRoomMembersResponse(json, error) {
        if (error && error.length) {
            if (membersListModel.count === 0)
                membersError = error
            membersLoading = false
            return
        }

        try {
            var result = JSON.parse(json)
            var incoming = result.members || []

            if (result.is_final === true) {
                // Keep already-rendered rows and their avatar state. Update
                // their profile metadata, then queue only members not yet
                // displayed. This avoids a second full-list flash/rebuild.
                var displayed = ({})
                for (var i = 0; i < membersListModel.count; ++i) {
                    var current = membersListModel.get(i)
                    displayed[current.user_id] = true
                    for (var j = 0; j < incoming.length; ++j) {
                        if (incoming[j].user_id === current.user_id) {
                            membersListModel.setProperty(i, "display_name",
                                incoming[j].display_name || incoming[j].user_id)
                            membersListModel.setProperty(i, "avatar_url",
                                incoming[j].avatar_url || "")
                            membersListModel.setProperty(i, "is_service_member",
                                incoming[j].is_service_member === true)
                            break
                        }
                    }
                }

                membersQueue = []
                for (var k = 0; k < incoming.length; ++k) {
                    if (!displayed[incoming[k].user_id])
                        membersQueue.push(incoming[k])
                }
                nextMemberIndex = 0
                membersLoading = membersQueue.length > 0 || pendingAvatarCount > 0
                rebuildFilteredMembers()
                if (membersQueue.length > 0)
                    membersAppendTimer.start()
                else if (pendingAvatarCount === 0)
                    membersLoading = false
                return
            }

            // First phase: display the locally cached snapshot immediately.
            membersQueue = incoming
            nextMemberIndex = 0
            pendingAvatarCount = 0
            membersAvatarRequestUsers = ({})
            membersAvatarData = ({})
            membersListModel.clear()
            filteredMembersModel.clear()
            if (membersQueue.length === 0) {
                membersLoading = false
            } else {
                membersAppendTimer.start()
            }
        } catch (e) {
            membersLoading = false
            if (membersListModel.count === 0)
                membersError = qsTranslate("RoomInformationPage", "Could not read the room member list")
        }
    }

    function openMembers() {
        showingMembers = true
        membersSearchVisible = true
        membersSearchQuery = ""
        filteredMembersModel.clear()
        membersLoadGeneration += 1
        membersListModel.clear()
        membersAppendTimer.stop()
        membersQueue = []
        nextMemberIndex = 0
        pendingAvatarCount = 0
        membersAvatarRequestUsers = ({})
        membersAvatarData = ({})
        membersError = cachedMembersError
        membersLoading = membersPrefetchInFlight || cachedMembersResponse.length > 0

        if (cachedMembersResponse.length > 0 || cachedMembersError.length > 0) {
            handleRoomMembersResponse(cachedMembersResponse, cachedMembersError)
        } else if (!membersPrefetchInFlight) {
            membersPrefetchStarted = false
            requestRoomMembersInBackground()
            membersLoading = membersPrefetchInFlight
        }
    }

    function appendNextMember() {
        if (!showingMembers || !membersLoading)
            return
        if (nextMemberIndex >= membersQueue.length) {
            membersAppendTimer.stop()
            if (pendingAvatarCount === 0)
                membersLoading = false
            return
        }

        var member = membersQueue[nextMemberIndex]
        nextMemberIndex += 1
        var userId = member.user_id || ""
        var completedMember = {
            user_id: userId,
            display_name: member.display_name || userId,
            avatar_url: member.avatar_url || "",
            avatar_data_url: membersAvatarData[userId] || "",
            is_service_member: member.is_service_member === true
        }
        membersListModel.append(completedMember)
        if (memberMatchesSearch(completedMember, membersSearchQuery))
            filteredMembersModel.append(completedMember)

        // Display each profile immediately; avatar retrieval must not gate
        // rendering of this member or any subsequent member.
        if (member.avatar_url && backend) {
            var requestKey = roomId + "|members|" + membersLoadGeneration + "|" + userId
            membersAvatarRequestUsers[requestKey] = userId
            pendingAvatarCount += 1
            backend.requestSenderAvatar(requestKey, member.avatar_url)
        }

        if (nextMemberIndex >= membersQueue.length) {
            membersAppendTimer.stop()
            if (pendingAvatarCount === 0)
                membersLoading = false
        }
    }

    function updateMemberAvatar(requestKey, avatarDataUrl) {
        if (!membersAvatarRequestUsers.hasOwnProperty(requestKey))
            return
        var userId = membersAvatarRequestUsers[requestKey]
        delete membersAvatarRequestUsers[requestKey]
        pendingAvatarCount = Math.max(0, pendingAvatarCount - 1)
        if (avatarDataUrl)
            membersAvatarData[userId] = avatarDataUrl

        for (var i = 0; i < membersListModel.count; ++i) {
            if (membersListModel.get(i).user_id === userId) {
                membersListModel.setProperty(i, "avatar_data_url", avatarDataUrl || "")
                break
            }
        }
        for (var j = 0; j < filteredMembersModel.count; ++j) {
            if (filteredMembersModel.get(j).user_id === userId) {
                filteredMembersModel.setProperty(j, "avatar_data_url", avatarDataUrl || "")
                break
            }
        }

        if (nextMemberIndex >= membersQueue.length && pendingAvatarCount === 0)
            membersLoading = false
    }

    Connections {
        target: root.backend
        function onSenderAvatarRetrieved(requestKey, dataUrl) {
            root.updateMemberAvatar(requestKey, dataUrl)
        }
        function onSenderAvatarFailed(requestKey, error) {
            root.updateMemberAvatar(requestKey, "")
        }
        function onMatrixRoomMembersRetrieved(roomId, json, error) {
            if (roomId !== root.roomId)
                return

            root.cachedMembersResponse = json || ""
            root.cachedMembersError = error || ""
            root.membersPrefetchInFlight = !(error && error.length)
            if (json && json.length) {
                try {
                    if (JSON.parse(json).is_final === true)
                        root.membersPrefetchInFlight = false
                } catch (e) {
                    root.membersPrefetchInFlight = false
                }
            }
            if (root.showingMembers)
                root.handleRoomMembersResponse(json, error)
        }
    }

    Timer {
        id: membersAppendTimer
        interval: 12
        repeat: true
        running: false
        onTriggered: root.appendNextMember()
    }

    Rectangle { anchors.fill: parent; color: root.pageColor }

    Column {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            width: parent.width
            height: units.gu(8)
            color: root.themeManager ? root.themeManager.values["header.background"] : "#1B2935"

            Row {
                anchors.fill: parent
                anchors.leftMargin: units.gu(2)
                spacing: units.gu(2)

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: units.gu(5)
                    height: width
                    radius: width / 2
                    color: backMouse.pressed
                        ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82")
                        : root.surface
                    Text {
                        anchors.centerIn: parent
                        text: "‹"
                        color: root.primaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(3 * root.textScale)
                    }
                    MouseArea {
                        id: backMouse
                        anchors.fill: parent
                        onClicked: {
                            if (root.showingMembers)
                                root.showingMembers = false
                            else if (root.showingChildren)
                                root.showingChildren = false
                            else
                                root.backRequested()
                        }
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.showingMembers ? qsTranslate("RoomInformationPage", "Members") : root.showingChildren ? qsTranslate("RoomInformationPage", "Child rooms") : qsTranslate("RoomInformationPage", "Room information")
                    color: root.primaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(2.5 * root.textScale)
                    font.bold: true
                }
            }
        }

        Item {
            width: parent.width
            height: parent.height - units.gu(8)

            // The parent Space is represented by its avatar in the top-right.
            // The crown marks this room's parent and the avatar remains tappable.
            Item {
                id: parentSpaceIndicator
                visible: !!root.parentSpace && !root.showingMembers && !root.showingChildren
                x: parent.width - width - units.gu(2)
                y: units.gu(2)
                width: units.gu(6)
                height: units.gu(6)

                Rectangle {
                    id: parentSpaceAvatarCircle
                    anchors.fill: parent
                    radius: width / 2
                    color: root.themeManager
                        ? root.themeManager.values["navigation.avatar_background"] : "#536879"
                    border.color: root.cardBorder
                    border.width: units.gu(0.15)
                    clip: true

                    Text {
                        anchors.centerIn: parent
                        text: root.parentSpace && root.parentSpace.name
                            ? root.parentSpace.name.charAt(0).toUpperCase() : "S"
                        color: root.primaryText
                        font.family: root.fontFamily
                        font.bold: true
                        font.pixelSize: units.gu(2.7)
                        visible: parentSpaceAvatar.status !== Image.Ready
                    }

                    Image {
                        id: parentSpaceAvatar
                        anchors.fill: parent
                        source: root.parentSpace ? root.parentSpace.avatarUrl || "" : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        visible: status === Image.Ready
                    }
                    MouseArea {
                        anchors.fill: parent
                        z: 2
                        enabled: parentSpaceAvatar.status === Image.Ready
                        onClicked: {
                            root.viewedAvatarUrl = root.parentSpace.avatarUrl || ""
                            root.viewedAvatarMediaSourceJson = root.parentSpace.avatarMxcUri ? JSON.stringify({ url: root.parentSpace.avatarMxcUri }) : ""
                            root.avatarViewerOpen = true
                        }
                    }
                }

                Text {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.leftMargin: -units.gu(0.65)
                    anchors.topMargin: -units.gu(0.65)
                    text: "👑"
                    font.pixelSize: units.gu(2.3)
                    z: 1
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        if (root.parentSpace && root.parentSpace.roomId)
                            root.childRoomInformationRequested(root.parentSpace.roomId)
                    }
                }
            }

            // The profile page and member list are mutually exclusive full-page views.
            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: root.parentSpace ? units.gu(10) : units.gu(3)
                width: Math.min(parent.width - units.gu(6), units.gu(36))
                spacing: units.gu(1.5)
                visible: !root.showingMembers && !root.showingChildren

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: units.gu(15)
                    height: width
                    radius: width / 2
                    color: root.themeManager ? root.themeManager.values["navigation.avatar_background"] : "#536879"
                    border.color: root.cardBorder
                    border.width: units.gu(0.25)
                    clip: true
                    Text {
                        anchors.centerIn: parent
                        text: root.roomName.length > 0 ? root.roomName.charAt(0).toUpperCase() : "#"
                        color: root.primaryText
                        font.family: root.fontFamily
                        font.bold: true
                        font.pixelSize: units.gu(7)
                        visible: roomAvatarImage.status !== Image.Ready
                    }
                    Image {
                        id: roomAvatarImage
                        anchors.fill: parent
                        source: root.avatarUrl
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        visible: status === Image.Ready
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: roomAvatarImage.status === Image.Ready
                        onClicked: {
                            root.viewedAvatarUrl = root.avatarUrl
                            root.viewedAvatarMediaSourceJson = root.avatarMxcUri ? JSON.stringify({ url: root.avatarMxcUri }) : ""
                            root.avatarViewerOpen = true
                        }
                    }
                }

                Text {
                    width: parent.width
                    text: root.roomName
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    color: root.primaryText
                    font.family: root.themeManager
                        ? (root.themeManager.values["text.heading_font_family"] || root.themeManager.values["text.font_family"])
                        : "Ubuntu"
                    font.pixelSize: units.gu(2.5 * root.textScale)
                    font.bold: true
                }

                Column {
                    width: parent.width
                    spacing: units.gu(0.75)

                    Text {
                        text: qsTranslate("RoomInformationPage", "ROOM ID")
                        color: root.secondaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(1.35 * root.textScale)
                        font.bold: true
                    }

                    Rectangle {
                        width: parent.width
                        height: roomIdText.implicitHeight + units.gu(2.5)
                        radius: units.gu(1.1)
                        color: root.surface
                        border.color: root.cardBorder
                        border.width: units.gu(0.1)

                        TextEdit {
                            id: roomIdText
                            anchors.fill: parent
                            anchors.margins: units.gu(1.25)
                            text: root.roomId
                            color: root.primaryText
                            font.family: "monospace"
                            font.pixelSize: units.gu(1.55 * root.textScale)
                            wrapMode: TextEdit.Wrap
                            readOnly: true
                            selectByMouse: true
                            selectByKeyboard: true
                            persistentSelection: true
                            activeFocusOnPress: true
                        }
                    }

                    Text {
                        width: parent.width
                        text: qsTranslate("RoomInformationPage", "Unique Matrix identifier for this room. Long-press or select the text to copy it.")
                        color: root.secondaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(1.35 * root.textScale)
                        wrapMode: Text.Wrap
                    }
                }

                Text {
                    width: parent.width
                    text: root.roomKind === "space" ? qsTranslate("RoomInformationPage", "SPACE") : qsTranslate("RoomInformationPage", "ROOM")
                    horizontalAlignment: Text.AlignHCenter
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(1.4 * root.textScale)
                    font.bold: true
                }

                Rectangle {
                    visible: root.roomKind === "space"
                    width: parent.width
                    height: units.gu(6)
                    radius: units.gu(1.1)
                    color: root.surface
                    border.color: root.cardBorder
                    border.width: units.gu(0.1)
                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: units.gu(2)
                        anchors.rightMargin: units.gu(2)
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTranslate("RoomInformationPage", "Child rooms")
                            color: root.primaryText
                            font.family: root.fontFamily
                            font.pixelSize: units.gu(2 * root.textScale)
                        }
                        Item { width: 1; height: 1 }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: String(root.childRooms.length)
                            color: root.secondaryText
                            font.family: root.fontFamily
                            font.pixelSize: units.gu(1.7 * root.textScale)
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "›"
                            color: root.secondaryText
                            font.pixelSize: units.gu(3)
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.showingChildren = true
                    }
                }

                Rectangle {
                    width: parent.width
                    height: units.gu(6)
                    radius: units.gu(1)
                    color: root.surface
                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: units.gu(2)
                        anchors.rightMargin: units.gu(2)
                        spacing: units.gu(1.5)
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTranslate("RoomInformationPage", "Members")
                            color: root.primaryText
                            font.family: root.fontFamily
                            font.pixelSize: units.gu(2 * root.textScale)
                        }
                        Item { width: 1; height: 1 }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "›"
                            color: root.secondaryText
                            font.pixelSize: units.gu(3)
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.openMembers()
                    }
                }
            }

            Column {
                anchors.fill: parent
                visible: root.showingChildren
                spacing: units.gu(0.5)

                Text {
                    visible: root.childRooms.length === 0
                    width: parent.width
                    topPadding: units.gu(3)
                    horizontalAlignment: Text.AlignHCenter
                    text: qsTranslate("RoomInformationPage", "No child rooms found")
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(2 * root.textScale)
                }

                ListView {
                    width: parent.width
                    height: parent.height
                    clip: true
                    model: root.childRooms
                    spacing: units.gu(0.5)
                    delegate: Rectangle {
                        width: parent.width
                        height: units.gu(7)
                        color: childMouse.pressed
                            ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82")
                            : "transparent"
                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: units.gu(2)
                            anchors.rightMargin: units.gu(2)
                            spacing: units.gu(1.5)
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: units.gu(5)
                                height: width
                                radius: width / 2
                                color: root.surface
                                Text {
                                    anchors.centerIn: parent
                                    text: (modelData.name || "#").charAt(0).toUpperCase()
                                    color: root.primaryText
                                    font.family: root.fontFamily
                                    font.bold: true
                                }
                                Image {
                                    id: childRoomAvatarImage
                                    anchors.fill: parent
                                    source: modelData.avatarUrl || ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    visible: status === Image.Ready
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    z: 2
                                    enabled: childRoomAvatarImage.status === Image.Ready
                                    onClicked: {
                                        root.viewedAvatarUrl = modelData.avatarUrl || ""
                                        root.viewedAvatarMediaSourceJson = modelData.avatarMxcUri ? JSON.stringify({ url: modelData.avatarMxcUri }) : ""
                                        root.avatarViewerOpen = true
                                    }
                                }
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - units.gu(8)
                                Text {
                                    width: parent.width
                                    text: modelData.name || modelData.roomId
                                    color: root.primaryText
                                    font.family: root.fontFamily
                                    font.pixelSize: units.gu(1.9 * root.textScale)
                                    elide: Text.ElideRight
                                }
                                Text {
                                    width: parent.width
                                    text: modelData.kind === "space" ? qsTranslate("RoomInformationPage", "Space") : qsTranslate("RoomInformationPage", "Room")
                                    color: root.secondaryText
                                    font.family: root.fontFamily
                                    font.pixelSize: units.gu(1.4 * root.textScale)
                                }
                            }
                        }
                        MouseArea {
                            id: childMouse
                            anchors.fill: parent
                            onClicked: root.childRoomInformationRequested(modelData.roomId)
                        }
                    }
                }
            }

            Column {
                anchors.fill: parent
                visible: root.showingMembers
                spacing: units.gu(1)

                ThemedTextField {
                    id: membersSearchField
                    width: parent.width - units.gu(4)
                    height: units.gu(5.5)
                    anchors.horizontalCenter: parent.horizontalCenter
                    themeManager: root.themeManager
                    placeholderText: qsTranslate("RoomInformationPage", "Search members…")
                    text: root.membersSearchQuery
                    onTextChanged: {
                        root.membersSearchQuery = text
                        root.rebuildFilteredMembers()
                    }
                }

                Text {
                    visible: !root.membersLoading && root.membersSearchVisible && root.membersSearchQuery.trim().length > 0 && membersListModel.count > 0 && filteredMembersModel.count === 0
                    width: parent.width
                    topPadding: units.gu(2)
                    horizontalAlignment: Text.AlignHCenter
                    text: qsTranslate("RoomInformationPage", "No members match your search")
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(1.8 * root.textScale)
                }

                Text {
                    visible: root.membersLoading
                    width: parent.width
                    topPadding: units.gu(3)
                    horizontalAlignment: Text.AlignHCenter
                    text: qsTranslate("RoomInformationPage", "Loading members…")
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(2 * root.textScale)
                }

                Text {
                    visible: !root.membersLoading && root.membersError.length > 0
                    width: parent.width - units.gu(4)
                    anchors.horizontalCenter: parent.horizontalCenter
                    topPadding: units.gu(3)
                    wrapMode: Text.Wrap
                    text: root.membersError
                    color: root.themeManager ? root.themeManager.values["status.error"] : "#EF7777"
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(1.8 * root.textScale)
                }

                Text {
                    visible: !root.membersLoading && root.membersError.length === 0 && membersListModel.count === 0
                    width: parent.width
                    topPadding: units.gu(3)
                    horizontalAlignment: Text.AlignHCenter
                    text: qsTranslate("RoomInformationPage", "No joined members found")
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(2 * root.textScale)
                }

                ListView {
                    id: membersList
                    width: parent.width
                    height: Math.max(0, parent.height - units.gu(6))
                    clip: true
                    model: filteredMembersModel
                    spacing: units.gu(0.5)
                    delegate: Rectangle {
                        width: membersList.width
                        height: units.gu(7)
                        color: "transparent"
                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: units.gu(2)
                            anchors.rightMargin: units.gu(2)
                            spacing: units.gu(1.5)
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: units.gu(5)
                                height: width
                                radius: width / 2
                                color: root.surface
                                Text {
                                    anchors.centerIn: parent
                                    text: (display_name || user_id || "?").charAt(0).toUpperCase()
                                    color: root.primaryText
                                    font.family: root.fontFamily
                                    font.bold: true
                                    font.pixelSize: units.gu(2.2)
                                    visible: !avatar_data_url
                                }
                                Image {
                                    id: memberAvatarImage
                                    anchors.fill: parent
                                    source: avatar_data_url || ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    visible: !!avatar_data_url
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    z: 2
                                    enabled: memberAvatarImage.status === Image.Ready
                                    onClicked: {
                                        root.viewedAvatarUrl = avatar_data_url || ""
                                        root.viewedAvatarMediaSourceJson = avatar_url ? JSON.stringify({ url: avatar_url }) : ""
                                        root.avatarViewerOpen = true
                                    }
                                }
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - units.gu(6.5)
                                spacing: units.gu(0.25)
                                Text {
                                    width: parent.width
                                    text: display_name || user_id
                                    color: root.primaryText
                                    font.family: root.fontFamily
                                    font.pixelSize: units.gu(1.9 * root.textScale)
                                    elide: Text.ElideRight
                                }
                                Text {
                                    width: parent.width
                                    text: user_id
                                    color: root.secondaryText
                                    font.family: root.fontFamily
                                    font.pixelSize: units.gu(1.45 * root.textScale)
                                    elide: Text.ElideRight
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.userProfileRequested(
                                user_id,
                                display_name || user_id,
                                avatar_data_url || "",
                                avatar_url || ""
                            )
                        }
                    }
                }
            }
        }
    }

    ImageViewer {
        anchors.fill: parent
        z: 10000
        imageUrl: root.viewedAvatarUrl
        opened: root.avatarViewerOpen
        backend: root.backend
        themeManager: root.themeManager
        mediaMimeType: "image/jpeg"
        mediaFileName: "avatar.jpg"
        mediaSourceJson: root.viewedAvatarMediaSourceJson
        onCloseRequested: {
            root.avatarViewerOpen = false
            root.viewedAvatarUrl = ""
            root.viewedAvatarMediaSourceJson = ""
        }
    }
}
