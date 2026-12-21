import QtQuick 2.7
import QtQuick.Dialogs 1.2

Item {
    id: root

    // Boolean state
    property bool openRequested: false

    // String state
    property string sourceUrl: ""

    // Object references
    property var backend: null
    signal completed(bool success, string message)

    FileDialog {
        id: saveDialog
        title: "Save video"
        selectExisting: false
        selectMultiple: false
        nameFilters: ["Video files (*.mp4 *.mkv *.webm *.mov *.avi)", "All files (*)"]
        onAccepted: {
            var success = root.backend &&
                          root.backend.copyFileTo(root.sourceUrl, fileUrl.toString())
            root.completed(success,
                            success ? "Video saved" : "Could not save the video")
        }
        onRejected: root.completed(false, "Video export cancelled")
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
