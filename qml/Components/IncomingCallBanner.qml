import QtQuick 2.7
import QtGraphicalEffects 1.0
import Lomiri.Components 1.3

Item {
    id: root


    // String state
    property string avatarUrl: ""
    property string callIntent: "unknown"
    property string caller: ""
    property string eventId: ""
    property string roomId: ""

    // Timestamp state
    property double expiresAtMs: 0

    // Object references
    property var themeManager

    signal acceptRequested(string roomId, string eventId)
    signal declineRequested(string roomId, string eventId)
    signal dismissRequested(string roomId, string eventId)
    signal callExpired(string roomId, string eventId)
    signal alertRequested()

    visible: roomId !== ""
    height: visible ? banner.height : 0

    function showIncomingCall(sender, incomingRoomId, incomingEventId, intent, incomingExpiryMs) {
        var expiry = Number(incomingExpiryMs) || 0
        if (expiry > 0 && expiry <= Date.now())
            return

        // Push delivery and Matrix sync can report the same ring. Do not
        // restart the ringtone or replace the visible banner for duplicates.
        if (roomId === incomingRoomId && eventId === incomingEventId)
            return

        caller = sender || "Someone"
        avatarUrl = ""
        roomId = incomingRoomId || ""
        eventId = incomingEventId || ""
        callIntent = intent === "video" || intent === "audio" ? intent : "unknown"
        expiresAtMs = expiry

        // Keep the banner for the complete advertised ring lifetime, not a
        // fixed UI timeout. The event expiry also bounds stale push alerts.
        expiryTimer.stop()
        if (expiresAtMs > 0) {
            expiryTimer.interval = Math.max(1, expiresAtMs - Date.now())
            expiryTimer.start()
        }
        alertRequested()
    }

    function clear() {
        expiryTimer.stop()
        caller = ""
        avatarUrl = ""
        roomId = ""
        eventId = ""
        callIntent = "unknown"
        expiresAtMs = 0
    }


    Timer {
        id: expiryTimer
        repeat: false
        onTriggered: {
            root.callExpired(root.roomId, root.eventId)
            root.clear()
        }
    }

    Rectangle {
        id: banner
        anchors.left: parent.left
        anchors.right: parent.right
        height: contentColumn.implicitHeight + units.gu(3)
        radius: units.gu(1)
        color: root.themeManager ? root.themeManager.values["call.banner_background"] : "#263B4A"
        border.width: units.dp(1)
        border.color: root.themeManager ? root.themeManager.values["call.banner_border"] : "#4E819E"

        Column {
            id: contentColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: units.gu(1.5)
            spacing: units.gu(1)

            Row {
                width: parent.width
                spacing: units.gu(1.5)

                Rectangle {
                    width: units.gu(7)
                    height: units.gu(7)
                    radius: width / 2
                    // Keep the fallback distinct from light theme surfaces;
                    // the caller initial must remain legible while the avatar loads
                    // or when the homeserver has no avatar for this user.
                    color: root.themeManager
                        ? (root.themeManager.values["call.banner_background"] || "#405766")
                        : "#405766"
                    clip: true

                    Image {
                        id: incomingAvatarImage
                        anchors.fill: parent
                        anchors.margins: units.gu(0.15)
                        source: root.avatarUrl
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        smooth: true
                        visible: false

                        onStatusChanged: {
                            console.info(
                                "ASTRO_CALL_AVATAR: banner image status",
                                "eventId:", root.eventId,
                                "status:", status,
                                "sourceSet:", source !== ""
                            )
                        }
                    }

                    // Match the established RoomNavigator avatar renderer:
                    // mask the Image itself, using its exact dimensions. This
                    // avoids the banner's previous parent-sized mask geometry.
                    OpacityMask {
                        anchors.fill: incomingAvatarImage
                        source: incomingAvatarImage
                        maskSource: Rectangle {
                            width: incomingAvatarImage.width
                            height: incomingAvatarImage.height
                            radius: width / 2
                            color: "white"
                        }
                        visible: root.avatarUrl !== "" &&
                                 incomingAvatarImage.status === Image.Ready
                    }
                    Label {
                        anchors.centerIn: parent
                        visible: root.avatarUrl === "" ||
                                 incomingAvatarImage.status !== Image.Ready
                        text: root.caller.length > 0 ? root.caller.charAt(0).toUpperCase() : "?"
                        color: root.themeManager ? root.themeManager.values["call.banner_text"] : "#FFFFFF"
                        fontSize: "x-large"
                    }
                }

                Column {
                    width: parent.width - units.gu(8.5)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: units.gu(0.5)

                    Label {
                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                        width: parent.width
                        text: root.callIntent === "video" ? "Incoming video call" :
                            (root.callIntent === "audio" ? "Incoming voice call" : "Incoming call")
                        color: root.themeManager ? root.themeManager.values["call.banner_text"] : "#FFFFFF"
                        font.bold: true
                        fontSize: "large"
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }

                    Label {
                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                        width: parent.width
                        text: root.caller
                        color: root.themeManager ? root.themeManager.values["call.banner_secondary_text"] : "#D5E5EE"
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                }
            }

            Row {
                spacing: units.gu(1)

                Button {
                    text: qsTranslate("IncomingCallBanner", "Join")
                    color: root.themeManager && root.themeManager.values["call.action_success"] ? root.themeManager.values["call.action_success"] : "#0E8420"
                    onClicked: {
                        root.acceptRequested(root.roomId, root.eventId)
                        root.clear()
                    }
                }

                Button {
                    text: qsTranslate("IncomingCallBanner", "Decline")
                    color: root.themeManager && root.themeManager.values["call.action_danger"] ? root.themeManager.values["call.action_danger"] : "#D40000"
                    onClicked: {
                        root.declineRequested(root.roomId, root.eventId)
                        root.clear()
                    }
                }

                Button {
                    text: qsTranslate("IncomingCallBanner", "Dismiss")
                    onClicked: {
                        root.dismissRequested(root.roomId, root.eventId)
                        root.clear()
                    }
                }
            }
        }
    }
}
