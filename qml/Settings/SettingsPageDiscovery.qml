import QtQuick 2.7

// Keeps a settings page's lightweight SearchableSetting declarations alive
// independently of its visual page. The visual page can remain in a Loader
// that is activated only when the user opens that category.
//
// Declare SearchableSetting items in definitionsComponent and bind their
// searchManager directly to the owning SettingsPage's manager. Keep actual
// setting controls in the visual page; this host should contain declarations
// only, not the page's interactive UI.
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
    }
}
