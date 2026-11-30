import QtQuick 2.7
import Ubuntu.Content 1.1

Item {
    id: transferHost
    property var owner: null

        ContentPeerPicker {
            id: videoExportPeerPicker
    
            parent: root.fullscreenHost && root.fullscreenHost.visible
                    ? root.fullscreenHost
                    : (root.fullscreenHost ? root.fullscreenHost.parent : root)
            anchors.fill: parent
            z: 20
            visible: root.destinationPickerOpen
    
            contentType: ContentType.All
            handler: ContentHandler.Destination
    
            onPeerSelected: {
                peer.selectionType = ContentTransfer.Single
                root.activeTransfer = peer.request()
    
                if (!root.activeTransfer) {
                    root.exportStatus = "Could not start file transfer"
                    root.exporting = false
                    root.destinationPickerOpen = false
                    root.pendingExportUrl = ""
                    return
                }
    
                root.exportStatus = "Preparing video transfer…"
            }
    
            onCancelPressed: {
                root.destinationPickerOpen = false
                root.exporting = false
                root.pendingExportUrl = ""
                root.exportStatus = ""
            }
        }
    
        Component {
            id: videoExportContentItemComponent
            ContentItem {}
        }
    
        Connections {
            target: root.activeTransfer
    
            onStateChanged: {
                var transfer = root.activeTransfer
    
                if (!transfer)
                    return
    
                if (transfer.state === ContentTransfer.InProgress) {
                    var item = videoExportContentItemComponent.createObject(
                        root, { "url": root.pendingExportUrl }
                    )
    
                    if (!item) {
                        root.exportStatus = "Could not prepare the video"
                        transfer.state = ContentTransfer.Aborted
                        return
                    }
    
                    transfer.items = [item]
                    transfer.state = ContentTransfer.Charged
                    root.exportStatus = "Sending video to Files…"
                }
                else if (transfer.state === ContentTransfer.Collected) {
                    console.log("Astro: Video Content Hub transfer collected")
                    console.log("Astro: Waiting for Files to finish handling the video")
                    root.exportStatus = "Waiting for Files to finish saving the video…"
                }
                else if (transfer.state === ContentTransfer.Aborted) {
                    transfer.finalize()
                    root.activeTransfer = null
                    root.exporting = false
                    root.pendingExportUrl = ""
                    root.destinationPickerOpen = false
                    root.exportStatus = "Video transfer failed or was cancelled"
                }
            }
        }
    
        ContentTransferHint {
            parent: root.fullscreenHost && root.fullscreenHost.visible
                    ? root.fullscreenHost
                    : (root.fullscreenHost ? root.fullscreenHost.parent : root)
            anchors.fill: parent
            z: 30
            activeTransfer: root.activeTransfer
        }
    
    
}
