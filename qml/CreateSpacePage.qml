import QtQuick 2.7
import Lomiri.Components 1.3

Item {
    id: root

    property var themeManager

    signal backRequested()

    readonly property color pageColour:
        themeManager ? themeManager.values["background.page"] : "#101820"
    readonly property color headerColour:
        themeManager ? themeManager.values["header.background"] : "#1B2935"
    readonly property color primaryText:
        themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color secondaryText:
        themeManager ? themeManager.values["text.secondary"] : "#A9BAC6"
    readonly property string themeFont:
        themeManager ? themeManager.values["text.font_family"] : "Ubuntu"
    readonly property string themeHeadingFontFamily: themeManager ? (themeManager.values["text.heading_font_family"] || themeManager.values["text.font_family"]) : "Ubuntu"
    readonly property real textScale:
        themeManager ? themeManager.values["text.body_size"] / 1.8 : 1.0

    Rectangle {
        anchors.fill: parent
        color: root.pageColour
    }

    Column {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            width: parent.width
            height: units.gu(8)
            color: root.headerColour

            Row {
                anchors.fill: parent
                anchors.leftMargin: units.gu(1)
                anchors.rightMargin: units.gu(2)
                spacing: units.gu(1)

                Rectangle {
                    width: units.gu(5)
                    height: units.gu(5)
                    anchors.verticalCenter: parent.verticalCenter
                    radius: units.gu(1)
                    color: backMouse.pressed
                           ? (root.themeManager ? root.themeManager.values["background.surface_raised"] : "#40566A")
                           : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: "‹"
                        color: root.themeManager ? root.themeManager.values["header.icon"] : "#F4F6F8"
                        font.family: root.themeFont
                        font.pixelSize: units.gu(3.2 * root.textScale)
                    }

                    MouseArea {
                        id: backMouse
                        anchors.fill: parent
                        onClicked: root.backRequested()
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Create Space"
                    color: root.primaryText
                    font.family: root.themeHeadingFontFamily
                    font.pixelSize: units.gu(2.3 * root.textScale)
                    font.bold: true
                }
            }
        }

        Item {
            width: parent.width
            height: parent.height - units.gu(8)

            Text {
                anchors.centerIn: parent
                width: parent.width - units.gu(6)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: "Create Space\n\nThis page is ready for the Space creation tools."
                color: root.secondaryText
                font.family: root.themeFont
                font.pixelSize: units.gu(1.8 * root.textScale)
                lineHeight: 1.25
            }
        }
    }
}
