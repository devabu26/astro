import QtQuick 2.7

Item {
    id: root

    default property alias contentData: content.data

    property var searchManager
    property string settingId: ""
    property string title: ""
    property string description: ""
    property string keywords: ""
    property string category: ""
    property string pageKey: ""

    implicitHeight: content.childrenRect.height

    Item {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: childrenRect.height
    }

    function register() {
        if (searchManager && settingId !== "" && title !== "" && category !== "") {
            searchManager.registerSetting(settingId, title, description,
                                          keywords, category, pageKey)
        }
    }

    Component.onCompleted: register()
    Component.onDestruction: {
        if (searchManager && settingId !== "")
            searchManager.unregisterSetting(settingId)
    }

    onSearchManagerChanged: register()
    onSettingIdChanged: register()
    onTitleChanged: register()
    onDescriptionChanged: register()
    onKeywordsChanged: register()
    onCategoryChanged: register()
    onPageKeyChanged: register()
}
