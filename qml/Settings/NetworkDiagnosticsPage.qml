import QtQuick 2.7
import Lomiri.Components 1.3
import Lomiri.SystemInfo 1.0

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

    NetworkInfo {
        id: lomiriNetworkInfo
        monitorCurrentNetworkMode: true
        monitorNetworkStatus: true
    }

    function modeLabel(mode) {
        if (mode === NetworkInfo.WlanMode) return "Wi-Fi"
        if (mode === NetworkInfo.LteMode) return "LTE / mobile"
        if (mode === NetworkInfo.GsmMode) return "GSM / mobile"
        if (mode === NetworkInfo.WcdmaMode) return "WCDMA / mobile"
        if (mode === NetworkInfo.CdmaMode) return "CDMA / mobile"
        if (mode === NetworkInfo.TdscdmaMode) return "TD-SCDMA / mobile"
        if (mode === NetworkInfo.EthernetMode) return "Ethernet"
        if (mode === NetworkInfo.BluetoothMode) return "Bluetooth"
        if (mode === NetworkInfo.WimaxMode) return "WiMAX"
        return "Unknown"
    }

    function networkStatusLabel(status) {
        if (status === NetworkInfo.HomeNetwork) return "Connected / registered"
        if (status === NetworkInfo.Roaming) return "Roaming"
        if (status === NetworkInfo.Searching) return "Searching"
        if (status === NetworkInfo.EmergencyOnly) return "Emergency calls only"
        if (status === NetworkInfo.Denied) return "Denied"
        if (status === NetworkInfo.Busy) return "Busy"
        if (status === NetworkInfo.NoNetworkAvailable) return "Not connected"
        return "Unknown"
    }

    function wifiLinkState() {
        var count = lomiriNetworkInfo.networkInterfaceCount(NetworkInfo.WlanMode)
        if (count < 0) return "Unavailable"
        if (count === 0) return "No Wi-Fi interface"
        var connected = false
        var known = false
        for (var i = 0; i < count; ++i) {
            var status = lomiriNetworkInfo.networkStatus(NetworkInfo.WlanMode, i)
            if (status !== NetworkInfo.UnknownStatus) known = true
            if (status === NetworkInfo.HomeNetwork) connected = true
        }
        if (connected) return "Connected (Lomiri NetworkInfo)"
        return known ? "Not connected" : "Status unavailable"
    }

    function cellularRegistrationState() {
        var modes = [NetworkInfo.LteMode, NetworkInfo.WcdmaMode,
                     NetworkInfo.GsmMode, NetworkInfo.CdmaMode,
                     NetworkInfo.TdscdmaMode]
        var foundInterface = false
        var statuses = []
        for (var m = 0; m < modes.length; ++m) {
            var count = lomiriNetworkInfo.networkInterfaceCount(modes[m])
            if (count <= 0) continue
            foundInterface = true
            for (var i = 0; i < count; ++i) {
                var status = lomiriNetworkInfo.networkStatus(modes[m], i)
                if (status === NetworkInfo.HomeNetwork ||
                    status === NetworkInfo.Roaming ||
                    status === NetworkInfo.Searching ||
                    status === NetworkInfo.EmergencyOnly ||
                    status === NetworkInfo.Denied ||
                    status === NetworkInfo.Busy) {
                    statuses.push(modeLabel(modes[m]) + ": " + networkStatusLabel(status))
                }
            }
        }
        if (statuses.length > 0) return statuses.join("; ")
        return foundInterface ? "No registered cellular network" : "Unavailable"
    }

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
                          + (root.diagnostics.platformStatus !== "not-applicable"
                             ? "\nLomiri connectivity: " + root.diagnostics.platformStatus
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
            text: "WI-FI"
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
                    text: "Wi-Fi radio"
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.smallSize)
                }
                Text {
                    text: !root.diagnostics || !root.diagnostics.wifiEnabledKnown
                          ? "Status unavailable"
                          : (root.diagnostics.wifiEnabled ? "Enabled" : "Disabled")
                    color: root.primaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.bodySize)
                    font.bold: true
                }
                Text {
                    text: "Wi-Fi link: " + root.wifiLinkState()
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.smallSize)
                }
            }
        }

        Text {
            width: parent.width
            text: "MOBILE DATA"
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
                    text: "Cellular modem"
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.smallSize)
                }
                Text {
                    text: !root.diagnostics || !root.diagnostics.modemAvailableKnown
                          ? "Availability unavailable"
                          : (root.diagnostics.modemAvailable ? "Available" : "Not available")
                    color: root.primaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.bodySize)
                    font.bold: true
                }
                Text {
                    text: "Cellular registration: " + root.cellularRegistrationState()
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.smallSize)
                }
                Text {
                    visible: root.diagnostics && root.diagnostics.flightModeKnown
                    text: "Flight mode: " +
                          (root.diagnostics && root.diagnostics.flightMode ? "On" : "Off")
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.smallSize)
                }
            }
        }

        Text {
            width: parent.width
            text: "LOMIRI NETWORK INFO"
            color: root.accentColor
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.35)
            font.bold: true
        }

        Rectangle {
            width: parent.width
            height: lomiriInfoColumn.implicitHeight + units.gu(3)
            radius: units.gu(1.5)
            color: root.panelColor
            border.color: root.borderColor
            border.width: units.gu(0.1)
            Column {
                id: lomiriInfoColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: units.gu(1.5)
                spacing: units.gu(0.8)
                Text {
                    text: "Current network mode: " + root.modeLabel(lomiriNetworkInfo.currentNetworkMode)
                    color: root.primaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.bodySize)
                    font.bold: true
                    wrapMode: Text.WordWrap
                }
                Text {
                    text: "Wi-Fi interface status: " + root.wifiLinkState()
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.smallSize)
                    wrapMode: Text.WordWrap
                }
                Text {
                    text: "Cellular registration: " + root.cellularRegistrationState()
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.smallSize)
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

        Button {
            text: "Run network API probes again"
            onClicked: if (root.diagnostics) root.diagnostics.refreshDiagnostics()
        }

        Text {
            width: parent.width
            text: "PLATFORM API PROBES"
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
                text: root.diagnostics ? root.diagnostics.platformProbeSummary : "No probe results."
                color: root.secondaryText
                font.family: "monospace"
                font.pixelSize: units.gu(root.smallSize)
                wrapMode: Text.WrapAnywhere
            }
        }

        Text {
            width: parent.width
            text: "Wi-Fi radio state and cellular modem availability are reported independently. The Lomiri NetworkInfo readings use the Ubuntu Touch system-information API. Cellular registration does not prove that mobile-data traffic is enabled or active. The system's mobile-data enabled switch is exposed through Lomiri's private connectivity interface, which is not accessible to confined apps; this page therefore does not guess whether mobile data is enabled when that value cannot be read."
            color: root.secondaryText
            font.family: root.fontFamily
            font.pixelSize: units.gu(root.smallSize)
            wrapMode: Text.WordWrap
        }
    }
}