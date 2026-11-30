import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Window 2.15

Popup {
    id: root

    property Item caller: null
    property bool autoClose: true
    property real contentWidth: 320
    property real contentHeight: 240

    width: contentWidth
    height: contentHeight

    parent: caller && caller.Window.window
        ? caller.Window.window.contentItem
        : null

    x: caller && parent
        ? Math.max(8, Math.min(
              caller.mapToItem(parent, 0, caller.height).x,
              parent.width - width - 8))
        : 0
    y: caller && parent
        ? Math.max(8, Math.min(
              caller.mapToItem(parent, 0, caller.height).y,
              parent.height - height - 8))
        : 0

    modal: false
    focus: true
    closePolicy: autoClose
        ? Popup.CloseOnEscape | Popup.CloseOnPressOutside
        : Popup.NoAutoClose
    padding: 0
    background: Rectangle {
        color: "#263744"
        radius: 8
        border.width: 1
        border.color: "#526575"
    }
}
