import QtQuick 2.7
import QtSystemInfo 5.0

Item {
    id: root

    property var backend

    function reportConnectionType() {
        if (!root.backend)
            return

        var type = "unknown"
        switch (systemNetworkInfo.currentNetworkMode) {
        case NetworkInfo.GsmMode:
        case NetworkInfo.CdmaMode:
        case NetworkInfo.WcdmaMode:
        case NetworkInfo.LteMode:
        case NetworkInfo.TdscdmaMode:
        case NetworkInfo.WimaxMode:
            type = "cellular"
            break
        case NetworkInfo.WlanMode:
            type = "wifi"
            break
        case NetworkInfo.EthernetMode:
            type = "ethernet"
            break
        default:
            type = "unknown"
            break
        }
        root.backend.setNetworkConnectionType(type)
    }

    NetworkInfo {
        id: systemNetworkInfo
        monitorCurrentNetworkMode: true

        onCurrentNetworkModeChanged: root.reportConnectionType()
        Component.onCompleted: root.reportConnectionType()
    }

    onBackendChanged: reportConnectionType()
}
