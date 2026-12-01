import QtQuick 2.7
import Ubuntu.Content 1.1

Item {
    id: transferHost
    property var owner: null

            ContentPeerPicker {
                id: exportPeerPicker
    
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
                        return
                    }
    
                    owner.exportStatus = "Preparing transfer…"
                    console.log("Astro: Waiting for Content Hub transfer to become InProgress")
                }
    
                onCancelPressed: {
                    owner.destinationPickerOpen = false
                    owner.exportStatus = ""
                }
            }
    
            Component {
                id: exportContentItemComponent
                ContentItem {}
            }
    
            Connections {
                target: owner.activeTransfer
    
                onStateChanged: {
                    var transfer = owner.activeTransfer
    
                    if (!transfer)
                        return
    
                    console.log("Astro: Content Hub state:", transfer.state)
    
                    if (transfer.state === ContentTransfer.InProgress) {
                        console.log("Astro: Transfer direction:", transfer.direction)
                        console.log("Astro: Transfer source:", transfer.source)
                        console.log("Astro: Transfer destination:", transfer.destination)
                        console.log("Astro: Transfer store:", transfer.store)
                        console.log("Astro: Pending export URL:", owner.pendingExportUrl)
    
                        var item = exportContentItemComponent.createObject(owner, {
                            "url": owner.pendingExportUrl
                        })
    
                        if (item) {
                            console.log("Astro: ContentItem URL:", item.url)
                            console.log("Astro: ContentItem name:", item.name)
                        }
    
                        if (!item) {
                            owner.exportStatus = "Could not prepare the file"
                            transfer.state = ContentTransfer.Aborted
                            return
                        }
    
                        transfer.items = [item]
    
                        console.log("Astro: Transfer item count:", transfer.items.length)
                        if (transfer.items.length > 0) {
                            console.log("Astro: Transfer item URL:", transfer.items[0].url)
                            console.log("Astro: Transfer item name:", transfer.items[0].name)
                        }
    
                        console.log("Astro: Charging transfer")
                        transfer.state = ContentTransfer.Charged
    
                        owner.exportStatus = "Sending file to Files…"
                        console.log("Astro: Content Hub transfer charged")
                    }
                    else if (transfer.state === ContentTransfer.Collected) {
                        console.log("Astro: Content Hub transfer collected")
                        console.log("Astro: Waiting for Files to finish handling the file")
    
                        owner.exportStatus = "Waiting for Files to finish saving…"
                    }
                    else if (transfer.state === ContentTransfer.Aborted) {
                        console.warn("Astro: Content Hub transfer aborted")
    
                        transfer.finalize()
    
                        owner.activeTransfer = null
                        owner.exporting = false
                        owner.pendingExportUrl = ""
                        owner.exportStatus = "File transfer failed or was cancelled"
                        owner.destinationPickerOpen = false
                    }
                }
            }
    
    
            ContentTransferHint {
                anchors.fill: parent
                z: 30
                activeTransfer: owner.activeTransfer
            }
}
