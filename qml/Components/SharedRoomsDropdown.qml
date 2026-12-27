import QtQuick 2.15
import Lomiri.Components 1.3

Column {
    id: root
    property bool expanded: false
    property bool loading: false
    property bool loaded: false

    property int completed: 0
    property int nextCandidateIndex: 0
    property string pendingRoomId: ""

    readonly property real textScale: themeManager ? themeManager.values["text.body_size"] / 1.8 : 1.0

    property string userId: ""
    readonly property string fontFamily: themeManager ? themeManager.values["text.font_family"] : "Ubuntu"

    readonly property color primaryText: themeManager ? themeManager.values["text.primary"] : "white"
    readonly property color secondaryText: themeManager ? themeManager.values["text.secondary"] : "#AAB7C2"
    readonly property color surface: themeManager ? themeManager.values["background.surface_raised"] : "#223342"
    readonly property color accent: themeManager ? themeManager.values["components.accent"] : "#4A9EFF"

    property var backend
    property var roomCandidates: []
    property var themeManager
    property var seenRooms: ({})
    property var sharedRooms: []

    signal roomInformationRequested(string roomId)

    spacing: units.gu(0.6)

    function reset() {
        seenRooms = ({})
        sharedRooms = []
        completed = 0
        nextCandidateIndex = 0
        pendingRoomId = ""
        loading = false
        loaded = false
        load()
    }

    function load() {
        if (loading || loaded)
            return
        seenRooms = ({})
        sharedRooms = []
        completed = 0
        nextCandidateIndex = 0
        pendingRoomId = ""
        loading = true
        var candidates = roomCandidates || []
        if (!backend || !userId || candidates.length === 0) {
            loading = false
            loaded = true
            return
        }
        requestNext()
    }

    function requestNext() {
        if (!loading || pendingRoomId.length > 0)
            return
        var candidates = roomCandidates || []
        if (nextCandidateIndex >= candidates.length) {
            loading = false
            loaded = true
            return
        }
        var candidate = candidates[nextCandidateIndex]
        pendingRoomId = candidate.roomId
        backend.requestRoomMembers(candidate.roomId, userId)
    }

    function receive(roomId, json, error) {
        if (!loading || !roomId || roomId !== pendingRoomId)
            return
        var candidates = roomCandidates || []
        var candidate = null
        for (var i = 0; i < candidates.length; ++i) {
            if (candidates[i].roomId === roomId) {
                candidate = candidates[i]
                break
            }
        }
        if (!candidate || seenRooms[roomId] !== undefined)
            return
        var shared = false
        if (!error || !error.length) {
            try {
                var result = JSON.parse(json)
                if (result.user_id === userId)
                    shared = result.is_member === true
            } catch (e) {
                console.warn("ASTRO_PROFILE: Could not parse room members", roomId)
            }
        }
        var seen = ({})
        for (var key in seenRooms)
            seen[key] = seenRooms[key]
        seen[roomId] = true
        seenRooms = seen
        if (shared) {
            var rooms = sharedRooms.slice(0)
            rooms.push({ roomId: roomId, name: candidate.name || roomId })
            rooms.sort(function(a, b) {
                return String(a.name).toLowerCase().localeCompare(String(b.name).toLowerCase())
            })
            sharedRooms = rooms
        }
        completed += 1
        nextCandidateIndex += 1
        pendingRoomId = ""
        requestNext()
    }

    onUserIdChanged: reset()
    onRoomCandidatesChanged: reset()

    Component.onCompleted: load()

    Connections {
        target: root.backend
        function onMatrixRoomMembersRetrieved(roomId, json, error) {
            root.receive(roomId, json, error)
        }
    }

    Rectangle {
        width: parent.width
        height: units.gu(6)
        radius: units.gu(1.1)
        color: root.surface
        border.color: root.themeManager
            ? root.themeManager.values["components.border"] : "#30414E"
        border.width: units.gu(0.1)
        Row {
            anchors.fill: parent
            anchors.leftMargin: units.gu(1.5)
            anchors.rightMargin: units.gu(1.5)
            spacing: units.gu(1)
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - units.gu(9)
                text: qsTranslate("SharedRoomsDropdown", "SHARED ROOMS")
                color: root.primaryText
                font.family: root.fontFamily
                font.pixelSize: units.gu(1.55 * root.textScale)
                font.bold: true
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.loading ? "…" : root.loaded ? String(root.sharedRooms.length) : "Show"
                color: root.accent
                font.family: root.fontFamily
                font.pixelSize: units.gu(1.5 * root.textScale)
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.expanded ? "⌃" : "⌄"
                color: root.secondaryText
                font.pixelSize: units.gu(2.5)
            }
        }
        MouseArea {
            anchors.fill: parent
            onClicked: {
                root.expanded = !root.expanded
                if (root.expanded)
                    root.load()
            }
        }
    }

    Text {
        width: parent.width
        visible: root.expanded && root.loading
        text: qsTranslate("SharedRoomsDropdown", "Checking joined rooms… ") + root.completed + "/" + (root.roomCandidates ? root.roomCandidates.length : 0)
        color: root.secondaryText
        font.family: root.fontFamily
        font.pixelSize: units.gu(1.35 * root.textScale)
    }

    Text {
        width: parent.width
        visible: root.expanded && root.loaded && root.sharedRooms.length === 0
        text: qsTranslate("SharedRoomsDropdown", "No shared rooms found.")
        color: root.secondaryText
        font.family: root.fontFamily
        font.pixelSize: units.gu(1.4 * root.textScale)
    }

    Repeater {
        model: root.expanded ? root.sharedRooms : []
        delegate: Rectangle {
            width: root.width
            height: units.gu(5.5)
            radius: units.gu(1)
            color: roomMouse.pressed
                ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82")
                : root.surface
            border.color: root.themeManager
                ? root.themeManager.values["components.border"] : "#30414E"
            border.width: units.gu(0.1)
            Row {
                anchors.fill: parent
                anchors.leftMargin: units.gu(1.5)
                anchors.rightMargin: units.gu(1.5)
                spacing: units.gu(1)
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "◉"
                    color: root.accent
                    font.pixelSize: units.gu(1.7)
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - units.gu(5)
                    text: modelData.name
                    color: root.primaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(1.5 * root.textScale)
                    elide: Text.ElideRight
                }
            }
            MouseArea {
                id: roomMouse
                anchors.fill: parent
                onClicked: root.roomInformationRequested(modelData.roomId)
            }
        }
    }
}
