import QtQuick 2.7
import Ubuntu.Content 1.1

Item {
    id: transferHost
    property var page

    ContentPeerPicker {
        anchors.fill: parent
        visible: transferHost.page ? transferHost.page.keyImportPickerVisible : false
        showTitle: true
        headerText: "Import Matrix encryption data"
        contentType: ContentType.Documents
        handler: ContentHandler.Source
        onPeerSelected: {
            peer.selectionType = ContentTransfer.Single
            transferHost.page.keyTransfer = peer.request()
            transferHost.page.keyImportPickerVisible = false
        }
        onCancelPressed: transferHost.page.keyImportPickerVisible = false
    }

    ContentPeerPicker {
        anchors.fill: parent
        visible: transferHost.page ? transferHost.page.keyExportPickerVisible : false
        showTitle: true
        headerText: "Save Matrix encryption data"
        contentType: ContentType.All
        handler: ContentHandler.Destination
        onPeerSelected: {
            peer.selectionType = ContentTransfer.Single
            transferHost.page.keyTransfer = peer.request()
            transferHost.page.keyExportPickerVisible = false
        }
        onCancelPressed: {
            transferHost.page.keyExportPickerVisible = false
            if (transferHost.page.backend)
                transferHost.page.backend.cleanupMatrixRoomKeyExport(
                    transferHost.page.keyExportPath
                )
        }
    }

    ContentTransferHint {
        anchors.fill: parent
        activeTransfer: transferHost.page ? transferHost.page.keyTransfer : null
        z: 10
    }

    Component {
        id: exportContentItem
        ContentItem {}
    }

    Connections {
        target: transferHost.page ? transferHost.page.keyTransfer : null
        onStateChanged: {
            var page = transferHost.page
            if (!page || !page.keyTransfer)
                return

            if (page.keyTransfer.direction === ContentTransfer.Import &&
                    page.keyTransfer.state === ContentTransfer.Charged) {
                var items = page.keyTransfer.items
                if (!items || items.length === 0) {
                    page.keyTransferError = "No encryption-data file was selected."
                    page.keyTransfer.finalize()
                    page.keyTransfer = null
                    return
                }
                page.keyImportUrl = items[0].url.toString()
                page.prepareKeyImportDialog()
            } else if (page.keyTransfer.direction === ContentTransfer.Export &&
                    page.keyTransfer.state === ContentTransfer.InProgress) {
                page.keyTransfer.items = [
                    exportContentItem.createObject(transferHost, {
                        "url": "file://" + page.keyExportPath
                    })
                ]
                page.keyTransfer.state = ContentTransfer.Charged
            } else if (page.keyTransfer.state === ContentTransfer.Collected) {
                page.keyTransfer.finalize()
                page.keyTransfer = null
                page.keyTransferBusy = false
                page.keyTransferMessage = "Encryption data exported successfully."
                if (page.backend)
                    page.backend.cleanupMatrixRoomKeyExport(page.keyExportPath)
            } else if (page.keyTransfer.state === ContentTransfer.Aborted) {
                page.keyTransfer = null
                page.keyTransferBusy = false
                if (page.backend)
                    page.backend.cleanupMatrixRoomKeyExport(page.keyExportPath)
            }
        }
    }
}