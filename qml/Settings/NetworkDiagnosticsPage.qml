import QtQuick 2.7
import Lomiri.Components 1.3

Flickable {
    id: root
    // Real-valued state
    readonly property real bodySize: themeManager ? themeManager.values["text.body_size"] : 1.8
    readonly property real smallSize: themeManager ? themeManager.values["text.small_size"] : 1.3

    // String state
    readonly property string fontFamily: themeManager ? themeManager.values["text.font_family"] : "Ubuntu"

    // Colour values
    readonly property color accentColor: themeManager ? themeManager.values["components.accent"] : "#A78BFA"
    readonly property color borderColor: themeManager ? themeManager.values["components.border"] : "#30414E"
    readonly property color panelColor: themeManager ? themeManager.values["background.surface"] : "#1B2935"
    readonly property color primaryText: themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color raisedColor: themeManager ? themeManager.values["background.surface_raised"] : "#223342"
    readonly property color secondaryText: themeManager ? themeManager.values["text.secondary"] : "#A8B7C5"

    // Object references
    readonly property var diagnostics: backend ? backend.networkDiagnostics : null
    property var backend
    property var themeManager

    contentWidth: width
    contentHeight: contentColumn.implicitHeight + units.gu(2)
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    function connectionLabel(value) {
        switch (value) {
        case "wifi": return qsTranslate("NetworkDiagnosticsPage", "Wi-Fi")
        case "cellular": return qsTranslate("NetworkDiagnosticsPage", "Mobile data")
        case "ethernet": return qsTranslate("NetworkDiagnosticsPage", "Ethernet")
        case "bluetooth": return qsTranslate("NetworkDiagnosticsPage", "Bluetooth")
        case "wimax": return qsTranslate("NetworkDiagnosticsPage", "WiMAX")
        case "unknown": return qsTranslate("NetworkDiagnosticsPage", "Unknown")
        default: return value || qsTranslate("NetworkDiagnosticsPage", "Unknown")
        }
    }

    Column {
        id: contentColumn
        width: root.width
        spacing: units.gu(1.5)

        Text {
            width: parent.width
            text: qsTranslate("NetworkDiagnosticsPage", "NETWORK STATUS")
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
                        text: root.diagnostics ? (root.diagnostics.networkAvailable ? qsTranslate("NetworkDiagnosticsPage", "Network available") : qsTranslate("NetworkDiagnosticsPage", "Network unavailable")) : qsTranslate("NetworkDiagnosticsPage", "Network status unavailable")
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
                        ? qsTranslate("NetworkDiagnosticsPage", "Detected connection: ") + root.connectionLabel(root.diagnostics.connectionType)
                          + (root.diagnostics.platformStatus !== "not-applicable"
                             ? qsTranslate("NetworkDiagnosticsPage", "\nLomiri connectivity: ") + root.diagnostics.platformStatus
                             : "")
                        : qsTranslate("NetworkDiagnosticsPage", "The network diagnostics service is not available.")
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.bodySize)
                    wrapMode: Text.WordWrap
                }
            }
        }

        Text {
            width: parent.width
            text: qsTranslate("NetworkDiagnosticsPage", "WI-FI")
            color: root.accentColor
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.35)
            font.bold: true
        }

        Rectangle {
            width: parent.width
            height: wifiColumn.implicitHeight + units.gu(3)
            radius: units.gu(1.5)
            color: root.panelColor
            border.color: root.borderColor
            border.width: units.gu(0.1)
            Column {
                id: wifiColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: units.gu(1.5)
                spacing: units.gu(0.8)
                Text {
                    text: qsTranslate("NetworkDiagnosticsPage", "Wi-Fi radio")
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.smallSize)
                }
                Text {
                    text: !root.diagnostics || !root.diagnostics.wifiEnabledKnown
                          ? qsTranslate("NetworkDiagnosticsPage", "Status unavailable")
                          : (root.diagnostics.wifiEnabled ? qsTranslate("NetworkDiagnosticsPage", "Enabled") : qsTranslate("NetworkDiagnosticsPage", "Disabled"))
                    color: root.primaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.bodySize)
                    font.bold: true
                }
                Text {
                    text: qsTranslate("NetworkDiagnosticsPage", "Active Wi-Fi bearer: ") +
                          (!root.diagnostics ? qsTranslate("NetworkDiagnosticsPage", "Unavailable")
                           : (root.diagnostics.wifiActive ? qsTranslate("NetworkDiagnosticsPage", "Detected") : qsTranslate("NetworkDiagnosticsPage", "Not detected")))
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.smallSize)
                }
            }
        }

        Text {
            width: parent.width
            text: qsTranslate("NetworkDiagnosticsPage", "MOBILE DATA")
            color: root.accentColor
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.35)
            font.bold: true
        }

        Rectangle {
            width: parent.width
            height: mobileColumn.implicitHeight + units.gu(3)
            radius: units.gu(1.5)
            color: root.panelColor
            border.color: root.borderColor
            border.width: units.gu(0.1)
            Column {
                id: mobileColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: units.gu(1.5)
                spacing: units.gu(0.8)
                Text {
                    text: qsTranslate("NetworkDiagnosticsPage", "Cellular modem")
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.smallSize)
                }
                Text {
                    text: !root.diagnostics || !root.diagnostics.modemAvailableKnown
                          ? qsTranslate("NetworkDiagnosticsPage", "Availability unavailable")
                          : (root.diagnostics.modemAvailable ? qsTranslate("NetworkDiagnosticsPage", "Available") : qsTranslate("NetworkDiagnosticsPage", "Not available"))
                    color: root.primaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.bodySize)
                    font.bold: true
                }
                Text {
                    text: qsTranslate("NetworkDiagnosticsPage", "Active mobile-data bearer: ") +
                          (!root.diagnostics ? qsTranslate("NetworkDiagnosticsPage", "Unavailable")
                           : (root.diagnostics.cellularActive ? qsTranslate("NetworkDiagnosticsPage", "Detected") : qsTranslate("NetworkDiagnosticsPage", "Not detected")))
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.smallSize)
                }
                Text {
                    visible: root.diagnostics && root.diagnostics.flightModeKnown
                    text: qsTranslate("NetworkDiagnosticsPage", "Flight mode: ") +
                          (root.diagnostics && root.diagnostics.flightMode ? qsTranslate("NetworkDiagnosticsPage", "On") : qsTranslate("NetworkDiagnosticsPage", "Off"))
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.smallSize)
                }
            }
        }

        Text {
            width: parent.width
            text: qsTranslate("NetworkDiagnosticsPage", "CONNECTION DETAILS")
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
                        text: qsTranslate("NetworkDiagnosticsPage", "Connection type")
                        color: root.secondaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(root.smallSize)
                    }
                    Text {
                        width: parent.width
                        text: root.diagnostics ? root.connectionLabel(root.diagnostics.connectionType) : qsTranslate("NetworkDiagnosticsPage", "Unavailable")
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
                        text: qsTranslate("NetworkDiagnosticsPage", "Active network bearers")
                        color: root.secondaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(root.smallSize)
                    }
                    Text {
                        width: parent.width
                        text: root.diagnostics ? root.diagnostics.activeBearers : qsTranslate("NetworkDiagnosticsPage", "Unavailable")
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
            text: qsTranslate("NetworkDiagnosticsPage", "DIAGNOSTIC SUMMARY")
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
                text: root.diagnostics ? root.diagnostics.summary : qsTranslate("NetworkDiagnosticsPage", "No diagnostic information is available.")
                color: root.secondaryText
                font.family: "monospace"
                font.pixelSize: units.gu(root.smallSize)
                wrapMode: Text.WrapAnywhere
            }
        }

        Button {
            text: qsTranslate("NetworkDiagnosticsPage", "Run network API probes again")
            onClicked: if (root.diagnostics) root.diagnostics.refreshDiagnostics()
        }

        Text {
            width: parent.width
            text: qsTranslate("NetworkDiagnosticsPage", "LOMIRI BEARER HINT (WHATSUT METHOD)")
            color: root.accentColor
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.35)
            font.bold: true
        }

        Text {
            width: parent.width
            text: root.diagnostics ? root.diagnostics.lomiriBearerHint : qsTranslate("NetworkDiagnosticsPage", "Unavailable")
            color: root.secondaryText
            font.family: "monospace"
            font.pixelSize: units.gu(root.smallSize)
            wrapMode: Text.WrapAnywhere
        }

        Text {
            width: parent.width
            text: qsTranslate("NetworkDiagnosticsPage", "PLATFORM API PROBES")
            color: root.accentColor
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.35)
            font.bold: true
        }

        Rectangle {
            width: parent.width
            height: probeText.implicitHeight + units.gu(3)
            radius: units.gu(1.5)
            color: root.raisedColor
            border.color: root.borderColor
            border.width: units.gu(0.1)
            Text {
                id: probeText
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: units.gu(1.5)
                text: root.diagnostics ? root.diagnostics.platformProbeSummary : qsTranslate("NetworkDiagnosticsPage", "No probe results.")
                color: root.secondaryText
                font.family: "monospace"
                font.pixelSize: units.gu(root.smallSize)
                wrapMode: Text.WrapAnywhere
            }
        }

        Text {
            width: parent.width
            text: qsTranslate("NetworkDiagnosticsPage", "Wi-Fi radio state and cellular modem availability are reported independently. Active link detection uses Qt network-interface enumeration. Wi-Fi and cellular classification depends on operating-system interface metadata and Linux cellular interface naming; unrecognised interfaces remain unknown. The WhatsUT-style bearer hint is only a fallback heuristic: LimitedBandwidth does not prove the physical transport type. The system's mobile-data enabled switch is exposed through Lomiri's private connectivity interface, which is not accessible to confined apps; this page therefore does not guess whether mobile data is enabled when that value cannot be read.")
            color: root.secondaryText
            font.family: root.fontFamily
            font.pixelSize: units.gu(root.smallSize)
            wrapMode: Text.WordWrap
        }
    }
}