#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QByteArray>
#include <QPointer>
#include <QVariantMap>
#include <QHash>
#include <QAudioFormat>
#include <QVector>

class QThread;
class NativeAalCamera;
class QVideoFrame;
class QImage;
class StorageWorker;
class NotificationManager;
class NetworkDiagnostics;
class QNetworkAccessManager;
class QThreadPool;
class QAudioInput;
class QAudioOutput;
class QAudioDecoder;
class QFile;
class QTemporaryFile;

class Backend : public QObject
{
    Q_OBJECT

    Q_PROPERTY(
        bool storageReady
        READ storageReady
        NOTIFY storageReadyChanged
    )
    Q_PROPERTY(bool automaticStorageUnlockAvailable READ automaticStorageUnlockAvailable CONSTANT)
    Q_PROPERTY(bool requireStoragePasswordAtStartup READ requireStoragePasswordAtStartup NOTIFY requireStoragePasswordAtStartupChanged)
    Q_PROPERTY(
        int applicationState
        READ applicationState
        NOTIFY applicationStateChanged
    )
    Q_PROPERTY(bool onlySendToVerifiedUsers READ onlySendToVerifiedUsers NOTIFY onlySendToVerifiedUsersChanged)
    Q_PROPERTY(bool allowUnverifiedRtcDevices READ allowUnverifiedRtcDevices NOTIFY allowUnverifiedRtcDevicesChanged)
    Q_PROPERTY(QObject *rtcCamera READ rtcCamera NOTIFY rtcCameraChanged)
    Q_PROPERTY(QObject *networkDiagnostics READ networkDiagnostics CONSTANT)

public:
    explicit Backend(QObject *parent = nullptr);
    ~Backend() override;

    // ---------------------------------------------------------
    // General application and storage information
    // ---------------------------------------------------------

    Q_INVOKABLE QString status() const;
    Q_INVOKABLE QVariantMap developerInformation() const;
    Q_INVOKABLE QString rtcRingbackToneUrl() const;
    Q_INVOKABLE QString rtcConnectionToneUrl() const;
    Q_INVOKABLE QString rtcHangupToneUrl() const;
    Q_INVOKABLE int rtcCameraResolutionWidth() const;
    Q_INVOKABLE int rtcCameraResolutionHeight() const;
    Q_INVOKABLE void setRtcCameraResolution(int width, int height);
    Q_INVOKABLE qreal rtcMicrophoneGain() const;
    Q_INVOKABLE void setRtcMicrophoneGain(qreal gain);
    Q_INVOKABLE qreal rtcScreenShareAudioGain() const;
    Q_INVOKABLE void setRtcScreenShareAudioGain(qreal gain);
    Q_INVOKABLE QStringList rtcMicrophoneDevices() const;
    Q_INVOKABLE QString rtcMicrophoneDevice() const;
    Q_INVOKABLE void setRtcMicrophoneDevice(const QString &deviceName);
    Q_INVOKABLE QString prepareDataDirectory() const;
    Q_INVOKABLE bool hasExistingStorage() const;
    bool automaticStorageUnlockAvailable() const;
    bool requireStoragePasswordAtStartup() const;
    Q_INVOKABLE void setRequireStoragePasswordAtStartup(bool required);
    Q_INVOKABLE bool tryAutomaticStorageUnlock();
    Q_INVOKABLE QString secretServiceStatus() const;

    Q_INVOKABLE void testSecretService();

    bool storageReady() const;
    int applicationState() const;
    QObject *rtcCamera() const;
    QObject *networkDiagnostics() const;
    bool onlySendToVerifiedUsers() const;
    Q_INVOKABLE void setOnlySendToVerifiedUsers(bool enabled);
    bool allowUnverifiedRtcDevices() const;
    Q_INVOKABLE void setAllowUnverifiedRtcDevices(bool enabled);

    // ---------------------------------------------------------
    // Encrypted storage operations
    // ---------------------------------------------------------

    Q_INVOKABLE void openStorage(const QString &passphrase);
    Q_INVOKABLE void closeStorage();
    Q_INVOKABLE void deleteAllData();

    // ---------------------------------------------------------
    // Matrix account operations
    // ---------------------------------------------------------
    Q_INVOKABLE void checkMatrixDeviceManagementUrl(
        const QString &deviceId
    );

    Q_INVOKABLE void loginMatrix(
        const QString &homeserver,
        const QString &username,
        const QString &password
    );

    Q_INVOKABLE void logoutMatrix();
    Q_INVOKABLE void refreshMatrixAccounts();
    Q_INVOKABLE void addMatrixAccount(const QString &homeserver, const QString &username, const QString &password);
    Q_INVOKABLE void switchMatrixAccount(const QString &accountId);
    Q_INVOKABLE void reauthenticateMatrixAccount(const QString &accountId, const QString &password);
    Q_INVOKABLE void removeMatrixAccount(const QString &accountId);
    Q_INVOKABLE void refreshMatrixAccountProfile();
    Q_INVOKABLE void refreshMatrixAccountEmails();
    Q_INVOKABLE void addMatrixAccountEmail(const QString &email);
    Q_INVOKABLE void completeMatrixAccountEmail(const QString &password = QString());
    Q_INVOKABLE void removeMatrixAccountEmail(const QString &email);
    Q_INVOKABLE void requestMatrixUserProfile(const QString &userId);
    Q_INVOKABLE QString systemTimeZoneId() const;
    Q_INVOKABLE QString formatTimeInTimeZone(const QString &timeZone) const;
    Q_INVOKABLE void setMatrixAccountTimeZone(const QString &timeZone);
    Q_INVOKABLE void setMatrixAccountPronouns(const QString &pronouns);
    Q_INVOKABLE void setMatrixAccountDescription(const QString &description);
    Q_INVOKABLE void setMatrixAccountDisplayName(const QString &displayName);
    Q_INVOKABLE void uploadMatrixAccountAvatar(const QString &fileUrl);
    Q_INVOKABLE void removeMatrixAccountAvatar();
    Q_INVOKABLE void setPushToken(const QString &token);
    Q_INVOKABLE void setPushPrivacyLevel(const QString &privacyLevel);
    Q_INVOKABLE void setPushNotificationsEnabled(bool enabled);

    // ---------------------------------------------------------
    // Matrix rooms and Spaces
    // ---------------------------------------------------------

    Q_INVOKABLE bool refreshMatrixRooms();
    Q_INVOKABLE void resumeMatrixSync();

    // ---------------------------------------------------------
    // Matrix media and room avatars
    // ---------------------------------------------------------

    Q_INVOKABLE void requestRoomAvatar(
        const QString &roomId,
        const QString &mxcUri
    );

    Q_INVOKABLE void requestSenderAvatar(
        const QString &requestKey,
        const QString &mxcUri
    );

    Q_INVOKABLE void requestMessageImage(
        const QString &requestKey,
        const QString &mediaSourceJson
    );

    Q_INVOKABLE void exportMessageImage(
        const QString &requestKey,
        const QString &mediaSourceJson,
        const QString &mimeType,
        const QString &fileName
    );

    Q_INVOKABLE void requestMessageThumbnail(
        const QString &requestKey,
        const QString &mediaSourceJson,
        quint32 width,
        quint32 height
    );

    Q_INVOKABLE void requestMessageVideo(
        const QString &requestKey,
        const QString &mediaSourceJson,
        const QString &mimeType
    );
    Q_INVOKABLE void requestMessagePdf(const QString &requestKey, const QString &mediaSourceJson);
    Q_INVOKABLE void requestAudioWaveform(const QString &requestKey, const QString &fileUrl, int sampleCount = 40);
    Q_INVOKABLE void cancelAudioWaveform();
    Q_INVOKABLE void startVoiceRecording();
    Q_INVOKABLE void stopVoiceRecording();
    Q_INVOKABLE void cancelVoiceRecording();
    Q_INVOKABLE bool startWavPlayback(const QString &fileUrl);
    Q_INVOKABLE bool startDecodedAudioPlayback(const QString &fileUrl);
    Q_INVOKABLE void pauseWavPlayback();
    Q_INVOKABLE void resumeWavPlayback();
    Q_INVOKABLE void seekWavPlayback(qint64 positionMs);
    Q_INVOKABLE void stopWavPlayback();
    Q_INVOKABLE int openPdfDocument(const QString &fileUrl);
    Q_INVOKABLE QString renderPdfPage(int pageNumber, qreal scaleFactor);
    Q_INVOKABLE void closePdfDocument();
    Q_INVOKABLE bool copyFileTo(const QString &sourceUrl, const QString &destinationUrl);
    Q_INVOKABLE void openDesktopFileDialog(
        const QString &requestId,
        const QString &title,
        bool multiple
    );
    Q_INVOKABLE void saveDesktopFileDialog(
        const QString &requestId,
        const QString &title,
        const QString &suggestedName
    );

    Q_INVOKABLE void requestRoomTimeline(const QString &roomId);
    Q_INVOKABLE void requestRoomMembers(const QString &roomId, const QString &userId = QString());
    Q_INVOKABLE void requestSharedRoomMemberships(const QStringList &roomIds, const QString &userId);
    Q_INVOKABLE void releaseRoomTimeline(const QString &roomId);
    Q_INVOKABLE void requestRefreshRoomTimeline(const QString &roomId);
    Q_INVOKABLE void leaveMatrixRoom(const QString &roomId);
    Q_INVOKABLE void inviteUserToRoom(const QString &roomId, const QString &userId);
    Q_INVOKABLE bool roomNotificationsMuted(const QString &roomId) const;
    Q_INVOKABLE void setRoomNotificationsMuted(const QString &roomId, bool muted);
    Q_INVOKABLE bool copyTextToClipboard(const QString &text);
    Q_INVOKABLE quint64 requestOlderRoomTimeline(const QString &roomId);
    Q_INVOKABLE void markRoomAsRead(const QString &roomId);
    Q_INVOKABLE bool roomSendsReadReceipts(const QString &roomId) const;
    Q_INVOKABLE bool setRoomSendReadReceipts(const QString &roomId, bool enabled);
    Q_INVOKABLE void sendRoomMessage(const QString &roomId, const QString &message, const QStringList &mentionUserIds);
    Q_INVOKABLE void createRoomPoll(const QString &roomId, const QString &question, const QStringList &answers, int maxSelections, bool disclosed);
    Q_INVOKABLE void voteRoomPoll(const QString &roomId, const QString &pollEventId, const QStringList &answerIds);
    Q_INVOKABLE void endRoomPoll(const QString &roomId, const QString &pollEventId);
    Q_INVOKABLE void watchRoomTyping(const QString &roomId);
    Q_INVOKABLE void setRoomTyping(const QString &roomId, bool typing);
    Q_INVOKABLE void createDirectChat(const QString &userId, bool encrypted);
    Q_INVOKABLE void createSpace(const QString &name, const QString &topic, const QString &parentSpaceId, bool isPublic, const QString &avatarUrl);
    Q_INVOKABLE void createRoom(const QString &name, const QString &topic, const QString &parentSpaceId, bool isPublic, const QString &avatarUrl);
    Q_INVOKABLE void declineRtcCall(const QString &roomId, const QString &eventId);
    Q_INVOKABLE void acceptRtcCall(const QString &roomId);
    Q_INVOKABLE void joinRtcRoom(const QString &roomId);
    Q_INVOKABLE void leaveRtcRoom(const QString &roomId);
    Q_INVOKABLE void startRtcAudio(
        const QString &roomId,
        bool echoCancellationEnabled = true,
        bool noiseSuppressionEnabled = true,
        bool highPassFilterEnabled = true,
        bool automaticMicrophoneGainEnabled = false
    );
    Q_INVOKABLE void setRtcAudioProcessingOptions(
        const QString &roomId,
        bool echoCancellationEnabled,
        bool noiseSuppressionEnabled,
        bool highPassFilterEnabled,
        bool automaticMicrophoneGainEnabled
    );
    Q_INVOKABLE void stopRtcAudio(const QString &roomId);
    Q_INVOKABLE void setRtcAudioMuted(const QString &roomId, bool muted);

    Q_INVOKABLE void startRtcVideo(
        const QString &roomId,
        int width,
        int height
    );
    Q_INVOKABLE void stopRtcVideo(const QString &roomId);
    Q_INVOKABLE QStringList rtcCameraResolutions();
    Q_INVOKABLE void startRtcScreenShare(const QString &roomId, int width, int height, bool includeDeviceAudio);
    Q_INVOKABLE void stopRtcScreenShare(const QString &roomId);
    Q_INVOKABLE void switchRtcCamera(const QString &roomId);
    Q_INVOKABLE void startRtcBackgroundCamera(
        const QString &roomId,
        const QString &deviceId
    );
    Q_INVOKABLE void stopRtcBackgroundCamera(const QString &roomId);

    // Legacy Qt Quick filter entry point retained for the existing build target.
    void processRtcCameraFrame(const QString &roomId, const QVideoFrame &frame);
    Q_INVOKABLE void processRtcCameraImage(const QString &roomId, const QImage &image);

    Q_INVOKABLE void downloadGif(
        const QString &requestKey,
        const QString &url,
        const QString &fileName
    );
    Q_INVOKABLE void classifyGifFile(
        const QString &requestKey,
        const QString &fileUrl
    );
    Q_INVOKABLE void sendRoomAttachment(
        const QString &requestKey,
        const QString &roomId,
        const QString &fileUrl,
        const QString &caption
    );
    Q_INVOKABLE void sendRoomVoiceMessage(
        const QString &requestKey,
        const QString &roomId,
        const QString &fileUrl,
        qint64 durationMs
    );
    Q_INVOKABLE void toggleRoomReaction(
        const QString &roomId,
        const QString &eventId,
        const QString &reactionKey
    );

    Q_INVOKABLE void sendRoomReply(
        const QString &roomId,
        const QString &eventId,
        const QString &message,
        const QStringList &mentionUserIds
    );
    Q_INVOKABLE void editRoomMessage(
        const QString &roomId,
        const QString &eventId,
        const QString &message
    );
    Q_INVOKABLE void redactRoomEvent(
        const QString &roomId,
        const QString &eventId
    );

    // Matrix device verification
    Q_INVOKABLE void acceptVerificationRequest(const QString &userId, const QString &flowId);
    Q_INVOKABLE void cancelVerificationRequest(const QString &userId, const QString &flowId);
    Q_INVOKABLE void confirmVerification(const QString &userId, const QString &flowId);
    Q_INVOKABLE void refreshMatrixDevices();
    Q_INVOKABLE void requestDeviceVerification(const QString &deviceId);
    Q_INVOKABLE void renameMatrixDevice(const QString &deviceId, const QString &displayName);
    Q_INVOKABLE void revokeMatrixDevice(const QString &deviceId, const QString &password);
    Q_INVOKABLE void logoutAllMatrixDevices();
    Q_INVOKABLE void mismatchVerification(const QString &userId, const QString &flowId);
    Q_INVOKABLE QString matrixRoomKeyExportPath() const;
    Q_INVOKABLE void cleanupMatrixRoomKeyExport(const QString &path);
    Q_INVOKABLE void exportMatrixRoomKeys(const QString &path, const QString &password);
    Q_INVOKABLE void importMatrixRoomKeys(const QString &fileUrl, const QString &password);

signals:

    // ---------------------------------------------------------
    // Application and storage state
    // ---------------------------------------------------------

    void storageReadyChanged();
    void voiceRecordingReady(const QString &fileUrl, qint64 durationMs);
    void voiceRecordingFailed(const QString &error);
    void voiceRecordingStateChanged(bool recording);
    void requireStoragePasswordAtStartupChanged();
    void rtcCameraChanged();
    void storageStatusChanged(const QString &status);
    void secretServiceTestFinished(const QString &result);
    void dataDeleted();
    void dataDeletionFinished(
        bool deleted,
        bool storageWasUnlocked,
        bool logoutAttempted,
        bool logoutSucceeded,
        const QString &logoutError,
        const QString &deletionError
    );

    // ---------------------------------------------------------
    // Matrix account signals
    // ---------------------------------------------------------

    void matrixSessionRestored(bool restored);
    void matrixRoomCacheLoaded(const QString &json);
    void matrixSessionRestoreStarted();
    void matrixLoginSucceeded();
    void matrixLogoutSucceeded();
    void matrixAccountsRetrieved(const QString &json, const QString &error);
    void matrixActiveAccountChanged(const QString &accountId, const QString &error);
    void matrixAccountReauthenticationFinished(const QString &accountId, const QString &error);
    void requestMatrixDeviceManagementUrl(const QString &deviceId);
    void matrixDeviceManagementUrlReady(
        const QString &deviceId,
        const QString &url,
        const QString &error
    );
    // ---------------------------------------------------------
    // Matrix room and Space signals
    // ---------------------------------------------------------

    void matrixAccountProfileRetrieved(const QString &json, const QString &error);
    void matrixUserProfileRetrieved(const QString &userId, const QString &json, const QString &error);
    void matrixAccountProfileChangeFinished(const QString &action, const QString &error);
    void matrixAccountEmailsRetrieved(const QString &json, const QString &error);
    void matrixAccountEmailActionFinished(const QString &action, const QString &email, const QString &error);
    void matrixDevicesRetrieved(const QString &json, const QString &error);
    void matrixRoomsRetrieved(const QString &json, bool finished);

    void matrixRoomMembersRetrieved(const QString &roomId, const QString &json, const QString &error);
    void matrixSharedRoomsRetrieved(const QString &json, const QString &error);

    void matrixTimelineRetrieved(
        const QString &roomId,
        quint64 requestId,
        const QString &json,
        const QString &error
    );

    void matrixOlderTimelineRetrieved(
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
    void matrixRoomLeaveFinished(const QString &roomId, const QString &error);
    void matrixRoomInviteFinished(const QString &roomId, const QString &userId, const QString &error);
    void matrixRoomNotificationsMuteFinished(const QString &roomId, bool muted, const QString &error);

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

    // Incoming and updated room timeline events.
    void matrixLiveTimelineUpdated(const QString &json);
    // MatrixRTC membership snapshots, separate from timeline notifications.
    void matrixRtcMembershipsUpdated(const QString &json);
    void matrixRtcActionFinished(const QString &roomId, const QString &error);

    // LiveKit audio/camera events and actions are separate from MatrixRTC presence.
    void matrixRtcAudioEventsUpdated(const QString &json);
    void matrixRtcAudioActionFinished(const QString &roomId, const QString &error);

    void matrixRtcVideoActionFinished(
        const QString &roomId,
        const QString &error
    );
    void matrixRtcBackgroundCameraActionFinished(
        const QString &roomId,
        bool running,
        const QString &deviceId,
        const QString &error
    );
    void applicationActiveChanged(bool active);
    void applicationStateChanged(int state);
    void onlySendToVerifiedUsersChanged();
    void allowUnverifiedRtcDevicesChanged();
    void matrixRtcScreenShareActionFinished(
        const QString &roomId,
        const QString &error
    );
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

    void notificationReceived(
        const QString &sender,
        const QString &body,
        const QString &roomId,
        const QString &eventId
    );

    void matrixDeviceVerificationFinished(
        const QString &deviceId,
        const QString &error
    );

    void matrixDeviceRenameFinished(const QString &deviceId, const QString &error);
    void matrixDeviceRevocationFinished(const QString &deviceId, const QString &error);
    void matrixAllDevicesLogoutFinished(const QString &error);
    void matrixRoomKeysExported(const QString &path, const QString &error);
    void matrixRoomKeysImported(quint64 imported, quint64 total, const QString &error);
    void desktopFileDialogFinished(
        const QString &requestId,
        bool accepted,
        const QStringList &fileUrls,
        const QString &error
    );

    void matrixVerificationActionFinished(
        const QString &userId,
        const QString &flowId,
        const QString &action,
        const QString &error
    );

    // ---------------------------------------------------------
    // Matrix media signals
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
    void audioWaveformReady(const QString &requestKey, const QVariantList &levels);
    void audioWaveformFailed(const QString &requestKey, const QString &error);
    void wavPlaybackUpdated(qint64 positionMs, qint64 durationMs, bool playing);
    void wavPlaybackFinished();
    void wavPlaybackFailed(const QString &error);
    void messagePdfRetrieved(const QString &requestKey, const QString &fileUrl);
    void messagePdfFailed(const QString &requestKey, const QString &error);

    void gifDownloadFinished(
        const QString &requestKey,
        const QString &fileUrl,
        const QString &error
    );
    // status is "safe", "unsafe", or "unknown". Unknown is never a safe verdict.
    void gifClassificationFinished(
        const QString &requestKey,
        const QString &status,
        float unsafeProbability,
        const QString &error
    );

    // ---------------------------------------------------------
    // Requests sent to StorageWorker
    // ---------------------------------------------------------

    // Encrypted storage requests.
    void requestOpenStorage(const QString &passphrase, bool onlySendToVerifiedUsers);
    void requestCloseStorage();
    void requestSetRtcAllowUnverifiedDevices(bool enabled);

    // Matrix account requests.
    void requestLoginMatrix(
        const QString &homeserver,
        const QString &username,
        const QString &password,
        bool onlySendToVerifiedUsers
    );

    void requestLogoutMatrix();
    void requestListMatrixAccounts();
    void requestAddMatrixAccount(const QString &accountId, const QString &homeserver, const QString &username, const QString &password, bool onlySendToVerifiedUsers);
    void requestSwitchMatrixAccount(const QString &accountId);
    void requestReauthenticateMatrixAccount(const QString &accountId, const QString &password);
    void requestRemoveMatrixAccount(const QString &accountId);
    void requestSetPushToken(const QString &token);
    void requestSetPushPrivacyLevel(const QString &privacyLevel);
    void requestSetPushNotificationsEnabled(bool enabled);

    // Matrix room requests.
    void requestFetchMatrixAccountProfile();
    void requestFetchMatrixAccountEmails();
    void requestAddMatrixAccountEmail(const QString &email);
    void requestCompleteMatrixAccountEmail(const QString &password);
    void requestRemoveMatrixAccountEmail(const QString &email);
    void requestFetchMatrixUserProfile(const QString &userId);
    void requestSetMatrixAccountPronouns(const QString &pronouns);
    void requestSetMatrixAccountTimeZone(const QString &timeZone);
    void requestSetMatrixAccountDescription(const QString &description);
    void requestSetMatrixAccountDisplayName(const QString &displayName);
    void requestUploadMatrixAccountAvatar(const QString &fileUrl);
    void requestRemoveMatrixAccountAvatar();
    void requestFetchMatrixDevices();
    void requestStartDeviceVerification(const QString &deviceId);
    void requestRenameMatrixDevice(const QString &deviceId, const QString &displayName);
    void requestRevokeMatrixDevice(const QString &deviceId, const QString &password);
    void requestLogoutAllMatrixDevices();
    void requestExportMatrixRoomKeys(const QString &path, const QString &password);
    void requestImportMatrixRoomKeys(const QString &path, const QString &password);
    void requestFetchMatrixRooms();
    void requestSyncMatrixRooms();
    void requestResumeMatrixSync();
    void requestFetchRoomTimeline(const QString &roomId, quint64 requestId);
    void requestFetchRoomMembers(const QString &roomId, const QString &userId);
    void requestFetchSharedRoomMemberships(const QStringList &roomIds, const QString &userId);
    void requestReleaseRoomTimeline(const QString &roomId);
    void requestRefreshRoomTimelineWorker(const QString &roomId);
    void requestLeaveMatrixRoom(const QString &roomId);
    void requestInviteUserToRoom(const QString &roomId, const QString &userId);
    void requestSetRoomNotificationsMuted(const QString &roomId, bool muted);
    void requestPaginateRoomTimeline(const QString &roomId, quint64 requestId);
    void requestMarkRoomAsRead(const QString &roomId, bool sendPublicReceipt);
    void requestSendRoomMessage(const QString &roomId, const QString &message, const QStringList &mentionUserIds);
    void requestCreateRoomPoll(const QString &roomId, const QString &question, const QStringList &answers, int maxSelections, bool disclosed);
    void requestVoteRoomPoll(const QString &roomId, const QString &pollEventId, const QStringList &answerIds);
    void requestEndRoomPoll(const QString &roomId, const QString &pollEventId);
    void requestWatchRoomTyping(const QString &roomId);
    void requestSetRoomTyping(const QString &roomId, bool typing);
    void requestCreateDirectChat(const QString &userId, bool encrypted);
    void requestCreateSpace(const QString &name, const QString &topic, const QString &parentSpaceId, bool isPublic, const QString &avatarUrl);
    void requestCreateRoom(const QString &name, const QString &topic, const QString &parentSpaceId, bool isPublic, const QString &avatarUrl);
    void requestDeclineRtcCall(const QString &roomId, const QString &eventId);
    void requestAcceptRtcCall(const QString &roomId);
    void requestJoinRtcRoom(const QString &roomId);
    void requestLeaveRtcRoom(const QString &roomId);
    void requestStartRtcAudio(
        const QString &roomId,
        bool echoCancellationEnabled,
        bool noiseSuppressionEnabled,
        bool highPassFilterEnabled,
        bool automaticMicrophoneGainEnabled
    );
    void requestSetRtcAudioProcessingOptions(
        const QString &roomId,
        bool echoCancellationEnabled,
        bool noiseSuppressionEnabled,
        bool highPassFilterEnabled,
        bool automaticMicrophoneGainEnabled
    );
    void requestStopRtcAudio(const QString &roomId);
    void requestSetRtcAudioMuted(const QString &roomId, bool muted);
    void requestSetRtcMicrophoneGain(qreal gain);
    void requestSetRtcScreenShareAudioGain(qreal gain);
    void requestSetRtcMicrophoneDevice(const QString &deviceName);
   void requestStartRtcVideo(const QString &roomId, int width, int height);
   void requestStopRtcVideo(const QString &roomId);
   void requestStartRtcBackgroundCamera(
       const QString &roomId,
       const QString &deviceId
   );
   void requestStopRtcBackgroundCamera(const QString &roomId);
   void requestStartRtcScreenShare(const QString &roomId, int width, int height, bool includeDeviceAudio);
   void requestStopRtcScreenShare(const QString &roomId);
   void requestSwitchRtcCamera(const QString &roomId);

    void requestSendRoomAttachment(
        const QString &requestKey,
        const QString &roomId,
        const QString &fileUrl,
        const QString &caption
    );
    void requestSendRoomVoiceMessage(
        const QString &requestKey,
        const QString &roomId,
        const QString &fileUrl,
        qint64 durationMs
    );
    void requestToggleRoomReaction(
        const QString &roomId,
        const QString &eventId,
        const QString &reactionKey
    );

    void requestSendRoomReply(
        const QString &roomId,
        const QString &eventId,
        const QString &message,
        const QStringList &mentionUserIds
    );
    void requestEditRoomMessage(
        const QString &roomId,
        const QString &eventId,
        const QString &message
    );
    void requestRedactRoomEvent(
        const QString &roomId,
        const QString &eventId
    );

    void requestAcceptVerificationRequest(
        const QString &userId, const QString &flowId
    );
    void requestCancelVerificationRequest(
        const QString &userId, const QString &flowId
    );
    void requestConfirmVerification(
        const QString &userId, const QString &flowId
    );
    void requestMismatchVerification(
        const QString &userId, const QString &flowId
    );

    // Matrix media requests.
    void requestFetchRoomAvatar(
        const QString &roomId,
        const QString &mxcUri,
        quint32 width,
        quint32 height
    );

    void requestFetchSenderAvatar(
        const QString &requestKey,
        const QString &mxcUri,
        quint32 width,
        quint32 height
    );

    void requestFetchMessageImage(
        const QString &requestKey,
        const QString &mediaSourceJson
    );

    void requestExportMessageImage(
        const QString &requestKey,
        const QString &mediaSourceJson,
        const QString &mimeType,
        const QString &fileName
    );

    void requestFetchMessageThumbnail(
        const QString &requestKey,
        const QString &mediaSourceJson,
        quint32 width,
        quint32 height
    );

    void requestFetchMessageVideo(
        const QString &requestKey,
        const QString &mediaSourceJson,
        const QString &mimeType
    );
    void requestFetchMessagePdf(const QString &requestKey, const QString &mediaSourceJson);

private slots:
    void onDesktopFileDialogResponse(uint response, const QVariantMap &results);

private:
    void startWavPlaybackOutput(bool resumeAfterStart);

    quint64 m_nextTimelineRequestId = 0;
    QHash<QString, quint64> m_timelineRequestIds;
    QByteArray m_openPdfBytes;
    QAudioInput *m_voiceAudioInput = nullptr;
    QAudioOutput *m_wavPlaybackOutput = nullptr;
    QFile *m_wavPlaybackFile = nullptr;
    QAudioDecoder *m_audioPlaybackDecoder = nullptr;
    QTemporaryFile *m_decodedAudioFile = nullptr;
    QString m_decodedAudioTempPath;
    qint64 m_wavPlaybackDataOffset = 44;
    qint64 m_wavPlaybackDataBytes = 0;
    qint64 m_wavPlaybackBytesPerSecond = 0;
    qint64 m_wavPlaybackBasePositionMs = 0;
    QAudioDecoder *m_audioWaveformDecoder = nullptr;
    QString m_audioWaveformRequestKey;
    QVector<qreal> m_audioWaveformEnvelope;
    qreal m_audioWaveformBucketEnergy = 0.0;
    int m_audioWaveformBucketFrames = 0;
    int m_audioWaveformFramesPerBucket = 480;
    QAudioFormat m_voiceAudioFormat;
    QAudioFormat m_wavPlaybackFormat;
    QFile *m_voiceRecordingFile = nullptr;
    QString m_voiceRecordingPath;
    bool m_voiceRecordingFinalizing = false;

    QString m_desktopFileDialogRequestId;
    QString m_desktopFileDialogRequestPath;

    // ---------------------------------------------------------
    // Internal storage state
    // ---------------------------------------------------------

    bool m_storageReady = false;
    bool m_applicationActive = true;
    int m_applicationState = 4; // Qt::ApplicationActive
    bool m_storageOperationInProgress = false;
    bool m_matrixSessionActive = false;
    bool m_onlySendToVerifiedUsers = false;
    bool m_allowUnverifiedRtcDevices = false;
    QString m_pendingStoragePassphrase;

    // ---------------------------------------------------------
    // Worker thread
    // ---------------------------------------------------------

    QThread *m_storageThread = nullptr;
    StorageWorker *m_storageWorker = nullptr;
    NotificationManager *m_notificationManager = nullptr;
    NetworkDiagnostics *m_networkDiagnostics = nullptr;
    QNetworkAccessManager *m_gifNetworkAccessManager = nullptr;
    QThreadPool *m_gifClassifierPool = nullptr;
    int m_pendingGifClassifications = 0;

    // Direct libhybris preview callbacks remain independent of Qt Quick.
    NativeAalCamera *m_nativeRtcCamera = nullptr;
    QString m_rtcCameraRoomId;
    QString m_nativeRtcCameraDeviceId;
    bool m_rtcCameraSwitchPending = false;
    int m_rtcCameraOutputWidth = 480;
    int m_rtcCameraOutputHeight = 640;

    // ---------------------------------------------------------
    // Internal helpers
    // ---------------------------------------------------------

    void setStorageReady(bool ready);
};