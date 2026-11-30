import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Window 2.15

ApplicationWindow {
    id: root

    property string applicationName: "Astro"

    visible: true
    width: 720
    height: 900
    minimumWidth: 560
    minimumHeight: 620
    title: applicationName
    color: "#101820"

    Component.onCompleted: {
        if (Qt.application)
            Qt.application.window = root
    }
}
