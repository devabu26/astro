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
        title: qsTranslate("DesktopMessageVideoExport", "Save video")
        selectExisting: false
        selectMultiple: false
        nameFilters: [qsTranslate("DesktopMessageVideoExport", "Video files (*.mp4 *.mkv *.webm *.mov *.avi)"), qsTranslate("DesktopMessageVideoExport", "All files (*)")]
        onAccepted: {
            var success = root.backend &&
                          root.backend.copyFileTo(root.sourceUrl, fileUrl.toString())
            root.completed(success,
                            success ? qsTranslate("DesktopMessageVideoExport", "Video saved") : qsTranslate("DesktopMessageVideoExport", "Could not save the video"))
        }
        onRejected: root.completed(false, qsTranslate("DesktopMessageVideoExport", "Video export cancelled"))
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
