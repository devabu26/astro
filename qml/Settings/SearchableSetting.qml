import QtQuick 2.7

Item {
    id: root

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

    // The containing page owns expansion, scrolling and visual highlighting.
    signal navigateRequested(var searchEntry)

    implicitHeight: content.childrenRect.height

    Item {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: childrenRect.height
    }

    function register() {
        if (!searchManager || settingId === "" || title === "" || category === "")
            return

        searchManager.registerSetting({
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
        }, root)
    }

    function navigate(searchEntry) {
        navigateRequested(searchEntry)
    }

    Component.onCompleted: register()
    Component.onDestruction: {
        if (searchManager && settingId !== "")
            searchManager.unregisterSetting(settingId, root)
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
}
