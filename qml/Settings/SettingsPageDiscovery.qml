import QtQuick 2.7

// Keeps a settings page's lightweight SearchableSetting declarations alive
// independently of its visual page. The visual page can therefore remain in
// a Loader that is activated only when the user opens that category.
//
// definitionsComponent must contain only metadata/declaration items. Those
// items register with searchManager through SearchableSetting; actual setting
// controls belong in the visual page and are created on demand.
Item {
    id: root

    property var searchManager
    property string pageKey: ""
    property Component definitionsComponent
    property bool discoveryActive: true

    Loader {
        id: definitionsLoader
        anchors.fill: parent
        active: root.discoveryActive && root.definitionsComponent !== null
        sourceComponent: root.definitionsComponent
        onLoaded: {
            if (item && item.hasOwnProperty("searchManager"))
                item.searchManager = root.searchManager
            if (item && item.hasOwnProperty("pageKey"))
                item.pageKey = root.pageKey
        }
    }

    onSearchManagerChanged: {
        if (definitionsLoader.item
                && definitionsLoader.item.hasOwnProperty("searchManager"))
            definitionsLoader.item.searchManager = searchManager
    }

    onPageKeyChanged: {
        if (definitionsLoader.item
                && definitionsLoader.item.hasOwnProperty("pageKey"))
            definitionsLoader.item.pageKey = pageKey
    }
}
