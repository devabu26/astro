import QtQuick 2.7
import Lomiri.Components 1.3

Item {
    id: root


    // Boolean state
    property bool actionPending: false
    property bool expanded: false
    property bool pendingMembershipValue: false

    // String state
    property string actionError: ""
    property string roomId: ""

    // Object and collection references
    property var avatarCache: ({})
    property var backend
    property var callState: ({})
    property var membershipOverride: null
    property var memberships: []
    property var participants: uniqueParticipants()
    property var themeManager

    signal joinCallRequested()


    readonly property bool joinedByMe:
        membershipOverride === null
            ? callState.joinedByMe === true
            : membershipOverride === true

    function performRtcAction() {
        if (actionPending || !backend || !roomId)
            return

        actionError = ""
        pendingMembershipValue = !joinedByMe
        actionPending = true

        if (joinedByMe)
            backend.leaveRtcRoom(roomId)
        else
            backend.joinRtcRoom(roomId)
    }

    onRoomIdChanged: {
        actionPending = false
        pendingMembershipValue = false
        membershipOverride = null
        actionError = ""
        expanded = false
    }

    onCallStateChanged: {
        if (membershipOverride !== null &&
                callState.joinedByMe === (membershipOverride === true))
            membershipOverride = null
    }

    Connections {
        target: root.backend
        ignoreUnknownSignals: true

        onMatrixRtcActionFinished: {
            if (roomId !== root.roomId || !root.actionPending)
                return

            root.actionPending = false
            root.actionError = error || ""

            if (root.actionError.length > 0) {
                root.membershipOverride = null
                root.expanded = true
            } else {
                root.membershipOverride =
                    root.callState.joinedByMe === root.pendingMembershipValue
                        ? null : root.pendingMembershipValue
            }
        }
    }

    function uniqueParticipants() {
        var result = []
        var seen = ({})

        for (var i = 0; i < memberships.length; i++) {
            var item = memberships[i]
            var sender = item.sender || ""

            if (!sender || seen[sender])
                continue

            seen[sender] = true
            result.push(item)
        }

        return result
    }

    height: participants.length === 0 &&
            !(backend && roomId.length > 0) && !joinedByMe
            ? 0
            : expanded
              ? units.gu(16) +
                Math.min(units.gu(25),
                         participants.length * units.gu(5)) +
                (actionError.length > 0 ? units.gu(3) : 0)
              : units.gu(4)

    visible: participants.length > 0 ||
             (backend && roomId.length > 0) || joinedByMe
    clip: true

    Rectangle {
        anchors.fill: parent
        color: root.themeManager ? root.themeManager.values["call.participant_background"] : "#1B2935"
    }

    Row {
        id: participantStrip

        x: units.gu(2)
        y: 0
        height: units.gu(4)
        spacing: -units.gu(0.8)

        Repeater {
            model: Math.min(root.participants.length, 7)

            delegate: Rectangle {
                width: units.gu(3.2)
                height: units.gu(3.2)
                radius: width / 2
                color: root.themeManager ? root.themeManager.values["call.action_background"] : "#426B8A"
                border.width: units.gu(0.2)
                border.color: root.themeManager ? root.themeManager.values["call.participant_background"] : "#1B2935"
                clip: true

                property var participant: root.participants[index]
                property string name:
                    participant.display_name || participant.sender || "?"

                Text {
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    anchors.centerIn: parent
                    text: parent.name.length
                          ? parent.name.charAt(0).toUpperCase()
                          : "?"
                    color: root.themeManager ? root.themeManager.values["call.participant_text"] : "#FFFFFF"
                    font.bold: true
                    font.pixelSize: units.gu(1.4)
                }

                Image {
                    anchors.fill: parent
                    source: root.avatarCache[parent.participant.avatar_url || ""] || ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                    visible: status === Image.Ready
                }
            }
        }

        Rectangle {
            visible: root.participants.length > 7
            width: units.gu(3.2)
            height: units.gu(3.2)
            radius: width / 2
            color: root.themeManager ? root.themeManager.values["call.participant_border"] : "#354B5B"
            border.width: units.gu(0.2)
            border.color: root.themeManager ? root.themeManager.values["call.participant_background"] : "#1B2935"

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                anchors.centerIn: parent
                text: "+" + (root.participants.length - 7)
                color: root.themeManager ? root.themeManager.values["call.participant_text"] : "#FFFFFF"
                font.pixelSize: units.gu(1.2)
                font.bold: true
            }
        }

        Text {
            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
            height: units.gu(3.2)
            verticalAlignment: Text.AlignVCenter
            leftPadding: units.gu(1)
            text: root.participants.length +
                  (root.participants.length === 1
                   ? " in call" : " in call")
            color: root.themeManager ? root.themeManager.values["call.participant_secondary_text"] : "#C5D3DC"
            font.pixelSize: units.gu(1.4)
        }
    }

    MouseArea {
        anchors.fill: parent
        z: 1
        onClicked: root.expanded = !root.expanded
    }

    Rectangle {
        id: participantPanel

        x: units.gu(1)
        y: units.gu(4)
        width: parent.width - units.gu(2)
        height: parent.height - units.gu(4)

        radius: units.gu(1)
        color: root.themeManager ? root.themeManager.values["call.banner_background"] : "#263B4A"
        visible: root.expanded
        z: 2

        Column {
            anchors.fill: parent
            spacing: 0

            Row {
                width: parent.width
                height: units.gu(3)

                Text {
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: units.gu(1)
                    text: qsTranslate("RtcParticipants", "People in this call")
                    color: root.themeManager ? root.themeManager.values["call.participant_text"] : "#FFFFFF"
                    font.bold: true
                    font.pixelSize: units.gu(1.5)
                }

                Item {
                    width: parent.width -
                           units.gu(18)
                    height: 1
                }

                Text {
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    anchors.verticalCenter: parent.verticalCenter
                    text: "×"
                    color: root.themeManager ? root.themeManager.values["call.participant_secondary_text"] : "#C5D3DC"
                    font.pixelSize: units.gu(2.5)
                }
            }

            Rectangle {
                width: parent.width
                height: units.gu(4)
                radius: units.gu(0.5)
                color: root.joinedByMe ? root.themeManager ? root.themeManager.values["call.action_success"] : "#315D48" : root.themeManager ? root.themeManager.values["call.action_active"] : "#31516A"

                Text {
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    anchors.centerIn: parent
                    text: root.actionPending
                          ? "Updating call presence..."
                          : root.joinedByMe
                            ? "Leave Call"
                            : "Join Call"
                    color: root.themeManager ? root.themeManager.values["call.participant_text"] : "#FFFFFF"
                    font.pixelSize: units.gu(1.4)
                    font.bold: true
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: !root.actionPending &&
                             !!root.backend && root.roomId.length > 0
                    onClicked: {
                        if (root.joinedByMe)
                            root.performRtcAction()
                        else
                            root.joinCallRequested()
                    }
                }
            }

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width
                height: root.actionError.length > 0
                       ? units.gu(3) : 0
                visible: root.actionError.length > 0
                text: root.actionError
                color: root.themeManager ? root.themeManager.values["call.status_error"] : "#FF8585"
                font.pixelSize: units.gu(1.15)
                wrapMode: Text.WordWrap
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }

            ListView {
                id: participantList

                width: parent.width
                height: parent.height -
                        units.gu(7) -
                        (root.actionError.length > 0 ? units.gu(3) : 0)
                clip: true
                model: root.participants
                spacing: 0

                delegate: Row {
                    width: participantList.width
                    height: units.gu(5)
                    spacing: units.gu(1)

                    property var participant: modelData
                    property string name:
                        participant.display_name ||
                        participant.sender || "Unknown participant"

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: units.gu(3.5)
                        height: units.gu(3.5)
                        radius: width / 2
                        color: root.themeManager ? root.themeManager.values["call.action_background"] : "#426B8A"
                        clip: true

                        Text {
                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                            anchors.centerIn: parent
                            text: parent.parent.name.charAt(0).toUpperCase()
                            color: root.themeManager ? root.themeManager.values["call.participant_text"] : "#FFFFFF"
                            font.bold: true
                        }

                        Image {
                            anchors.fill: parent
                            source: root.avatarCache[parent.parent.participant.avatar_url || ""] || ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            visible: status === Image.Ready
                        }
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - units.gu(5)
                        spacing: units.gu(0.2)

                        Text {
                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                            width: parent.width
                            text: parent.parent.name
                            color: root.themeManager ? root.themeManager.values["call.participant_text"] : "#FFFFFF"
                            font.pixelSize: units.gu(1.5)
                            elide: Text.ElideRight
                        }

                        Text {
                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                            width: parent.width
                            text: parent.parent.participant.origin &&
                                  parent.parent.participant.origin.claimed
                                  ? "Device: " +
                                    (parent.parent.participant.origin.claimed.device_id || "Unknown")
                                  : parent.parent.participant.sender || ""
                            color: root.themeManager ? root.themeManager.values["call.participant_secondary_text"] : "#C5D3DC"
                            font.pixelSize: units.gu(1.1)
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }
}
