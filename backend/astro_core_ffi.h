#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct AstroStorageManager AstroStorageManager;
typedef struct AstroMatrixClient AstroMatrixClient;
typedef struct AccountHandler AstroAccountHandler;
typedef struct AstroRtcI420Frame AstroRtcI420Frame;

typedef void (*AstroAttachmentProgressCallback)(
    void *context,
    uintptr_t current,
    uintptr_t total
);

const char *astro_get_status(void);

AstroStorageManager *astro_storage_open(
    const char *path,
    const char *passphrase,
    char **error_out
);

void astro_storage_close(AstroStorageManager *handle);

/* Encrypted, display-only room-list snapshot. */
int32_t astro_room_cache_load(
    const char *path,
    const char *passphrase,
    char **json_out,
    char **error_out
);
int32_t astro_room_cache_save(
    const char *path,
    const char *passphrase,
    const char *json,
    char **error_out
);
int32_t astro_room_cache_delete(
    const char *path,
    char **error_out
);

/*
 * Multi-account Matrix registry. Account IDs are stable Astro-local IDs.
 * The list result is JSON and must be released with astro_string_free().
 */
AstroAccountHandler *astro_account_handler_open(
    const char *accounts_root,
    char **error_out
);
void astro_account_handler_close(AstroAccountHandler *handle);
int32_t astro_account_handler_list(
    const AstroAccountHandler *handle,
    char **json_out,
    char **error_out
);
/* Borrowed client pointers are owned by the handler. Do not pass them to
 * astro_matrix_close(); they become invalid when the account is removed or
 * the handler is closed.
 */
AstroMatrixClient *astro_account_handler_get_client(
    AstroAccountHandler *handle,
    const char *account_id,
    char **error_out
);
AstroMatrixClient *astro_account_handler_get_active_client(
    AstroAccountHandler *handle,
    char **error_out
);
int32_t astro_account_handler_set_active(
    AstroAccountHandler *handle,
    const char *account_id,
    char **error_out
);
int32_t astro_account_handler_login(
    AstroAccountHandler *handle,
    const char *accounts_root,
    const char *account_id,
    const char *passphrase,
    const char *homeserver,
    const char *username,
    const char *password,
    int32_t only_send_to_verified_users,
    char **error_out
);
/* Returns 1 when restore starts, 0 when no session exists, -1 on error. */
int32_t astro_account_handler_restore(
    AstroAccountHandler *handle,
    const char *accounts_root,
    const char *account_id,
    const char *passphrase,
    int32_t only_send_to_verified_users,
    char **error_out
);
/* Returns 1 when ready, 0 while pending, -1 on error. */
int32_t astro_account_handler_restore_poll(
    AstroAccountHandler *handle,
    const char *account_id,
    char **error_out
);
/* Authentication states are included in account-handler JSON:
 * 0=healthy/unknown, 1=soft logout, 2=hard logout.
 * Re-authentication must be performed on a loaded account.
 */
int32_t astro_account_handler_reauthenticate(
    AstroAccountHandler *handle,
    const char *accounts_root,
    const char *account_id,
    const char *passphrase,
    const char *password,
    int32_t only_send_to_verified_users,
    char **error_out
);

/* Removes the account from the index and closes its local manager.
 * It does not delete encrypted account data or log out remotely.
 * Returns 1 when removed, 0 when not found, -1 on error.
 */
int32_t astro_account_handler_remove(
    AstroAccountHandler *handle,
    const char *account_id,
    char **error_out
);

AstroMatrixClient *astro_matrix_login(
    const char *path,
    const char *passphrase,
    const char *homeserver,
    const char *username,
    const char *password,
    int32_t only_send_to_verified_users,
    char **error_out
);

/*
 * Starts restoring the saved Matrix session.
 * Returns:
 *   1  Restore started; client_out receives the manager. Poll it using
 *      astro_matrix_restore_poll() until it returns 1 or -1.
 *   0  No saved session.
 *  -1  Error; error_out receives the message.
 */
int32_t astro_matrix_restore(
    const char *path,
    const char *passphrase,
    int32_t only_send_to_verified_users,
    AstroMatrixClient **client_out,
    char **error_out
);

/* Returns 0 while the asynchronous SDK room restore is pending, 1 on success, -1 on error. */
int32_t astro_matrix_restore_poll(
    AstroMatrixClient *handle,
    char **error_out
);

int32_t astro_matrix_device_management_url(
    AstroMatrixClient *handle,
    const char *device_id,
    char **url_out,
    char **error_out
);

int32_t astro_matrix_register_push_token(
    AstroMatrixClient *handle,
    const char *push_token,
    const char *privacy_level,
    int32_t show_caller_name,
    char **error_out
);

int32_t astro_matrix_unregister_push_token(
    AstroMatrixClient *handle,
    const char *push_token,
    char **error_out
);

char *astro_matrix_create_direct_chat(
    AstroMatrixClient *handle,
    const char *user_id,
    int32_t encrypted,
    char **error_out
);

int32_t astro_matrix_invite_user_to_room(AstroMatrixClient *handle, const char *room_id, const char *user_id, char **error_out);

char *astro_matrix_send_room_message(
    AstroMatrixClient *handle,
    const char *room_id,
    const char *message,
    const char *mention_user_ids_json,
    char **error_out
);

int32_t astro_matrix_subscribe_room_typing(AstroMatrixClient *handle, const char *room_id, char **error_out);
int32_t astro_matrix_unsubscribe_room_typing(AstroMatrixClient *handle, const char *room_id, char **error_out);
int32_t astro_matrix_set_room_typing(AstroMatrixClient *handle, const char *room_id, int32_t typing, char **error_out);
char *astro_matrix_poll_room_typing(AstroMatrixClient *handle, const char *room_id, char **error_out);

char *astro_matrix_send_room_attachment(
    AstroMatrixClient *handle,
    const char *room_id,
    const char *file_path,
    const char *content_type,
    const char *caption,
    AstroAttachmentProgressCallback progress_callback,
    void *progress_context,
    char **error_out
);


char *astro_matrix_send_room_voice_message(
    AstroMatrixClient *handle,
    const char *room_id,
    const char *file_path,
    uint64_t duration_ms,
    AstroAttachmentProgressCallback progress_callback,
    void *progress_context,
    char **error_out
);

/* Matrix reaction toggle: 1 added, 0 removed, -1 error. */
int32_t astro_matrix_toggle_room_reaction(
    AstroMatrixClient *handle,
    const char *room_id,
    const char *event_id,
    const char *reaction_key,
    char **error_out
);

/* Matrix message actions: 1 success, -1 error. */
int32_t astro_matrix_send_room_reply(
    AstroMatrixClient *handle,
    const char *room_id,
    const char *event_id,
    const char *message,
    const char *mention_user_ids_json,
    char **error_out
);

int32_t astro_matrix_edit_room_message(
    AstroMatrixClient *handle,
    const char *room_id,
    const char *event_id,
    const char *message,
    char **error_out
);

int32_t astro_matrix_redact_room_event(
    AstroMatrixClient *handle,
    const char *room_id,
    const char *event_id,
    char **error_out
);

/* Matrix device verification actions: 1 success, -1 error. */
int32_t astro_matrix_accept_verification_request(
    AstroMatrixClient *handle,
    const char *user_id,
    const char *flow_id,
    char **error_out
);

int32_t astro_matrix_cancel_verification_request(
    AstroMatrixClient *handle,
    const char *user_id,
    const char *flow_id,
    char **error_out
);

int32_t astro_matrix_confirm_verification(
    AstroMatrixClient *handle,
    const char *user_id,
    const char *flow_id,
    char **error_out
);

/* Change the display name of a registered Matrix device. */
int32_t astro_matrix_rename_device(
    AstroMatrixClient *handle,
    const char *device_id,
    const char *display_name,
    char **error_out
);

/* Sign out every device and session for the authenticated Matrix account. */
int32_t astro_matrix_logout_all_devices(AstroMatrixClient *handle, char **error_out);

/* Sign out another registered Matrix device using account password UIAA. */
int32_t astro_matrix_revoke_device(
    AstroMatrixClient *handle,
    const char *device_id,
    const char *password,
    char **error_out
);

/* Start SAS verification with a registered Matrix device. */
int32_t astro_matrix_request_device_verification(
    AstroMatrixClient *handle,
    const char *device_id,
    char **error_out
);

int32_t astro_matrix_mismatch_verification(
    AstroMatrixClient *handle,
    const char *user_id,
    const char *flow_id,
    char **error_out
);

char *astro_matrix_get_account_profile_json(
    AstroMatrixClient *handle,
    char **error_out
);

/* Matrix account contact information. */
char *astro_matrix_get_account_emails_json(
    AstroMatrixClient *handle,
    char **error_out
);
char *astro_matrix_request_account_email_token(
    AstroMatrixClient *handle,
    const char *email,
    char **error_out
);
int32_t astro_matrix_complete_account_email(
    AstroMatrixClient *handle,
    const char *client_secret,
    const char *sid,
    const char *password,
    char **error_out
);
int32_t astro_matrix_remove_account_email(
    AstroMatrixClient *handle,
    const char *email,
    char **error_out
);

/* Matrix extended profile fields. */
char *astro_matrix_get_user_profile_json(
    AstroMatrixClient *handle,
    const char *user_id,
    char **error_out
);
int32_t astro_matrix_set_account_pronouns(
    AstroMatrixClient *handle,
    const char *pronouns,
    char **error_out
);
int32_t astro_matrix_set_account_time_zone(
    AstroMatrixClient *handle,
    const char *time_zone,
    char **error_out
);

int32_t astro_matrix_set_account_description(
    AstroMatrixClient *handle,
    const char *description,
    char **error_out
);

/* Matrix account profile editing: 1 success, -1 error. */
int32_t astro_matrix_set_account_display_name(
    AstroMatrixClient *handle,
    const char *display_name,
    char **error_out
);
int32_t astro_matrix_upload_account_avatar(
    AstroMatrixClient *handle,
    const char *file_path,
    const char *content_type,
    char **error_out
);
int32_t astro_matrix_remove_account_avatar(
    AstroMatrixClient *handle,
    char **error_out
);

char *astro_matrix_get_devices_json(
    AstroMatrixClient *handle,
    char **error_out
);

char *astro_matrix_create_space(
    AstroMatrixClient *handle,
    const char *name,
    const char *topic,
    const char *parent_space_id,
    int32_t is_public,
    const char *avatar_path,
    char **error_out
);

char *astro_matrix_create_room(
    AstroMatrixClient *handle,
    const char *name,
    const char *topic,
    const char *parent_space_id,
    int32_t is_public,
    const char *avatar_path,
    char **error_out
);

char *astro_matrix_create_room_poll(
    AstroMatrixClient *handle,
    const char *room_id,
    const char *question,
    const char *answers_json,
    uint32_t max_selections,
    int32_t disclosed,
    char **error_out
);

char *astro_matrix_vote_room_poll(
    AstroMatrixClient *handle,
    const char *room_id,
    const char *poll_event_id,
    const char *answers_json,
    char **error_out
);

char *astro_matrix_end_room_poll(
    AstroMatrixClient *handle,
    const char *room_id,
    const char *poll_event_id,
    char **error_out
);

char *astro_matrix_get_rooms_json(
    AstroMatrixClient *handle,
    char **error_out
);

int32_t astro_matrix_resume_sync(
    AstroMatrixClient *handle,
    char **error_out
);

int32_t astro_matrix_pause_sync(
    AstroMatrixClient *handle,
    int32_t stop_rtc_sticky,
    char **error_out
);

char *astro_matrix_get_room_members_json(
    AstroMatrixClient *handle,
    const char *room_id,
    char **error_out
);

char *astro_matrix_sync_room_members_json(
    AstroMatrixClient *handle,
    const char *room_id,
    char **error_out
);

int32_t astro_matrix_room_has_joined_member(
    AstroMatrixClient *handle,
    const char *room_id,
    const char *user_id,
    char **error_out
);

char *astro_matrix_shared_room_memberships_json(
    AstroMatrixClient *handle,
    const char *room_ids_json,
    const char *user_id,
    char **error_out
);

char *astro_matrix_get_room_timeline_json(
    AstroMatrixClient *handle,
    const char *room_id,
    char **error_out
);

char *astro_matrix_refresh_room_timeline_json(
    AstroMatrixClient *handle,
    const char *room_id,
    char **error_out
);

int32_t astro_matrix_deactivate_room_timeline(
    AstroMatrixClient *handle,
    const char *room_id,
    char **error_out
);

int32_t astro_matrix_set_room_notifications_muted(
    AstroMatrixClient *handle,
    const char *room_id,
    int32_t muted,
    char **error_out
);

int32_t astro_matrix_leave_room(
    AstroMatrixClient *handle,
    const char *room_id,
    char **error_out
);

int32_t astro_matrix_mark_room_as_read(
    AstroMatrixClient *handle,
    const char *room_id,
    int32_t send_public_receipt,
    char **error_out
);

char *astro_matrix_paginate_room_timeline_json(
    AstroMatrixClient *handle,
    const char *room_id,
    char **error_out
);

char *astro_matrix_poll_room_timeline_updates_json(
    AstroMatrixClient *handle,
    char **error_out
);

int32_t astro_matrix_decline_rtc_call(
    AstroMatrixClient *handle,
    const char *room_id,
    const char *notification_event_id,
    char **error_out
);
int32_t astro_matrix_accept_rtc_call(AstroMatrixClient *handle, const char *room_id, char **error_out);
int32_t astro_matrix_join_rtc_room(AstroMatrixClient *handle, const char *room_id, char **error_out);
void astro_matrix_set_rtc_allow_unverified_devices(int32_t enabled);
int32_t astro_matrix_leave_rtc_room(AstroMatrixClient *handle, const char *room_id, char **error_out);
int32_t astro_matrix_start_rtc_audio(
    AstroMatrixClient *handle,
    const char *room_id,
    uint32_t sample_rate,
    uint32_t channels,
    int32_t echo_cancellation_enabled,
    int32_t noise_suppression_enabled,
    int32_t high_pass_filter_enabled,
    int32_t automatic_microphone_gain_enabled,
    char **error_out
);
int32_t astro_matrix_set_rtc_audio_processing_options(
    AstroMatrixClient *handle,
    const char *room_id,
    int32_t echo_cancellation_enabled,
    int32_t noise_suppression_enabled,
    int32_t high_pass_filter_enabled,
    int32_t automatic_microphone_gain_enabled,
    char **error_out
);
int32_t astro_matrix_push_rtc_remote_audio_reference_frame(
    AstroMatrixClient *handle,
    const char *room_id,
    const int16_t *pcm_data,
    uint64_t pcm_samples,
    uint32_t sample_rate,
    uint32_t channels,
    int32_t delay_ms,
    char **error_out
);
int32_t astro_matrix_push_rtc_microphone_audio_frame(
    AstroMatrixClient *handle,
    const char *room_id,
    const int16_t *pcm_data,
    uint64_t pcm_samples,
    int32_t capture_delay_ms,
    char **error_out
);
int32_t astro_matrix_start_rtc_video(
    AstroMatrixClient *handle,
    const char *room_id,
    uint32_t width,
    uint32_t height,
    char **error_out
);
int32_t astro_matrix_push_rtc_video_frame(
    AstroMatrixClient *handle,
    const char *room_id,
    uint32_t width,
    uint32_t height,
    const uint8_t *frame_data,
    uint64_t frame_data_len,
    char **error_out
);
int32_t astro_matrix_stop_rtc_video(
    AstroMatrixClient *handle,
    const char *room_id,
    char **error_out
);
int32_t astro_matrix_start_rtc_screenshare(
    AstroMatrixClient *handle,
    const char *room_id,
    uint32_t width,
    uint32_t height,
    int32_t include_device_audio,
    char **error_out
);
int32_t astro_matrix_push_rtc_screenshare_audio_frame(
    AstroMatrixClient *handle,
    const char *room_id,
    const int16_t *pcm_data,
    uint64_t pcm_samples,
    char **error_out
);
int32_t astro_matrix_create_rtc_screenshare_frame(
    uint32_t width, uint32_t height,
    AstroRtcI420Frame **frame_out,
    uint8_t **plane_y_out, uint32_t *stride_y_out,
    uint8_t **plane_u_out, uint32_t *stride_u_out,
    uint8_t **plane_v_out, uint32_t *stride_v_out,
    char **error_out
);
void astro_matrix_free_rtc_screenshare_frame(AstroRtcI420Frame *frame);
int32_t astro_matrix_submit_rtc_screenshare_frame(
    AstroMatrixClient *handle, const char *room_id,
    AstroRtcI420Frame *frame, char **error_out
);
int32_t astro_matrix_stop_rtc_screenshare(
    AstroMatrixClient *handle,
    const char *room_id,
    char **error_out
);
/* Returns 1 while teardown is pending, 0 when complete, -1 on error. */
int32_t astro_matrix_poll_rtc_screenshare_stop(
    AstroMatrixClient *handle,
    const char *room_id,
    char **error_out
);
int32_t astro_matrix_stop_rtc_audio(
    AstroMatrixClient *handle,
    const char *room_id,
    char **error_out
);
int32_t astro_matrix_set_rtc_audio_muted(
    AstroMatrixClient *handle,
    const char *room_id,
    int32_t muted,
    char **error_out
);
char *astro_matrix_poll_rtc_audio_events_json(
    AstroMatrixClient *handle,
    char **error_out
);

typedef struct AstroRtcAudioFrame {
    char *room_id;
    char *identity;
    uint32_t sample_rate;
    uint32_t channels;
    uint8_t *data;
    uintptr_t len;
} AstroRtcAudioFrame;

AstroRtcAudioFrame *astro_matrix_take_rtc_audio_frame(
    AstroMatrixClient *handle,
    char **error_out
);
void astro_matrix_rtc_audio_frame_free(AstroRtcAudioFrame *frame);

typedef struct AstroRtcVideoFrame {
    char *room_id;
    char *identity;
    char *source;
    uint32_t width;
    uint32_t height;
    uint8_t *data;
    uintptr_t len;
} AstroRtcVideoFrame;

AstroRtcVideoFrame *astro_matrix_take_rtc_video_frame(
    AstroMatrixClient *handle,
    char **error_out
);
void astro_matrix_rtc_video_frame_free(AstroRtcVideoFrame *frame);
char *astro_matrix_poll_rtc_memberships_json(
    AstroMatrixClient *handle,
    char **error_out
);

char *astro_matrix_get_cached_rooms_json(
    AstroMatrixClient *handle,
    char **error_out
);

/* Password-protected Matrix Megolm room-key export/import. */
int32_t astro_matrix_export_room_keys(
    AstroMatrixClient *handle,
    const char *path,
    const char *passphrase,
    char **error_out
);
int32_t astro_matrix_import_room_keys(
    AstroMatrixClient *handle,
    const char *path,
    const char *passphrase,
    uint64_t *imported_out,
    uint64_t *total_out,
    char **error_out
);

int32_t astro_matrix_logout(
    AstroMatrixClient *handle,
    char **error_out
);

/*
 * Downloads a thumbnail for a plain MXC media URI.
 *
 * Returns:
 *   1  Success; data_out/len_out contain the allocated bytes.
 *   0  Success, but the media response contained no bytes.
 *  -1  Error; error_out receives the message.
 *
 * The returned byte buffer must be released with astro_media_bytes_free().
 */
int32_t astro_matrix_thumbnail(
    AstroMatrixClient *handle,
    const char *mxc_uri,
    uint32_t width,
    uint32_t height,
    uint8_t **data_out,
    uintptr_t *len_out,
    char **error_out
);

/*
 * Downloads an image from a serialised Matrix MediaSource.
 * Supports both plain and encrypted media sources.
 *
 * Returns:
 *   1  Success; data_out/len_out contain the allocated bytes.
 *   0  Success, but the media response contained no bytes.
 *  -1  Error; error_out receives the message.
 *
 * The returned byte buffer must be released with astro_media_bytes_free().
 */
/*
 * Downloads a thumbnail from a serialised Matrix MediaSource.
 * Supports both plain and encrypted media sources.
 *
 * The returned byte buffer must be released with astro_media_bytes_free().
 */
int32_t astro_matrix_media_thumbnail(
    AstroMatrixClient *handle,
    const char *media_source_json,
    uint32_t width,
    uint32_t height,
    uint8_t **data_out,
    uintptr_t *len_out,
    char **error_out
);

int32_t astro_matrix_image(
    AstroMatrixClient *handle,
    const char *media_source_json,
    uint8_t **data_out,
    uintptr_t *len_out,
    char **error_out
);

/*
 * Downloads a video from a serialised Matrix MediaSource.
 * Supports both plain and encrypted media sources.
 *
 * Returns:
 *   1  Success; data_out/len_out contain the allocated bytes.
 *   0  Success, but the media response contained no bytes.
 *  -1  Error; error_out receives the message.
 *
 * The returned byte buffer must be released with astro_media_bytes_free().
 */
int32_t astro_matrix_video(
    AstroMatrixClient *handle,
    const char *media_source_json,
    uint8_t **data_out,
    uintptr_t *len_out,
    char **error_out
);

void astro_media_bytes_free(
    uint8_t *data,
    uintptr_t len
);

void astro_matrix_close(AstroMatrixClient *handle);

void astro_string_free(char *value);

#ifdef __cplusplus
}
#endif