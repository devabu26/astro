import QtQuick 2.15

// Single authority for viewport ownership. Only one strategy may own the
// ListView at a time; every user gesture invalidates pending automatic work.
QtObject {
    id: controller

    readonly property string strategyIdle: "idle"
    readonly property string strategyFollowing: "following-latest"
    readonly property string strategyReading: "reading-history"
    readonly property string strategyRestoring: "restoring-anchor"
    readonly property string strategyInitial: "initial-positioning"
    property string strategy: strategyFollowing
    property string strategyBeforeRestore: strategyReading

    property bool followLatestMessages: strategy === strategyFollowing
    property bool isAtBottom: true
    property bool showReturnToBottom: false
    property bool timelineAnchorRestorePending: strategy === strategyRestoring
    property bool userScrolledTowardHistory: false
    property bool pendingInitialScroll: strategy === strategyInitial

    property int userScrollSerial: 0
    property int timelineAnchorRestoreSerial: 0
    property int pendingInitialScrollSerial: 0
    property int bottomScrollAttempts: 0
    property int bottomScrollStablePasses: 0
    property int bottomScrollUserSerial: -1

    property real previousObservedContentY: 0
    property real previousMessageContentHeight: 0
    property real bottomScrollLastContentHeight: -1

    property string bottomScrollRoomId: ""

    function stopAutomaticWork() {
        if (bottomScrollTimer && bottomScrollTimer.running)
            bottomScrollTimer.stop()
    }

    function invalidateAnchorRestore() {
        timelineAnchorRestoreSerial++
        if (strategy === strategyRestoring)
            strategy = strategyBeforeRestore
    }

    function beginAnchorRestore() {
        if (strategy === strategyInitial)
            return -1
        stopAutomaticWork()
        if (strategy !== strategyRestoring)
            strategyBeforeRestore = strategy
        strategy = strategyRestoring
        timelineAnchorRestoreSerial++
        return timelineAnchorRestoreSerial
    }

    function finishAnchorRestore(serial) {
        if (serial !== timelineAnchorRestoreSerial ||
                strategy !== strategyRestoring)
            return
        strategy = strategyBeforeRestore
    }

    function userNavigationStarted() {
        stopAutomaticWork()
        userScrollSerial++
        timelineAnchorRestoreSerial++
        strategy = strategyReading
        userScrolledTowardHistory = false
    }

    function userContentMoved(currentContentY, previousContentY) {
        userScrollSerial++
        timelineAnchorRestoreSerial++
        if (strategy === strategyRestoring)
            strategy = strategyReading
        if (currentContentY < previousContentY)
            strategy = strategyReading
    }

    function userMovementEnded(reachedLatest) {
        strategy = reachedLatest ? strategyFollowing : strategyReading
    }

    function beginFollowingLatest(roomId, userInitiated) {
        stopAutomaticWork()
        timelineAnchorRestoreSerial++
        if (userInitiated === true)
            userScrollSerial++
        strategy = strategyFollowing
        bottomScrollAttempts = 0
        bottomScrollStablePasses = 0
        bottomScrollLastContentHeight = -1
        bottomScrollUserSerial = userScrollSerial
        bottomScrollRoomId = roomId
    }

    function canFollowContentGrowth(moving, searching, loadingOlder) {
        return strategy === strategyFollowing &&
                !moving && !searching && !loadingOlder
    }

    function canCompensateDelegateHeight(moving) {
        return strategy === strategyReading && !moving
    }

    function beginInitialScroll() {
        stopAutomaticWork()
        timelineAnchorRestoreSerial++
        strategy = strategyInitial
        pendingInitialScrollSerial = userScrollSerial
    }

    function finishInitialScroll(userMoved) {
        if (strategy !== strategyInitial)
            return
        strategy = userMoved ? strategyReading : strategyFollowing
    }

    function cancelInitialScroll() {
        if (strategy === strategyInitial)
            strategy = strategyReading
    }

    function resetForRoom() {
        stopAutomaticWork()
        timelineAnchorRestoreSerial++
        strategy = strategyFollowing
        userScrolledTowardHistory = false
        isAtBottom = true
        showReturnToBottom = false
        previousObservedContentY = 0
        previousMessageContentHeight = 0
        userScrollSerial++
        bottomScrollAttempts = 0
        bottomScrollStablePasses = 0
        bottomScrollLastContentHeight = -1
        bottomScrollUserSerial = -1
        bottomScrollRoomId = ""
    }

    property var bottomScrollTimer: null
}
