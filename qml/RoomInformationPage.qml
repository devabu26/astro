import QtQuick 2.15
import Lomiri.Components 1.3

Item {
    id: root
    property string avatarUrl: ""
    property string roomName: ""
    property var themeManager
    signal backRequested()

    readonly property string fontFamily: themeManager ? themeManager.values["text.font_family"] : "Ubuntu"
    readonly property real textScale: themeManager ? themeManager.values["text.body_size"] / 1.8 : 1.0

    Rectangle {
        anchors.fill: parent
        color: root.themeManager ? root.themeManager.values["background.page"] : "#101820"
    }

    Rectangle {
        anchors.top: parent.top
        width: parent.width
        height: units.gu(8)
        color: root.themeManager ? root.themeManager.values["header.background"] : "#1B2935"

        Rectangle {
            anchors.left: parent.left
            anchors.leftMargin: units.gu(2)
            anchors.verticalCenter: parent.verticalCenter
            width: units.gu(5)
            height: units.gu(5)
            radius: units.gu(2.5)
            color: backMouse.pressed
                ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82")
                : (root.themeManager ? root.themeManager.values["background.surface_raised"] : "#223342")

            Text {
                anchors.centerIn: parent
                text: "‹"
                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                font.family: root.fontFamily
                font.pixelSize: units.gu(3 * root.textScale)
            }

            MouseArea {
                id: backMouse
                anchors.fill: parent
                onClicked: root.backRequested()
            }
        }
    }

    Column {
        anchors.centerIn: parent
        width: Math.min(parent.width - units.gu(6), units.gu(36))
        spacing: units.gu(2)

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: units.gu(18)
            height: width
            radius: width / 2
            color: root.themeManager ? root.themeManager.values["navigation.avatar_background"] : "#536879"
            clip: true

            Text {
                anchors.centerIn: parent
                text: root.roomName.length > 0 ? root.roomName.charAt(0).toUpperCase() : "#"
                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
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
        }

        Text {
            width: parent.width
            text: root.roomName
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
            font.family: root.themeManager
                ? (root.themeManager.values["text.heading_font_family"] || root.themeManager.values["text.font_family"])
                : "Ubuntu"
            font.pixelSize: units.gu(2.5 * root.textScale)
            font.bold: true
        }
    }
}
