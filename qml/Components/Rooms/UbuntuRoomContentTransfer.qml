import QtQuick 2.7
import Lomiri.Content 1.1

Item {
    id: transferHost
    property var page

    ContentPeerPicker {
        anchors.fill: parent
        z: 10000
        visible: transferHost.page ? transferHost.page.attachmentPickerOpen : false
        contentType: ContentType.All
        handler: ContentHandler.Source
        showTitle: true
        headerText: qsTranslate("UbuntuRoomContentTransfer", "Choose files to attach")
        onPeerSelected: {
            peer.selectionType = ContentTransfer.Multiple
            transferHost.page.activeAttachmentTransfer = peer.request()
            transferHost.page.attachmentPickerOpen = false
            if (!transferHost.page.activeAttachmentTransfer)
                transferHost.page.messageComposer.statusText = qsTranslate("UbuntuRoomContentTransfer", "Could not start file selection")
        }
        onCancelPressed: transferHost.page.attachmentPickerOpen = false
    }

    Connections {
        target: transferHost.page ? transferHost.page.activeAttachmentTransfer : null
        onStateChanged: {
            var page = transferHost.page
            var transfer = page ? page.activeAttachmentTransfer : null
            if (!transfer)
                return
            if (transfer.state === ContentTransfer.Charged) {
                page.startAttachmentUploads(transfer.items)
            } else if (transfer.state === ContentTransfer.Aborted) {
                if (!page.attachmentBatchActive) {
                    page.messageComposer.statusText = qsTranslate("UbuntuRoomContentTransfer", "File selection cancelled")
                    page.finishAttachmentTransfer()
                }
            }
        }
    }

    ContentTransferHint {
        anchors.fill: parent
        z: 10001
        activeTransfer: transferHost.page ? transferHost.page.activeAttachmentTransfer : null
    }
}