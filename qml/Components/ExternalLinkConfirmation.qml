import QtQuick 2.12
import Lomiri.Components 1.3

Item {
    id: root

    property var themeManager
    property string pendingUrl: ""
    readonly property color panelColor: themeManager ? themeManager.values["background.surface"] : "#1B2935"
    readonly property color primaryText: themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color secondaryText: themeManager ? themeManager.values["text.secondary"] : "#A8B7C5"
    readonly property color accentColor: themeManager ? themeManager.values["components.accent"] : "#A78BFA"

    signal confirmed(string url)

    function request(url) {
        var candidate = String(url || "").trim()
        if (!/^https?:\/\//i.test(candidate))
            return
        pendingUrl = candidate
        visible = true
    }

    anchors.fill: parent
    visible: false
    z: 10000

    Rectangle {
        anchors.fill: parent
        color: "#99000000"
        MouseArea { anchors.fill: parent }
    }

    Rectangle {
        width: Math.min(parent.width - units.gu(6), units.gu(58))
        height: confirmationContent.implicitHeight + units.gu(6)
        anchors.centerIn: parent
        radius: units.gu(2)
        color: root.panelColor
        border.width: 1
        border.color: root.accentColor

        Column {
            id: confirmationContent
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: units.gu(3)
            spacing: units.gu(2)

            Text {
                width: parent.width
                text: qsTranslate("ExternalLinkConfirmation", "Open external link?")
                color: root.primaryText
                font.pixelSize: units.gu(2.3)
                font.bold: true
                wrapMode: Text.WordWrap
            }

            Text {
                width: parent.width
                text: qsTranslate("ExternalLinkConfirmation", "Astro will open this link outside the app. Only continue if you trust the destination.")
                color: root.secondaryText
                font.pixelSize: units.gu(1.6)
                wrapMode: Text.WordWrap
            }

            Text {
                width: parent.width
                text: root.pendingUrl
                color: root.accentColor
                font.pixelSize: units.gu(1.4)
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 4
                elide: Text.ElideMiddle
            }

            Row {
                width: parent.width
                spacing: units.gu(1)

                Button {
                    width: (parent.width - units.gu(1)) / 2
                    text: qsTranslate("ExternalLinkConfirmation", "Cancel")
                    onClicked: {
                        root.visible = false
                        root.pendingUrl = ""
                    }
                }

                Button {
                    width: (parent.width - units.gu(1)) / 2
                    text: qsTranslate("ExternalLinkConfirmation", "Open link")
                    color: root.accentColor
                    onClicked: {
                        var destination = root.pendingUrl
                        root.visible = false
                        root.pendingUrl = ""
                        root.confirmed(destination)
                    }
                }
            }
        }
    }
}
