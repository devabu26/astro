import QtQuick 2.7
import Lomiri.Components 1.3

Item {
    id: root


    // Boolean state
    property bool busy: false
    property bool isOutgoing: false

    // String state
    property string errorMessage: ""
    property string flowId: ""
    property string roomId: ""
    property string userId: ""
    property string verificationState: "request"

    // Object and collection references
    property var emojis: []
    property var themeManager

    anchors.fill: parent
    visible: false
    z: 1000

    signal acceptRequested(string userId, string flowId)
    signal cancelRequested(string userId, string flowId)
    signal confirmRequested(string userId, string flowId)
    signal mismatchRequested(string userId, string flowId)

    function showRequest(user, flow, room) {
        userId = user
        flowId = flow
        roomId = room || ""
        isOutgoing = false

        verificationState = "request"
        emojis = []
        busy = false
        errorMessage = ""

        visible = true
    }

    function showOutgoingRequest(user, flow) {
        userId = user
        flowId = flow
        roomId = ""
        isOutgoing = true

        verificationState = "outgoing_waiting"
        emojis = []
        busy = false
        errorMessage = ""

        visible = true
    }

    function updateVerificationState(state, emojiList) {
        verificationState = state
        emojis = emojiList || []
        busy = false
        errorMessage = ""

        if (state === "done" || state === "cancelled") {
            busy = false
        }
    }

    function showError(message) {
        busy = false
        errorMessage = message
    }

    function closeDialog() {
        visible = false
        busy = false
        errorMessage = ""
        emojis = []
        verificationState = "request"
        isOutgoing = false
    }

    // Dark background overlay
    Rectangle {
        anchors.fill: parent
        color: root.themeManager ? root.themeManager.values["overlay.scrim"] : "#99000000"

        MouseArea {
            anchors.fill: parent
            onClicked: {
                // Prevent clicks passing through to the chat.
            }
        }
    }

    // Main verification panel
    Rectangle {
        id: panel

        anchors.centerIn: parent

        width: Math.min(
            parent.width - units.gu(4),
            units.gu(42)
        )

        height: Math.min(
            contentColumn.height + units.gu(4),
            parent.height - units.gu(6)
        )

        radius: units.gu(1)
        color: root.themeManager ? root.themeManager.values["verification.panel_background"] : "#1B2935"

        Column {
            id: contentColumn

            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                margins: units.gu(2)
            }

            spacing: units.gu(1.5)

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width

                text: qsTranslate("DeviceVerificationDialog", "Verify device")
                color: root.themeManager ? root.themeManager.values["verification.primary_text"] : "#FFFFFF"

                font.pixelSize: units.gu(2.5)
                font.bold: true

                horizontalAlignment: Text.AlignHCenter
            }

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width

                text: root.isOutgoing
                      ? "Verify another session belonging to:"
                      : "Verify that this device belongs to:"
                color: root.themeManager ? root.themeManager.values["verification.secondary_text"] : "#B8C7D3"

                font.pixelSize: units.gu(1.6)
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
            }

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width

                text: root.userId
                color: root.themeManager ? root.themeManager.values["verification.identity"] : "#80B9E8"

                font.pixelSize: units.gu(1.7)
                font.bold: true

                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
            }

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width

                visible: root.roomId !== ""

                text: qsTranslate("DeviceVerificationDialog", "Room verification request")
                color: root.themeManager ? root.themeManager.values["verification.muted"] : "#9AABBA"

                font.pixelSize: units.gu(1.4)
                horizontalAlignment: Text.AlignHCenter
            }

            Rectangle {
                width: parent.width
                height: 1
                color: root.themeManager ? root.themeManager.values["verification.panel_border"] : "#405361"
            }

            // Incoming request
            Column {
                width: parent.width
                spacing: units.gu(1)

                visible: root.verificationState === "request" &&
                         !root.isOutgoing

                Text {
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    width: parent.width

                    text: qsTranslate("DeviceVerificationDialog", "This device wants to verify your session.")

                    color: root.themeManager ? root.themeManager.values["verification.primary_text"] : "#FFFFFF"
                    font.pixelSize: units.gu(1.7)

                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                }

                Text {
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    width: parent.width

                    text: qsTranslate("DeviceVerificationDialog", "Accept only if you recognise this verification request.")

                    color: root.themeManager ? root.themeManager.values["verification.secondary_text"] : "#B8C7D3"
                    font.pixelSize: units.gu(1.4)

                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                }

                Row {
                    width: parent.width
                    spacing: units.gu(1)

                    Button {
                        width: (parent.width - units.gu(1)) / 2

                        text: qsTranslate("DeviceVerificationDialog", "Reject")
                        color: root.themeManager ? root.themeManager.values["verification.danger_background"] : "#703B43"
                        enabled: !root.busy

                        onClicked: {
                            root.busy = true
                            root.cancelRequested(
                                root.userId,
                                root.flowId
                            )
                        }
                    }

                    Button {
                        width: (parent.width - units.gu(1)) / 2

                        text: qsTranslate("DeviceVerificationDialog", "Accept")
                        color: root.themeManager ? root.themeManager.values["verification.success_background"] : "#287A55"
                        enabled: !root.busy

                        onClicked: {
                            root.busy = true
                            root.acceptRequested(
                                root.userId,
                                root.flowId
                            )
                        }
                    }
                }
            }

            // Waiting for the other device
            Column {
                width: parent.width
                spacing: units.gu(1)

                visible:
                    root.verificationState === "outgoing_waiting" ||
                    root.verificationState === "started" ||
                    root.verificationState === "accepted" ||
                    root.verificationState === "created"

                Text {
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    width: parent.width

                    text: qsTranslate("DeviceVerificationDialog", "Waiting for the other device…")
                    color: root.themeManager ? root.themeManager.values["verification.primary_text"] : "#FFFFFF"

                    font.pixelSize: units.gu(1.7)
                    horizontalAlignment: Text.AlignHCenter
                }

                LoadingIndicator {
                    themeManager: root.themeManager
                    width: parent.width
                    height: units.gu(7)

                    active: root.visible
                    label: qsTranslate("DeviceVerificationDialog", "Establishing secure verification")
                }
            }

            // SAS emoji comparison
            Column {
                width: parent.width
                spacing: units.gu(1)

                visible:
                    root.verificationState === "keys_exchanged" ||
                    root.verificationState === "confirmed"

                Text {
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    width: parent.width

                    text: qsTranslate("DeviceVerificationDialog", "Compare these emoji")
                    color: root.themeManager ? root.themeManager.values["verification.primary_text"] : "#FFFFFF"

                    font.pixelSize: units.gu(2)
                    font.bold: true

                    horizontalAlignment: Text.AlignHCenter
                }

                Text {
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    width: parent.width

                    text: qsTranslate("DeviceVerificationDialog", "Check that the emoji appear in the same order on both devices.")

                    color: root.themeManager ? root.themeManager.values["verification.secondary_text"] : "#B8C7D3"
                    font.pixelSize: units.gu(1.4)

                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                }

                Grid {
                    width: parent.width

                    columns: 4
                    spacing: units.gu(1)

                    Repeater {
                        model: root.emojis

                        delegate: Column {
                            width: (parent.width - units.gu(3)) / 4
                            spacing: units.gu(0.3)

                            Text {
                                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                width: parent.width

                                text: modelData.symbol || ""
                                color: root.themeManager ? root.themeManager.values["verification.primary_text"] : "#FFFFFF"

                                font.pixelSize: units.gu(4)

                                horizontalAlignment: Text.AlignHCenter
                            }

                            Text {
                                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                width: parent.width

                                text: modelData.description || ""
                                color: root.themeManager ? root.themeManager.values["verification.secondary_text"] : "#B8C7D3"

                                font.pixelSize: units.gu(1.1)

                                wrapMode: Text.Wrap
                                horizontalAlignment: Text.AlignHCenter
                            }
                        }
                    }
                }

                Text {
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    width: parent.width

                    visible: root.verificationState === "confirmed"

                    text: qsTranslate("DeviceVerificationDialog", "Waiting for verification to finish…")
                    color: root.themeManager ? root.themeManager.values["verification.identity"] : "#80B9E8"

                    font.pixelSize: units.gu(1.5)
                    horizontalAlignment: Text.AlignHCenter
                }

                Row {
                    width: parent.width
                    spacing: units.gu(1)

                    visible: root.verificationState === "keys_exchanged"

                    Button {
                        width: (parent.width - units.gu(1)) / 2

                        text: qsTranslate("DeviceVerificationDialog", "Not a match")
                        color: root.themeManager ? root.themeManager.values["verification.danger_background"] : "#703B43"
                        enabled: !root.busy

                        onClicked: {
                            root.busy = true
                            root.mismatchRequested(
                                root.userId,
                                root.flowId
                            )
                        }
                    }

                    Button {
                        width: (parent.width - units.gu(1)) / 2

                        text: qsTranslate("DeviceVerificationDialog", "They match")
                        color: root.themeManager ? root.themeManager.values["verification.success_background"] : "#287A55"
                        enabled: !root.busy

                        onClicked: {
                            root.busy = true
                            root.confirmRequested(
                                root.userId,
                                root.flowId
                            )
                        }
                    }
                }
            }

            // Successful verification
            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width

                visible: root.verificationState === "done"

                text: qsTranslate("DeviceVerificationDialog", "✓  Device successfully verified")
                color: root.themeManager ? root.themeManager.values["verification.success_text"] : "#70D69B"

                font.pixelSize: units.gu(1.8)
                font.bold: true

                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
            }


            // Cancelled verification
            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width

                visible:
                    root.verificationState === "cancelled" ||
                    root.verificationState === "mismatched"

                text: root.verificationState === "mismatched"
                    ? "Verification rejected: the emoji did not match."
                    : "Verification was cancelled."

                color: root.themeManager ? root.themeManager.values["verification.warning_text"] : "#E59A9A"

                font.pixelSize: units.gu(1.7)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
            }


            // Error message
            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width

                visible: root.errorMessage !== ""

                text: root.errorMessage
                color: root.themeManager ? root.themeManager.values["verification.error_text"] : "#FF8585"

                font.pixelSize: units.gu(1.4)
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
            }

            // Busy indicator
            LoadingIndicator {
                themeManager: root.themeManager
                width: parent.width
                height: units.gu(6)

                visible: root.busy
                active: root.busy

                label: qsTranslate("DeviceVerificationDialog", "Please wait…")
            }

            // Close / cancel button
            Button {
                width: parent.width

                text: root.verificationState === "done" ||
                    root.verificationState === "cancelled" ||
                    root.verificationState === "mismatched"
                    ? "Close" : "Cancel"

                onClicked: {
                    if (root.verificationState === "done" ||
                        root.verificationState === "cancelled" ||
                        root.verificationState === "mismatched") {
                        root.closeDialog()
                    } else if (!root.busy) {
                        root.busy = true

                        root.cancelRequested(
                            root.userId,
                            root.flowId
                        )
                    }
                }
            }
        }
    }
}