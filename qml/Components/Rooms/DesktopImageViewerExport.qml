import QtQuick 2.7
import QtQuick.Dialogs 1.2

Item {
    id: root

    property string sourceUrl: ""
    property bool openRequested: false
    property var backend: null
    signal completed(bool success, string message)

    FileDialog {
        id: saveDialog
        title: "Save media"
        selectExisting: false
        selectMultiple: false
        nameFilters: ["Media files (*)", "All files (*)"]
        onAccepted: {
            var success = root.backend &&
                          root.backend.copyFileTo(root.sourceUrl, fileUrl.toString())
            root.completed(success,
                            success ? "File saved" : "Could not save the file")
        }
        onRejected: root.completed(false, "Export cancelled")
    }

    Component.onCompleted: {
        if (openRequested)
            saveDialog.open()
    }

    onOpenRequestedChanged: {
        if (openRequested)
            saveDialog.open()
    }
}
