import QtQuick 2.7

Item {
    id: root

    // Existing callers may continue to provide eager visual children. New
    // declarations can instead supply settingComponent, which stays dormant
    // until the owning page asks for its visual representation.
    default property alias contentData: content.data

    property var searchManager
    property string settingId: ""
    property string title: ""
    property string description: ""
    property string keywords: ""
    property string synonyms: ""
    property string category: ""
    property string pageKey: ""
    property string sectionId: ""
    property string groupId: ""
    property string groupTitle: ""
    property string groupDescription: ""
    property bool available: true
    property string availabilityDescription: ""

    property Component settingComponent
    property bool visualActive: false

    signal navigateRequested(var searchEntry)

    implicitHeight: settingComponent
                    ? visualLoader.implicitHeight
                    : content.childrenRect.height

    Item {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: childrenRect.height
        visible: !root.settingComponent
    }

    Loader {
        id: visualLoader
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        active: root.settingComponent !== null && root.visualActive
        sourceComponent: root.settingComponent
    }

    function metadata() {
        return {
            id: settingId,
            title: title,
            description: description,
            keywords: keywords,
            synonyms: synonyms,
            category: category,
            pageKey: pageKey,
            sectionId: sectionId,
            groupId: groupId,
            groupTitle: groupTitle,
            groupDescription: groupDescription,
            available: available,
            availabilityDescription: availabilityDescription
        }
    }

    function register() {
        if (!searchManager || settingId === "")
            return
        searchManager.registerDefinition(metadata(), root)
        if (visualLoader.item || content.children.length > 0)
            searchManager.registerTarget(settingId, root)
    }

    function navigate(searchEntry) {
        navigateRequested(searchEntry)
    }

    Component.onCompleted: register()
    Component.onDestruction: {
        if (searchManager && settingId !== "") {
            searchManager.unregisterDefinition(settingId, root)
            searchManager.unregisterTarget(settingId, root)
        }
    }

    onSearchManagerChanged: register()
    onSettingIdChanged: register()
    onTitleChanged: register()
    onDescriptionChanged: register()
    onKeywordsChanged: register()
    onSynonymsChanged: register()
    onCategoryChanged: register()
    onPageKeyChanged: register()
    onSectionIdChanged: register()
    onGroupIdChanged: register()
    onGroupTitleChanged: register()
    onGroupDescriptionChanged: register()
    onAvailableChanged: register()
    onAvailabilityDescriptionChanged: register()

    onVisualActiveChanged: {
        if (!searchManager)
            return
        if (visualActive && settingComponent)
            searchManager.registerTarget(settingId, root)
        else
            searchManager.unregisterTarget(settingId, root)
    }

    onSettingComponentChanged: {
        if (!settingComponent && searchManager) {
            if (content.children.length > 0)
                searchManager.registerTarget(settingId, root)
            else
                searchManager.unregisterTarget(settingId, root)
        }
    }
}
