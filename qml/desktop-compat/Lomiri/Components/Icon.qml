import QtQuick 2.7

Item {
    id: root

    property string name: ""
    property color color: "#F4F6F8"
    property string source: ""
    property real iconSize: Math.min(width, height)

    implicitWidth: units.gu(2.4)
    implicitHeight: units.gu(2.4)

    Text {
        anchors.fill: parent
        text: {
            switch (root.name) {
            case "view-list-symbolic": return "☷"
            case "view-grid-symbolic": return "▦"
            case "contact": return "♙"
            case "tag": return "◆"
            case "edit": return "✎"
            case "search": return "⌕"
            case "settings": return "⚙"
            case "add": return "+"
            case "close": return "×"
            case "back": return "‹"
            default: return "•"
            }
        }
        color: root.color
        font.pixelSize: root.iconSize > 0 ? root.iconSize : units.gu(2.4)
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        renderType: Text.NativeRendering
    }
}