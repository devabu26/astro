
#pragma once

#include <QObject>
#include <memory>
#include <atomic>
#include <QString>
#include <QStringList>
#include <QByteArray>
#include <QTimer>
#include <QAtomicInt>
#include <QElapsedTimer>
#include <QMutex>
#include <QCamera>
#include <QPointer>
#include <QAudioInput>
#include <QAudioOutput>
#include <QAudioDeviceInfo>
#include <QAudioFormat>
#include <QIODevice>
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
#include <QThreadPool>
#include <QProcess>
#endif
#include <cstdint>

class RtcCameraVideoSurface;
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
class PulseAudioScreenShareCapture;
#endif
class QVideoFrame;
class QImage;
class QOpenGLContext;
class QOffscreenSurface;
class QSurface;

#include "../astro_core_ffi.h"


/*
 * Background worker responsible for encrypted storage, Matrix operations,
 * device management, timeline updates and media retrieval.
 *
 * Backend owns this object and moves it to a dedicated QThread.
 * Operations should therefore be dispatched through queued connections
 * rather than called directly from the QML/UI thread.
 *
 * The Rust Matrix client is managed by this class through the FFI.
 */
class StorageWorker : public QObject
{
    Q_OBJECT

public:
    explicit StorageWorker(QObject *parent = nullptr);
    ~StorageWorker() override;

    void setRtcCameraOpenGLContext(
        QOpenGLContext *context,
        QOffscreenSurface *surface
    );
    bool makeRtcCameraOpenGLContextCurrent(
        QOpenGLContext **previousContext = nullptr,
        QSurface **previousSurface = nullptr
    );
    void releaseRtcCameraOpenGLContext(
        QOpenGLContext *previousContext = nullptr,
        QSurface *previousSurface = nullptr
    );
    void recordRtcNativeGlFrame() { m_rtcNativeGlFrameCount.fetchAndAddRelaxed(1); }

public slots:

    // ---------------------------------------------------------
    // Encrypted storage operations
    // ---------------------------------------------------------

    void openStorage(const QString &passphrase, bool onlySendToVerifiedUsers);
    void pollMatrixSessionRestore();
    void setRtcAllowUnverifiedDevices(bool enabled);
    void closeStorage();
    void setApplicationActive(bool active);

    // The implementation must validate the deletion target before
    // performing recursive filesystem operations.
    void deleteAllData(const QString &path);


    // ---------------------------------------------------------
    // Matrix account operations
    // ---------------------------------------------------------

    void loginMatrix(
        const QString &homeserver,
        const QString &username,
        const QString &password,
        bool onlySendToVerifiedUsers
    );

    void logoutMatrix();
    void listMatrixAccounts();
    void addMatrixAccount(const QString &accountId, const QString &homeserver, const QString &username, const QString &password, bool onlySendToVerifiedUsers);
    void reauthenticateMatrixAccount(const QString &accountId, const QString &password);
    void switchMatrixAccount(const QString &accountId);
    void removeMatrixAccount(const QString &accountId);

    void setPushToken(const QString &token);
    void setPushPrivacyLevel(const QString &privacyLevel);
    void setPushShowCallerName(bool enabled);
    void setPushNotificationsEnabled(bool enabled);


    // ---------------------------------------------------------
    // Matrix devices, rooms and timelines
    // ---------------------------------------------------------

    void fetchMatrixAccountProfile();
    void fetchMatrixAccountEmails();
    void requestAddMatrixAccountEmail(const QString &email);
    void completeMatrixAccountEmail(const QString &password);
    void removeMatrixAccountEmail(const QString &email);
    void fetchMatrixUserProfile(const QString &userId);
    void setMatrixAccountPronouns(const QString &pronouns);
    void setMatrixAccountTimeZone(const QString &timeZone);
    void setMatrixAccountDescription(const QString &description);
    void setMatrixAccountDisplayName(const QString &displayName);
    void uploadMatrixAccountAvatar(const QString &fileUrl);
    void removeMatrixAccountAvatar();
    void fetchMatrixDevices();
    void requestDeviceVerification(const QString &deviceId);
    void renameMatrixDevice(
        const QString &deviceId,
        const QString &displayName
    );
    void checkMatrixDeviceManagementUrl(const QString &deviceId);
    void revokeMatrixDevice(
        const QString &deviceId,
        const QString &password
    );
    void logoutAllMatrixDevices();
    void exportMatrixRoomKeys(const QString &path, const QString &password);
    void importMatrixRoomKeys(const QString &path, const QString &password);

    void fetchMatrixRooms();
    void syncMatrixRooms();
    void resumeMatrixSync();
    void fetchRoomTimeline(const QString &roomId, quint64 requestId);
    void fetchRoomMembers(const QString &roomId, const QString &userId);
    void fetchSharedRoomMemberships(const QStringList &roomIds, const QString &userId);
    void deactivateRoomTimeline(const QString &roomId);
    void refreshRoomTimeline(const QString &roomId);
    void leaveMatrixRoom(const QString &roomId);
    void inviteUserToRoom(const QString &roomId, const QString &userId);
    void setRoomNotificationsMuted(const QString &roomId, bool muted);
    void paginateRoomTimeline(const QString &roomId, quint64 requestId);
    void markRoomAsRead(const QString &roomId, bool sendPublicReceipt);
    void sendRoomMessage(const QString &roomId, const QString &message, const QStringList &mentionUserIds);
    void createRoomPoll(const QString &roomId, const QString &question, const QStringList &answers, int maxSelections, bool disclosed);
    void voteRoomPoll(const QString &roomId, const QString &pollEventId, const QStringList &answerIds);
    void endRoomPoll(const QString &roomId, const QString &pollEventId);
    void watchRoomTyping(const QString &roomId);
    void setRoomTyping(const QString &roomId, bool typing);
    void pollRoomTyping();
    void createDirectChat(const QString &userId, bool encrypted);
    void createSpace(const QString &name, const QString &topic, const QString &parentSpaceId, bool isPublic, const QString &avatarUrl);
    void createRoom(const QString &name, const QString &topic, const QString &parentSpaceId, bool isPublic, const QString &avatarUrl);
    void declineRtcCall(const QString &roomId, const QString &eventId);
    void acceptRtcCall(const QString &roomId);
    void joinRtcRoom(const QString &roomId);
    void leaveRtcRoom(const QString &roomId);
    void startRtcAudio(
        const QString &roomId,
        bool echoCancellationEnabled = true,
        bool noiseSuppressionEnabled = true,
        bool highPassFilterEnabled = true,
        bool automaticMicrophoneGainEnabled = false
    );
    void setRtcAudioProcessingOptions(
        const QString &roomId,
        bool echoCancellationEnabled,
        bool noiseSuppressionEnabled,
        bool highPassFilterEnabled,
        bool automaticMicrophoneGainEnabled
    );
    void stopRtcAudio(const QString &roomId);
    void setRtcAudioMuted(const QString &roomId, bool muted);
    void setRtcMicrophoneGain(qreal gain);
    void setRtcScreenShareAudioGain(qreal gain);
    void setRtcMicrophoneDevice(const QString &deviceName);
    void captureRtcMicrophoneAudio();
    void startRtcVideo(const QString &roomId, int width, int height);
    void startRtcBackgroundCamera(const QString &roomId, const QString &deviceId);
    void stopRtcBackgroundCamera(const QString &roomId);
    void startRtcScreenShare(const QString &roomId, int width, int height, bool includeDeviceAudio);
    void stopRtcScreenShare(const QString &roomId);
    void pollRtcScreenShareStop();
    // Called directly by the Qt Quick video-filter render thread while its GL context is current.
    void processRtcCameraFrame(const QVideoFrame &frame);
    void processRtcCameraImage(const QString &roomId, const QImage &image);
    void switchRtcCamera(const QString &roomId);
    void pushRtcVideoFrame(
        const QString &roomId,
        int width,
        int height,
        const QByteArray &i420,
        bool nativeCameraFrame = false,
        bool localCameraFrame = false
    );
    void stopRtcVideo(const QString &roomId);

    void sendRoomAttachment(
        const QString &requestKey,
        const QString &roomId,
        const QString &fileUrl,
        const QString &caption
    );
    void sendRoomVoiceMessage(
        const QString &requestKey,
        const QString &roomId,
        const QString &fileUrl,
        qint64 durationMs
    );

    void toggleRoomReaction(
        const QString &roomId,
        const QString &eventId,
        const QString &reactionKey
    );

    void sendRoomReply(
        const QString &roomId,
        const QString &eventId,
        const QString &message,
        const QStringList &mentionUserIds
    );
    void editRoomMessage(
        const QString &roomId,
        const QString &eventId,
        const QString &message
    );
    void redactRoomEvent(
        const QString &roomId,
        const QString &eventId
    );


    // ---------------------------------------------------------
    // Matrix end-to-end device verification
    // ---------------------------------------------------------

    void acceptVerificationRequest(
        const QString &userId,
        const QString &flowId
    );

    void cancelVerificationRequest(
        const QString &userId,
        const QString &flowId
    );

    void confirmVerification(
        const QString &userId,
        const QString &flowId
    );

    void mismatchVerification(
        const QString &userId,
        const QString &flowId
    );


    // Called by the worker-thread timer to process retained
    // Matrix timeline subscriptions.
    void pollRoomTimelineUpdates();
    void pollRtcRemoteVideoFrames();
    void pollRtcRemoteAudioFrames();


    // ---------------------------------------------------------
    // Matrix media and avatar retrieval
    // ---------------------------------------------------------

    void fetchRoomAvatar(
        const QString &roomId,
        const QString &mxcUri,
        quint32 width,
        quint32 height
    );

    void fetchSenderAvatar(
        const QString &requestKey,
        const QString &mxcUri,
        quint32 width,
        quint32 height
    );

    void fetchMessageImage(
        const QString &requestKey,
        const QString &mediaSourceJson
    );

    void exportMessageImage(
        const QString &requestKey,
        const QString &mediaSourceJson,
        const QString &mimeType,
        const QString &fileName
    );

    void fetchMessageThumbnail(
        const QString &requestKey,
        const QString &mediaSourceJson,
        quint32 width,
        quint32 height
    );

    void fetchMessageVideo(
        const QString &requestKey,
        const QString &mediaSourceJson,
        const QString &mimeType
    );

    void fetchMessagePdf(
        const QString &requestKey,
        const QString &mediaSourceJson
    );


signals:
    void rtcScreenShareMirCleanupFinished();

    // ---------------------------------------------------------
    // Encrypted storage results
    // ---------------------------------------------------------

    void storageOpened();
    void roomCacheLoaded(const QString &json);
    void sessionRestoreStarted();
    void storageClosed();
    void storageFailed(const QString &error);
    void sessionRestored(bool restored);

    void dataDeletionFinished(
        bool deleted,
        bool storageWasUnlocked,
        bool logoutAttempted,
        bool logoutSucceeded,
        const QString &logoutError,
        const QString &deletionError
    );


    // ---------------------------------------------------------
    // Matrix account results
    // ---------------------------------------------------------

    void matrixLoginSucceeded();
    void matrixLogoutSucceeded();
    void matrixAccountsUpdated(const QString &json, const QString &error);
    void matrixAccountReauthenticated(const QString &accountId, const QString &error);
    void matrixActiveAccountChanged(const QString &accountId, const QString &error);


    // ---------------------------------------------------------
    // Matrix device and room results
    // ---------------------------------------------------------

    void matrixAccountProfileUpdated(const QString &json, const QString &error);
    void matrixUserProfileUpdated(const QString &userId, const QString &json, const QString &error);
    void matrixAccountProfileChangeFinished(const QString &action, const QString &error);
    void matrixAccountEmailsUpdated(const QString &json, const QString &error);
    void matrixAccountEmailActionFinished(const QString &action, const QString &email, const QString &error);
    void matrixDevicesUpdated(const QString &json, const QString &error);

    /*
     * finished distinguishes the cached room response from the
     * completed homeserver synchronisation response.
     * Backend relies on this cached-first loading sequence.
     */
    void matrixRoomsUpdated(const QString &json, bool finished);
    void matrixRoomsFailed(const QString &error);
    void matrixSyncResumeFinished(const QString &error);
    void matrixRoomLeaveFinished(const QString &roomId, const QString &error);
    void matrixRoomInviteFinished(const QString &roomId, const QString &userId, const QString &error);
    void matrixRoomNotificationsMuteFinished(const QString &roomId, bool muted, const QString &error);

    void matrixRoomMembersUpdated(const QString &roomId, const QString &json, const QString &error);
    void sharedRoomMembershipsUpdated(const QString &json, const QString &error);

    void matrixTimelineUpdated(
        const QString &roomId,
        quint64 requestId,
        const QString &json,
        const QString &error
    );

    void matrixOlderTimelineUpdated(
        const QString &roomId,
        quint64 requestId,
        const QString &json,
        const QString &error
    );

    void matrixTypingUsersChanged(const QString &roomId, const QStringList &userIds);

    void matrixMessageSent(
        const QString &roomId,
        const QString &eventId,
        const QString &error
    );
    void matrixPollActionFinished(
        const QString &roomId,
        const QString &eventId,
        const QString &error
    );
    void matrixDirectChatCreated(const QString &roomId, const QString &error);
    void matrixSpaceCreated(const QString &roomId, const QString &error);
    void matrixRoomCreated(const QString &roomId, const QString &error);

    void matrixAttachmentSent(
        const QString &requestKey,
        const QString &roomId,
        const QString &eventId,
        const QString &error
    );

    void matrixAttachmentProgress(
        const QString &requestKey,
        const QString &roomId,
        quint64 current,
        quint64 total
    );

    void matrixReactionToggled(
        const QString &roomId,
        const QString &eventId,
        const QString &reactionKey,
        bool added,
        const QString &error
    );

    void matrixMessageActionFinished(
        const QString &roomId,
        const QString &eventId,
        const QString &action,
        const QString &error
    );

    // Live subscription updates are forwarded to Backend, which
    // also passes relevant events to NotificationManager.
    void matrixLiveTimelineUpdated(const QString &json);

    // MatrixRTC membership changes are forwarded separately from timeline events.
    void matrixRtcMembershipsUpdated(const QString &json);
    void matrixRtcActionFinished(const QString &roomId, const QString &error);

    // LiveKit audio events and audio-session actions are separate from MatrixRTC presence.
    void matrixRtcAudioEventsUpdated(const QString &json);
    void matrixRtcAudioActionFinished(const QString &roomId, const QString &error);
    void matrixRtcVideoActionFinished(const QString &roomId, const QString &error);
    void matrixRtcBackgroundCameraActionFinished(
        const QString &roomId,
        bool running,
        const QString &deviceId,
        const QString &error
    );
    void matrixRtcScreenShareActionFinished(const QString &roomId, const QString &error);
    void matrixRtcRemoteVideoFrame(
        const QString &roomId,
        const QString &identity,
        const QString &source,
        int width,
        int height,
        const QByteArray &i420
    );
    void matrixRtcLocalVideoFrame(
        const QString &roomId,
        int width,
        int height,
        const QByteArray &i420
    );

    void matrixDeviceVerificationFinished(
        const QString &deviceId,
        const QString &error
    );

    void matrixDeviceRenameFinished(
        const QString &deviceId,
        const QString &error
    );

    void matrixDeviceRevocationFinished(
        const QString &deviceId,
        const QString &error
    );
    void matrixAllDevicesLogoutFinished(const QString &error);
    void matrixRoomKeysExported(const QString &path, const QString &error);
    void matrixRoomKeysImported(quint64 imported, quint64 total, const QString &error);

    void matrixDeviceManagementUrlReady(
        const QString &deviceId,
        const QString &url,
        const QString &error
    );

    void matrixVerificationActionFinished(
        const QString &userId,
        const QString &flowId,
        const QString &action,
        const QString &error
    );


    // ---------------------------------------------------------
    // Matrix media results
    // ---------------------------------------------------------

    void roomAvatarRetrieved(
        const QString &roomId,
        const QString &dataUrl
    );

    void roomAvatarFailed(
        const QString &roomId,
        const QString &error
    );

    void senderAvatarRetrieved(
        const QString &requestKey,
        const QString &dataUrl
    );

    void senderAvatarFailed(
        const QString &requestKey,
        const QString &error
    );

    void messageImageRetrieved(
        const QString &requestKey,
        const QString &dataUrl
    );

    void messageImageFailed(
        const QString &requestKey,
        const QString &error
    );

    void messageImageExported(
        const QString &requestKey,
        const QString &fileUrl,
        const QString &fileName
    );

    void messageImageExportFailed(
        const QString &requestKey,
        const QString &error
    );

    void messageThumbnailRetrieved(
        const QString &requestKey,
        const QString &dataUrl
    );

    void messageThumbnailFailed(
        const QString &requestKey,
        const QString &error
    );

    void messageVideoRetrieved(
        const QString &requestKey,
        const QString &fileUrl
    );

    void messageVideoFailed(
        const QString &requestKey,
        const QString &error
    );

    void messagePdfRetrieved(const QString &requestKey, const QString &fileUrl);
    void messagePdfFailed(const QString &requestKey, const QString &error);


private:
    void stopRtcCamera();
    void finishRtcBackgroundCameraStop();
    void checkRtcBackgroundCameraUnload(
        const QPointer<QCamera> &cameraGuard,
        quint64 cameraGeneration
    );
    void finishRtcCameraSwitch(const QString &roomId, const QString &deviceId);
    void stopRtcScreenShareCapture(const QString &releaseRoomId = QString(), bool forceMirRelease = false);
    void releaseRtcScreenShareMirConnection(const QString &roomId, bool force = false);
    void beginRtcScreenShareUnpublish(const QString &roomId, const QString &completionError);
    bool startRtcScreenShareAudioCapture(const QString &roomId, QString *error);
    void captureRtcScreenShareAudio();
    void captureRtcScreenShareFrame();

    /*
     * Common signature for Rust verification actions.
     * The final argument receives a Rust-allocated error string,
     * which must be released using the appropriate FFI function.
     */
    using VerificationAction = int32_t (*)(
        AstroMatrixClient *,
        const char *,
        const char *,
        char **
    );

    void runVerificationAction(
        const QString &userId,
        const QString &flowId,
        const QString &actionName,
        VerificationAction action
    );


    // Register the retained push token when the Matrix client
    // and authenticated session are ready.
    void registerPushTokenIfReady();
    void completeMatrixAccountRemoval(const QString &accountId);


    // ---------------------------------------------------------
    // Worker-owned state
    // ---------------------------------------------------------

    // Rust Matrix client; its lifecycle is managed through the FFI.
    // The registry owns every Matrix manager; m_matrixClient is a borrowed active-account pointer.
    AstroAccountHandler *m_accountHandler = nullptr;
    AstroMatrixClient *m_matrixClient = nullptr;
    QString m_accountsRoot;
    QString m_activeAccountId = QStringLiteral("primary");
    bool m_legacySessionMigrationPending = false;
    QOpenGLContext *m_rtcCameraOpenGLContext = nullptr;
    QOffscreenSurface *m_rtcCameraOffscreenSurface = nullptr;
    QMutex m_rtcCameraFrameMutex;
    QCamera *m_rtcCamera = nullptr;
    // Invalidates queued callbacks from prior native camera instances.
    quint64 m_rtcCameraGeneration = 0;
    QTimer *m_rtcBackgroundCameraWatchdogTimer = nullptr;
    QAtomicInt m_rtcNativeGlFrameCount{0};
    int m_rtcNativeGlWatchdogPreviousCount = 0;
    int m_rtcNativeGlWatchdogTicks = 0;
    bool m_rtcBackgroundCameraStartPending = false;
    QString m_rtcBackgroundCameraPendingRoomId;
    QString m_rtcBackgroundCameraPendingDeviceId;
    bool m_rtcBackgroundCameraStopPending = false;
    QString m_rtcBackgroundCameraStopRoomId;
    int m_rtcBackgroundCameraUnloadAttempts = 0;
    bool m_rtcBackgroundCameraRestartAfterStop = false;
    QString m_rtcBackgroundCameraRestartRoomId;
    QString m_rtcBackgroundCameraRestartDeviceId;
    bool m_rtcStopVideoAfterBackgroundUnload = false;
    QString m_rtcStopVideoAfterBackgroundUnloadRoomId;
    bool m_rtcStopAudioAfterBackgroundUnload = false;
    QString m_rtcStopAudioAfterBackgroundUnloadRoomId;
    bool m_rtcStartVideoAfterBackgroundUnload = false;
    QString m_rtcStartVideoAfterBackgroundUnloadRoomId;
    int m_rtcStartVideoAfterBackgroundUnloadWidth = 0;
    int m_rtcStartVideoAfterBackgroundUnloadHeight = 0;
    bool m_rtcSwitchCameraAfterBackgroundUnload = false;
    QString m_rtcSwitchCameraAfterBackgroundUnloadRoomId;
    QString m_rtcSwitchCameraAfterBackgroundUnloadDeviceId;
    RtcCameraVideoSurface *m_rtcVideoSurface = nullptr;
    QString m_rtcVideoRoomId;
    QString m_rtcAudioRoomId;
    QAudioInput *m_rtcMicrophoneInput = nullptr;
    QIODevice *m_rtcMicrophoneDevice = nullptr;
    QByteArray m_rtcMicrophoneBuffer;
    QString m_rtcMicrophoneRoomId;
    int m_rtcMicrophoneSampleRate = 48000;
    int m_rtcMicrophoneChannels = 2;
    qreal m_rtcMicrophoneGain = 1.0;
    bool m_rtcEchoCancellationEnabled = true;
    bool m_rtcAutomaticMicrophoneGainEnabled = false;
    QString m_rtcMicrophoneDeviceName;
    QString m_rtcJoinedRoomId;
    int m_rtcVideoWidth = 0;
    int m_rtcVideoHeight = 0;
    QString m_rtcScreenShareRoomId;
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    // Mir is deliberately owned by this child process, never by QtUbuntu's
    // application process. stdout carries a framed RGBA stream.
    QProcess *m_rtcScreenShareHelper = nullptr;
    QByteArray m_rtcScreenShareHelperBuffer;
    bool m_rtcScreenShareHelperHeaderReady = false;
    bool m_rtcScreenShareIncludeDeviceAudio = false;
    bool m_rtcScreenShareStopping = false;
#endif
    QTimer *m_rtcScreenShareTimer = nullptr;
    QTimer *m_rtcScreenShareStopPollTimer = nullptr;
    QTimer *m_rtcScreenShareDeferredReleaseTimer = nullptr;
    bool m_applicationActive = true;
    QString m_rtcScreenShareDeferredReleaseRoomId;
    // LiveKit unpublish and Mir resource release run independently;
    // a new capture waits for both teardown stages to complete.
    QString m_rtcScreenShareStopPendingRoomId;
    QString m_rtcScreenShareStopCompletionError;
    bool m_rtcScreenShareUnpublishStarted = false;
    bool m_rtcScreenShareUnpublishFinished = false;
    int m_rtcScreenShareWidth = 0;
    int m_rtcScreenShareHeight = 0;
    bool m_rtcScreenShareStartPending = false;
    bool m_rtcScreenShareResumePending = false;
    // Invalidates queued timer/timeout callbacks from an older capture session.
    quint64 m_rtcScreenShareGeneration = 0;
    QByteArray m_rtcScreenShareLastFrame;
    QElapsedTimer m_rtcScreenShareLastFrameSent;
    // Aggregate screen-share stage timings; emitted every five seconds.
    QElapsedTimer m_rtcScreenSharePerfWindow;
    quint64 m_rtcScreenSharePerfFrames = 0;
    qint64 m_rtcScreenSharePerfMapUs = 0;
    qint64 m_rtcScreenSharePerfCompareUs = 0;
    qint64 m_rtcScreenSharePerfCopyConvertUs = 0;
    qint64 m_rtcScreenSharePerfSubmitUs = 0;
    QAudioOutput *m_rtcRemoteAudioOutput = nullptr;
    QIODevice *m_rtcRemoteAudioDevice = nullptr;
    QByteArray m_rtcRemoteAudioPending;
    QByteArray m_rtcRemoteAudioReferencePending;
    bool m_loggedFirstRemoteRtcAudioFrame = false;
    QElapsedTimer m_rtcEchoReferenceDiagnosticsTimer;
    quint64 m_rtcEchoReferenceFramesSubmitted = 0;
    quint64 m_rtcLateEchoReferenceFrames = 0;
    quint64 m_rtcMicrophoneFramesProcessed = 0;
    int m_rtcLastRenderDelayMs = 0;
    int m_rtcLastCaptureDelayMs = 0;

#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    std::unique_ptr<PulseAudioScreenShareCapture> m_rtcScreenShareAudioCapture;
    QTimer *m_rtcScreenShareAudioTimer = nullptr;
    // One bounded CPU-only conversion job at a time; all Matrix/LiveKit FFI
    // remains serialized on this StorageWorker thread.
    QThreadPool m_rtcScreenShareConversionPool;
    QAtomicInt m_rtcScreenShareConversionPending{0};
#endif
    QByteArray m_rtcScreenShareAudioBuffer;
    QString m_rtcScreenShareAudioRoomId;
    QElapsedTimer m_rtcScreenShareAudioDiagnosticsTimer;
    quint64 m_rtcScreenShareAudioDiagnosticBytes = 0;
    quint64 m_rtcScreenShareAudioDiagnosticFrames = 0;
    long double m_rtcScreenShareAudioDiagnosticSquares = 0.0L;
    quint64 m_rtcScreenShareAudioDiagnosticSamples = 0;
    qreal m_rtcScreenShareAudioGain = 1.0;

    // Retained push notification configuration.
    QByteArray m_pushToken;
    QString m_pushPrivacyLevel = "sender_room";
    bool m_pushShowCallerName = true;
    bool m_pushNotificationsEnabled = true;

    // Polls retained timeline subscriptions on this worker's thread.
    QTimer *m_timelinePollTimer = nullptr;
    QTimer *m_typingPollTimer = nullptr;
    QString m_typingRoomId;
    QStringList m_lastTypingUsers;
    QTimer *m_rtcVideoPollTimer = nullptr;
    QTimer *m_rtcAudioPollTimer = nullptr;
    bool m_loggedFirstRemoteRtcFrame = false;

    // Retained only while encrypted storage is unlocked.
    QByteArray m_storagePassphrase;
    QString m_storagePath;
    bool m_storagePassphraseVerified = false;
    bool m_storageOpenedNotified = false;
    QTimer *m_matrixRestorePollTimer = nullptr;
    bool m_matrixRestoreInProgress = false;
    QString m_pendingAccountRemovalId;
    // Short-lived Matrix 3PID verification state; never persisted or exposed to QML.
    QByteArray m_pendingContactEmailSecret;
    QString m_pendingContactEmailSid;
    QString m_pendingContactEmailAddress;

    // Storage may be unlocked without an authenticated Matrix session.
    bool m_matrixSessionActive = false;
    bool m_onlySendToVerifiedUsers = false;
};
