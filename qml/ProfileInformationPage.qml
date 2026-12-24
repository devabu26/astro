import QtQuick 2.15
import Lomiri.Components 1.3
import "Components"

Item {
    id: root
    property string userId: ""
    property string userName: ""
    property string avatarUrl: ""
    property var backend
    property var roomCandidates: []
    property var themeManager
    signal backRequested()

    readonly property string fontFamily: themeManager
        ? themeManager.values["text.font_family"] : "Ubuntu"
    readonly property real textScale: themeManager
        ? themeManager.values["text.body_size"] / 1.8 : 1.0
    readonly property color primaryText: themeManager
        ? themeManager.values["text.primary"] : "white"
    readonly property color secondaryText: themeManager
        ? themeManager.values["text.secondary"] : "#AAB7C2"
    readonly property color surface: themeManager
        ? themeManager.values["background.surface_raised"] : "#223342"
    readonly property color pageColor: themeManager
        ? themeManager.values["background.page"] : "#101820"
    readonly property color cardBorder: themeManager
        ? themeManager.values["components.border"] : "#30414E"

    Rectangle { anchors.fill: parent; color: root.pageColor }

    Column {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            width: parent.width
            height: units.gu(8)
            color: root.themeManager
                ? root.themeManager.values["header.background"] : "#1B2935"

            Row {
                anchors.fill: parent
                anchors.leftMargin: units.gu(2)
                spacing: units.gu(2)

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: units.gu(5)
                    height: width
                    radius: width / 2
                    color: root.surface
                    Text {
                        anchors.centerIn: parent
                        text: "‹"
                        color: root.primaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(3 * root.textScale)
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.backRequested()
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTranslate("ProfileInformationPage", "Profile")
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

            // Keep the profile header fixed while allowing long profile
            // sections, including Shared Rooms, to scroll independently.
            Flickable {
                anchors.fill: parent
                clip: true
                contentWidth: width
                contentHeight: profileContent.height + units.gu(6)
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: profileContent
                    x: (parent.width - width) / 2
                    y: units.gu(3)
                    width: Math.min(parent.width - units.gu(6), units.gu(36))
                    spacing: units.gu(2)

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: units.gu(16)
                    height: width
                    radius: width / 2
                    color: root.surface
                    border.color: root.cardBorder
                    border.width: units.gu(0.25)
                    clip: true

                    Text {
                        anchors.centerIn: parent
                        text: (root.userName || root.userId || "?").charAt(0).toUpperCase()
                        color: root.primaryText
                        font.family: root.fontFamily
                        font.bold: true
                        font.pixelSize: units.gu(8)
                        visible: profileAvatar.status !== Image.Ready
                    }

                    Image {
                        id: profileAvatar
                        anchors.fill: parent
                        source: root.avatarUrl
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        visible: status === Image.Ready
                    }
                }

                Text {
                    width: parent.width
                    text: root.userName || root.userId || "Unknown user"
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    color: root.primaryText
                    font.family: root.themeManager
                        ? (root.themeManager.values["text.heading_font_family"] || root.fontFamily)
                        : root.fontFamily
                    font.pixelSize: units.gu(2.5 * root.textScale)
                    font.bold: true
                }

                Column {
                    width: parent.width
                    spacing: units.gu(0.75)

                    Text {
                        text: qsTranslate("ProfileInformationPage", "MATRIX ID")
                        color: root.secondaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(1.35 * root.textScale)
                        font.bold: true
                    }

                    Rectangle {
                        width: parent.width
                        height: matrixIdText.implicitHeight + units.gu(2.5)
                        radius: units.gu(1.1)
                        color: root.surface
                        border.color: root.cardBorder
                        border.width: units.gu(0.1)

                        TextEdit {
                            id: matrixIdText
                            anchors.fill: parent
                            anchors.margins: units.gu(1.25)
                            text: root.userId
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
                        text: qsTranslate("ProfileInformationPage", "Your unique Matrix account identifier. Long-press or select the text to copy it.")
                        color: root.secondaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(1.35 * root.textScale)
                        wrapMode: Text.Wrap
                    }
                }

                    SharedRoomsDropdown {
                        width: parent.width
                        userId: root.userId
                        backend: root.backend
                        roomCandidates: root.roomCandidates
                        themeManager: root.themeManager
                    }
                }
            }
        }
    }
}
