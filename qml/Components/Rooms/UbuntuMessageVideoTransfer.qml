import QtQuick 2.7
import Ubuntu.Content 1.1

Item {
    id: transferHost
    property var owner: null

        ContentPeerPicker {
            id: videoExportPeerPicker
    
            parent: owner.fullscreenHost && owner.fullscreenHost.visible
                    ? owner.fullscreenHost
                    : (owner.fullscreenHost ? owner.fullscreenHost.parent : transferHost)
            anchors.fill: parent
            z: 20
            visible: owner.destinationPickerOpen
    
            contentType: ContentType.All
            handler: ContentHandler.Destination
    
            onPeerSelected: {
                peer.selectionType = ContentTransfer.Single
                owner.activeTransfer = peer.request()
    
                if (!owner.activeTransfer) {
                    owner.exportStatus = "Could not start file transfer"
                    owner.exporting = false
                    owner.destinationPickerOpen = false
                    owner.pendingExportUrl = ""
                    return
                }
    
                owner.exportStatus = "Preparing video transfer…"
            }
    
            onCancelPressed: {
                owner.destinationPickerOpen = false
                owner.exporting = false
                owner.pendingExportUrl = ""
                owner.exportStatus = ""
            }
        }
    
        Component {
            id: videoExportContentItemComponent
            ContentItem {}
        }
    
        Connections {
            target: owner.activeTransfer
    
            onStateChanged: {
                var transfer = owner.activeTransfer
    
                if (!transfer)
                    return
    
                if (transfer.state === ContentTransfer.InProgress) {
                    var item = videoExportContentItemComponent.createObject(
                        owner, { "url": owner.pendingExportUrl }
                    )
    
                    if (!item) {
                        owner.exportStatus = "Could not prepare the video"
                        transfer.state = ContentTransfer.Aborted
                        return
                    }
    
                    transfer.items = [item]
                    transfer.state = ContentTransfer.Charged
                    owner.exportStatus = "Sending video to Files…"
                }
                else if (transfer.state === ContentTransfer.Collected) {
                    console.log("Astro: Video Content Hub transfer collected")
                    console.log("Astro: Waiting for Files to finish handling the video")
                    owner.exportStatus = "Waiting for Files to finish saving the video…"
                }
                else if (transfer.state === ContentTransfer.Aborted) {
                    transfer.finalize()
                    owner.activeTransfer = null
                    owner.exporting = false
                    owner.pendingExportUrl = ""
                    owner.destinationPickerOpen = false
                    owner.exportStatus = "Video transfer failed or was cancelled"
                }
            }
        }
    
        ContentTransferHint {
            parent: owner.fullscreenHost && owner.fullscreenHost.visible
                    ? owner.fullscreenHost
                    : (owner.fullscreenHost ? owner.fullscreenHost.parent : transferHost)
            anchors.fill: parent
            z: 30
            activeTransfer: owner.activeTransfer
        }
    
    
}
