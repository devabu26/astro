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
        title: qsTr("Save media")
        selectExisting: false
        selectMultiple: false
        nameFilters: [qsTr("Media files (*)"), qsTr("All files (*)")]
        onAccepted: {
            var success = root.backend &&
                          root.backend.copyFileTo(root.sourceUrl, fileUrl.toString())
            root.completed(success,
                            success ? qsTr("File saved") : qsTr("Could not save the file"))
        }
        onRejected: root.completed(false, qsTr("Export cancelled"))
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
