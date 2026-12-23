import QtQuick 2.15

// Owns timeline scroll intent and invalidates deferred viewport work whenever
// a user gesture takes control. RoomView remains responsible for rendering,
// pagination and Matrix-specific behaviour.
QtObject {
    id: controller

    property bool followLatestMessages: true
    property bool isAtBottom: true
    property bool showReturnToBottom: false
    property bool timelineAnchorRestorePending: false
    property bool userScrolledTowardHistory: false
    property bool pendingInitialScroll: false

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

    function invalidateAnchorRestore() {
        timelineAnchorRestoreSerial++
        timelineAnchorRestorePending = false
    }

    function beginAnchorRestore() {
        timelineAnchorRestoreSerial++
        timelineAnchorRestorePending = true
        return timelineAnchorRestoreSerial
    }

    function finishAnchorRestore(serial) {
        if (serial === timelineAnchorRestoreSerial)
            timelineAnchorRestorePending = false
    }

    function userNavigationStarted() {
        userScrollSerial++
        invalidateAnchorRestore()
        followLatestMessages = false
    }

    function userContentMoved(currentContentY, previousContentY) {
        userScrollSerial++
        invalidateAnchorRestore()
        if (currentContentY < previousContentY)
            followLatestMessages = false
    }

    function userMovementEnded(reachedLatest) {
        if (reachedLatest)
            followLatestMessages = true
    }

    function beginFollowingLatest(roomId) {
        followLatestMessages = true
        bottomScrollAttempts = 0
        bottomScrollStablePasses = 0
        bottomScrollLastContentHeight = -1
        bottomScrollUserSerial = userScrollSerial
        bottomScrollRoomId = roomId
    }

    function beginInitialScroll() {
        pendingInitialScrollSerial = userScrollSerial
        pendingInitialScroll = true
    }

    function finishInitialScroll(userMoved) {
        pendingInitialScroll = false
        if (userMoved)
            followLatestMessages = false
    }

    function cancelInitialScroll() {
        pendingInitialScroll = false
    }

    function resetForRoom() {
        invalidateAnchorRestore()
        userScrolledTowardHistory = false
        followLatestMessages = true
        isAtBottom = true
        showReturnToBottom = false
        pendingInitialScroll = false
        previousObservedContentY = 0
        previousMessageContentHeight = 0
        userScrollSerial++
        bottomScrollAttempts = 0
        bottomScrollStablePasses = 0
        bottomScrollLastContentHeight = -1
        bottomScrollUserSerial = -1
        bottomScrollRoomId = ""
    }
}
