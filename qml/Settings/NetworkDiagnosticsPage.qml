import QtQuick 2.7
import Lomiri.Components 1.3

Flickable {
    id: root
    property var backend
    property var themeManager
    readonly property var diagnostics: backend ? backend.networkDiagnostics : null

    readonly property color panelColor: themeManager ? themeManager.values["background.surface"] : "#1B2935"
    readonly property color raisedColor: themeManager ? themeManager.values["background.surface_raised"] : "#223342"
    readonly property color accentColor: themeManager ? themeManager.values["components.accent"] : "#A78BFA"
    readonly property color primaryText: themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color secondaryText: themeManager ? themeManager.values["text.secondary"] : "#A8B7C5"
    readonly property color borderColor: themeManager ? themeManager.values["components.border"] : "#30414E"
    readonly property string fontFamily: themeManager ? themeManager.values["text.font_family"] : "Ubuntu"
    readonly property real bodySize: themeManager ? themeManager.values["text.body_size"] : 1.8
    readonly property real smallSize: themeManager ? themeManager.values["text.small_size"] : 1.3

    contentWidth: width
    contentHeight: contentColumn.implicitHeight + units.gu(2)
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    function connectionLabel(value) {
        switch (value) {
        case "wifi": return "Wi-Fi"
        case "cellular": return "Mobile data"
        case "ethernet": return "Ethernet"
        case "bluetooth": return "Bluetooth"
        case "wimax": return "WiMAX"
        case "unknown": return "Unknown"
        default: return value || "Unknown"
        }
    }

    Column {
        id: contentColumn
        width: root.width
        spacing: units.gu(1.5)

        Text {
            width: parent.width
            text: "NETWORK STATUS"
            color: root.accentColor
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.35)
            font.bold: true
        }

        Rectangle {
            width: parent.width
            height: statusColumn.implicitHeight + units.gu(3)
            radius: units.gu(1.5)
            color: root.panelColor
            border.color: root.borderColor
            border.width: units.gu(0.1)
            Column {
                id: statusColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: units.gu(1.5)
                spacing: units.gu(0.8)
                Row {
                    width: parent.width
                    spacing: units.gu(1)
                    Rectangle {
                        width: units.gu(1.4)
                        height: width
                        radius: width / 2
                        anchors.verticalCenter: parent.verticalCenter
                        color: root.diagnostics && root.diagnostics.networkAvailable ? "#35B779" : "#D95D5D"
                    }
                    Text {
                        width: parent.width - units.gu(3)
                        text: root.diagnostics ? (root.diagnostics.networkAvailable ? "Network available" : "Network unavailable") : "Network status unavailable"
                        color: root.primaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(2)
                        font.bold: true
                        wrapMode: Text.WordWrap
                    }
                }
                Text {
                    width: parent.width
                    text: root.diagnostics
                        ? "Detected connection: " + root.connectionLabel(root.diagnostics.connectionType)
                          + (root.diagnostics.platformStatus
                             && root.diagnostics.platformStatus !== "not-applicable"
                             ? "\\nLomiri connectivity: " + root.diagnostics.platformStatus
                             : "")
                        : "The network diagnostics service is not available."
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.bodySize)
                    wrapMode: Text.WordWrap
                }
            }
        }

        Text {
            width: parent.width
            text: "CONNECTION DETAILS"
            color: root.accentColor
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.35)
            font.bold: true
        }

        Rectangle {
            width: parent.width
            height: detailsColumn.implicitHeight + units.gu(3)
            radius: units.gu(1.5)
            color: root.panelColor
            border.color: root.borderColor
            border.width: units.gu(0.1)
            Column {
                id: detailsColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: units.gu(1.5)
                spacing: units.gu(1.2)
                Column {
                    width: parent.width
                    spacing: units.gu(0.3)
                    Text {
                        text: "Connection type"
                        color: root.secondaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(root.smallSize)
                    }
                    Text {
                        width: parent.width
                        text: root.diagnostics ? root.connectionLabel(root.diagnostics.connectionType) : "Unavailable"
                        color: root.primaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(root.bodySize)
                        font.bold: true
                        wrapMode: Text.WordWrap
                    }
                }
                Rectangle {
                    width: parent.width
                    height: units.gu(0.1)
                    color: root.borderColor
                }
                Column {
                    width: parent.width
                    spacing: units.gu(0.3)
                    Text {
                        text: "Active network bearers"
                        color: root.secondaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(root.smallSize)
                    }
                    Text {
                        width: parent.width
                        text: root.diagnostics ? root.diagnostics.activeBearers : "Unavailable"
                        color: root.primaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(root.bodySize)
                        wrapMode: Text.WordWrap
                    }
                }
            }
        }

        Text {
            width: parent.width
            text: "DIAGNOSTIC SUMMARY"
            color: root.accentColor
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.35)
            font.bold: true
        }

        Rectangle {
            width: parent.width
            height: summaryText.implicitHeight + units.gu(3)
            radius: units.gu(1.5)
            color: root.raisedColor
            border.color: root.borderColor
            border.width: units.gu(0.1)
            Text {
                id: summaryText
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: units.gu(1.5)
                text: root.diagnostics ? root.diagnostics.summary : "No diagnostic information is available."
                color: root.secondaryText
                font.family: "monospace"
                font.pixelSize: units.gu(root.smallSize)
                wrapMode: Text.WrapAnywhere
            }
        }

        Text {
            width: parent.width
            text: "On Ubuntu Touch, overall Internet connectivity comes from Lomiri's system connectivity service. Qt bearer details are shown separately and may be unavailable on this platform. On desktop Linux, the Qt bearer manager remains the connectivity source."
            color: root.secondaryText
            font.family: root.fontFamily
            font.pixelSize: units.gu(root.smallSize)
            wrapMode: Text.WordWrap
        }
    }
}