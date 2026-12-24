import QtQuick 2.7

Item {
    id: root

    // Existing callers can provide eager visual children. New declarations
    // can provide settingComponent and keep the actual controls dormant.
    default property alias contentData: content.data

    // Boolean state
    property bool registerDefinition: true
    property bool registerTarget: true
    property bool available: true
    property bool visualActive: false

    // String state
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
    property string availabilityDescription: ""
    property string registeredSettingId: ""

    // Colour values
    property color highlightColor: "#4A90E2"

    // Object and collection references
    property Component settingComponent
    property var searchManager
    property var beforeReveal
    // Track the previous registration so changing the manager or stable ID
    // cannot leave stale entries behind.
    property var registeredSearchManager: null

    signal navigateRequested(var searchEntry)

    implicitHeight: settingComponent
                    ? visualLoader.implicitHeight
                    : content.childrenRect.height

    Rectangle {
        id: searchHighlight
        // Outline only the setting's rendered control, not the full
        // SearchableSetting wrapper. Wrappers can be stretched by their
        // containing section or layout, while the content item remains sized
        // to the individual setting.
        anchors.fill: root.settingComponent ? visualLoader : content
        z: 2
        radius: units.gu(1)
        color: "transparent"
        border.width: units.gu(0.5)
        border.color: root.highlightColor
        opacity: 0
        visible: opacity > 0

        NumberAnimation on opacity {
            id: highlightAnimation
            from: 1
            to: 0
            duration: 2200
            easing.type: Easing.OutCubic
        }
    }

    Item {
        id: content
        z: 1
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: childrenRect.height
        visible: !root.settingComponent

        onChildrenChanged: root.syncRegistration()
    }

    Loader {
        id: visualLoader
        z: 1
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        active: root.settingComponent !== null && root.visualActive
        sourceComponent: root.settingComponent
        onLoaded: root.syncRegistration()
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

    function syncRegistration() {
        var manager = searchManager
        var id = String(settingId || "")

        if (registeredSearchManager
                && (registeredSearchManager !== manager
                    || registeredSettingId !== id)) {
            registeredSearchManager.unregisterDefinition(
                        registeredSettingId, root)
            registeredSearchManager.unregisterTarget(
                        registeredSettingId, root)
            registeredSearchManager = null
            registeredSettingId = ""
        }

        if (!manager || id.length === 0) {
            registeredSearchManager = null
            registeredSettingId = ""
            return
        }

        if (registerDefinition)
            manager.registerDefinition(metadata(), root)
        else
            manager.unregisterDefinition(id, root)
        registeredSearchManager = manager
        registeredSettingId = id

        var hasVisualTarget = content.children.length > 0
                || visualLoader.item !== null
                || (settingComponent !== null && visualActive)

        if (registerTarget && hasVisualTarget)
            manager.registerTarget(id, root)
        else
            manager.unregisterTarget(id, root)
    }

    // Scroll the setting into view when a search result is selected.
    // Walk upward to the nearest Flickable so this works for settings nested
    // inside sections, columns, and reusable page components.
    function clearHighlight() {
        highlightAnimation.stop()
        searchHighlight.opacity = 0
    }

    function reveal() {
        if (beforeReveal) {
            beforeReveal()
            Qt.callLater(root.revealNow)
            return true
        }
        return revealNow()
    }

    function revealNow() {
        var scrollArea = parent
        while (scrollArea && scrollArea.contentItem === undefined)
            scrollArea = scrollArea.parent

        var didScroll = false
        if (scrollArea && scrollArea.contentY !== undefined
                && scrollArea.contentItem) {
            var position = root.mapToItem(scrollArea.contentItem, 0, 0)
            var targetY = Math.max(0, position.y - units.gu(2))
            var maximumY = Math.max(0, scrollArea.contentHeight - scrollArea.height)
            scrollArea.contentY = Math.min(targetY, maximumY)
            didScroll = true
        }

        // Highlight independently of scrolling: some settings pages expose
        // a valid target without a Flickable ancestor.
        searchHighlight.opacity = 1
        highlightAnimation.restart()
        return true
    }

    function navigate(searchEntry) {
        navigateRequested(searchEntry)
    }

    Component.onCompleted: syncRegistration()
    Component.onDestruction: {
        if (registeredSearchManager && registeredSettingId !== "") {
            registeredSearchManager.unregisterDefinition(
                        registeredSettingId, root)
            registeredSearchManager.unregisterTarget(
                        registeredSettingId, root)
        }
    }

    onSearchManagerChanged: syncRegistration()
    onSettingIdChanged: syncRegistration()
    onTitleChanged: syncRegistration()
    onDescriptionChanged: syncRegistration()
    onKeywordsChanged: syncRegistration()
    onSynonymsChanged: syncRegistration()
    onCategoryChanged: syncRegistration()
    onPageKeyChanged: syncRegistration()
    onSectionIdChanged: syncRegistration()
    onGroupIdChanged: syncRegistration()
    onGroupTitleChanged: syncRegistration()
    onGroupDescriptionChanged: syncRegistration()
    onRegisterDefinitionChanged: syncRegistration()
    onRegisterTargetChanged: syncRegistration()
    onAvailableChanged: syncRegistration()
    onAvailabilityDescriptionChanged: syncRegistration()
    onVisualActiveChanged: syncRegistration()
    onSettingComponentChanged: syncRegistration()

    // A page can remain loaded while another settings section is shown.
    // Never carry a transient search highlight through that hidden interval.
    onVisibleChanged: {
        if (!visible)
            clearHighlight()
    }
}
