use eyeball::SharedObservable;
use eyeball_im::VectorDiff;
use futures_util::{FutureExt, Stream, StreamExt};
use livekit::e2ee::{
    key_provider::{KeyDerivationAlgorithm, KeyProvider, KeyProviderOptions},
    E2eeOptions, EncryptionType,
};
use livekit::options::TrackPublishOptions;
use livekit::prelude::ParticipantIdentity;
use livekit::prelude::{
    LocalAudioTrack, LocalTrack, LocalVideoTrack, PlatformAudio, RemoteTrack, Room as LiveKitRoom,
    RoomEvent, RoomOptions, TrackSource,
};
use livekit::webrtc::audio_frame::AudioFrame;
use livekit::webrtc::audio_source::native::NativeAudioSource;
use livekit::webrtc::audio_source::{AudioSourceOptions, RtcAudioSource};
use livekit::webrtc::audio_stream::native::NativeAudioStream;
use livekit::webrtc::native::apm::AudioProcessingModule;
use livekit::webrtc::video_frame::native::VideoFrameBufferExt;
use livekit::webrtc::video_frame::{I420Buffer, VideoFrame, VideoRotation};
use livekit::webrtc::video_frame::{VideoBuffer, VideoBufferType};
use livekit::webrtc::video_source::native::NativeVideoSource;
use livekit::webrtc::video_source::{RtcVideoSource, VideoResolution};
use livekit::webrtc::video_stream::native::NativeVideoStream;
use matrix_sdk::encryption::verification::{
    SasState, SasVerification, Verification, VerificationRequest, VerificationRequestState,
};
use matrix_sdk::room::edit::EditedContent;
use matrix_sdk::ruma::api::client::device::delete_device;
use matrix_sdk::ruma::api::client::session::logout_all;
use matrix_sdk::ruma::api::client::filter::{FilterDefinition, LazyLoadOptions};
use matrix_sdk::ruma::api::client::push::{PusherIds, PusherInit, PusherKind};
use matrix_sdk::ruma::api::client::receipt::create_receipt::v3::ReceiptType;
use matrix_sdk::ruma::api::client::sync::sync_events::v3::Filter as SyncFilter;
use matrix_sdk::ruma::api::client::uiaa;
use matrix_sdk::ruma::events::key::verification::VerificationMethod;
use matrix_sdk::ruma::events::poll::{
    start::PollKind,
    unstable_end::UnstablePollEndEventContent,
    unstable_response::UnstablePollResponseEventContent,
    unstable_start::{
        NewUnstablePollStartEventContent, UnstablePollAnswer, UnstablePollAnswers,
        UnstablePollStartContentBlock,
    },
};
use matrix_sdk::ruma::events::room::message::{
    RoomMessageEventContent, RoomMessageEventContentWithoutRelation, TextMessageEventContent,
};
use matrix_sdk::ruma::events::{
    key::verification::request::ToDeviceKeyVerificationRequestEvent,
    room::message::{MessageType, OriginalSyncRoomMessageEvent},
    AnyMessageLikeEventContent, Mentions,
};
use matrix_sdk::ruma::push::{
    Action as PushAction, EventMatchConditionData, EventPropertyContainsConditionData,
    EventPropertyIsConditionData, HttpPusherData, PushCondition, RuleKind, Tweak,
};
use matrix_sdk::sliding_sync::Version;
use matrix_sdk::{
    config::SyncSettings,
    encryption::{BackupDownloadStrategy, EncryptionSettings},
    ruma::room::RoomType,
    store::RoomLoadSettings,
    Client, LoopCtrl, Room, RoomMemberships, SessionChange, SqliteStoreConfig, TransmissionProgress,
};
use matrix_sdk_base::crypto::{CollectStrategy, DecryptionSettings, TrustRequirement};

use matrix_sdk_ui::spaces::SpaceService;
use matrix_sdk_ui::timeline::{
    MembershipChange, Timeline, TimelineBuilder, TimelineEventItemId, TimelineItem,
    TimelineItemContent, TimelineReadReceiptTracking,
};
use matrix_sdk_ui::unable_to_decrypt_hook::{
    UnableToDecryptHook, UnableToDecryptInfo, UtdHookManager,
};
use std::collections::{HashMap, HashSet, VecDeque};
use std::ffi::c_void;
use std::fs;
use std::path::{Path, PathBuf};
use std::pin::Pin;
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicU8, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use std::time::{Instant, SystemTime, UNIX_EPOCH};

use tokio::runtime::{Builder, Runtime};

use crate::media::MediaManager;
use crate::notifications::{
    register_incoming_call_handler, register_notification_handler, NotificationQueue,
};
use crate::rtc_e2ee::{has_active_legacy_membership, has_active_modern_membership, RtcE2eeSession};
use crate::session_storage::{delete_session, load_session, save_session};

static STORE_COUNTER: AtomicU64 = AtomicU64::new(0);

/// Reject homeserver URLs that could send Matrix credentials over plaintext HTTP.
/// HTTP is permitted only for explicit loopback development servers.
fn validate_homeserver_url(homeserver: &str) -> Result<(), String> {
    let url = url::Url::parse(homeserver.trim())
        .map_err(|_| "Invalid homeserver URL. Enter a valid HTTPS URL.".to_string())?;

    if !url.username().is_empty() || url.password().is_some() {
        return Err("Homeserver URLs must not contain embedded usernames or passwords.".into());
    }

    match url.scheme() {
        "https" => {
            if url.host().is_none() {
                return Err("The homeserver URL must include a hostname.".into());
            }
            Ok(())
        }
        "http" => {
            let is_loopback = match url.host() {
                Some(url::Host::Domain(host)) => host == "localhost",
                Some(url::Host::Ipv4(address)) => address.is_loopback(),
                Some(url::Host::Ipv6(address)) => address.is_loopback(),
                None => false,
            };

            if is_loopback {
                Ok(())
            } else {
                Err("Astro requires HTTPS for homeserver connections. Use an https:// address.".into())
            }
        }
        _ => Err("Astro requires an HTTPS homeserver URL. Only localhost development servers may use HTTP.".into()),
    }
}

#[cfg(test)]
mod homeserver_url_security_tests {
    use super::validate_homeserver_url;

    #[test]
    fn accepts_https_homeservers() {
        assert!(validate_homeserver_url("https://matrix.example.org").is_ok());
        assert!(validate_homeserver_url("https://matrix.example.org:8448/path").is_ok());
    }

    #[test]
    fn rejects_plain_http_remote_homeservers() {
        assert!(validate_homeserver_url("http://matrix.example.org").is_err());
        assert!(validate_homeserver_url("http://192.0.2.10:8008").is_err());
    }

    #[test]
    fn permits_http_only_for_loopback_development() {
        assert!(validate_homeserver_url("http://localhost:8008").is_ok());
        assert!(validate_homeserver_url("http://127.0.0.1:8008").is_ok());
        assert!(validate_homeserver_url("http://[::1]:8008").is_ok());
    }

    #[test]
    fn rejects_unsupported_schemes_and_embedded_credentials() {
        assert!(validate_homeserver_url("ftp://matrix.example.org").is_err());
        assert!(validate_homeserver_url("https://user:secret@matrix.example.org").is_err());
    }
}

const RTC_VIDEO_FRAME_QUEUE_LIMIT: usize = 12;
const RTC_AUDIO_FRAME_QUEUE_LIMIT: usize = 200;
const RTC_VIDEO_MAX_WIDTH: u32 = 1920;
const RTC_VIDEO_MAX_HEIGHT: u32 = 1920;

struct RtcRemoteAudioFrame {
    key: String,
    room_id: String,
    identity: String,
    sample_rate: u32,
    channels: u32,
    data: Vec<u8>,
}

struct RtcRemoteVideoFrame {
    key: String,
    room_id: String,
    identity: String,
    source: String,
    width: u32,
    height: u32,
    data: Vec<u8>,
}

fn pack_remote_i420_frame(buffer: &I420Buffer) -> Option<Vec<u8>> {
    let width = buffer.width() as usize;
    let height = buffer.height() as usize;

    if width < 2
        || height < 2
        || width % 2 != 0
        || height % 2 != 0
        || width > RTC_VIDEO_MAX_WIDTH as usize
        || height > RTC_VIDEO_MAX_HEIGHT as usize
    {
        return None;
    }

    let chroma_width = (width + 1) / 2;
    let chroma_height = (height + 1) / 2;
    let (stride_y, stride_u, stride_v) = buffer.strides();
    let (plane_y, plane_u, plane_v) = buffer.data();

    let capacity = width
        .checked_mul(height)?
        .checked_add(chroma_width.checked_mul(chroma_height)?.checked_mul(2)?)?;
    let mut packed = Vec::with_capacity(capacity);

    fn append_plane(
        output: &mut Vec<u8>,
        source: &[u8],
        stride: usize,
        row_width: usize,
        rows: usize,
    ) -> Option<()> {
        if stride < row_width {
            return None;
        }
        for row in 0..rows {
            let start = row.checked_mul(stride)?;
            let end = start.checked_add(row_width)?;
            output.extend_from_slice(source.get(start..end)?);
        }
        Some(())
    }

    append_plane(&mut packed, plane_y, stride_y as usize, width, height)?;
    append_plane(
        &mut packed,
        plane_u,
        stride_u as usize,
        chroma_width,
        chroma_height,
    )?;
    append_plane(
        &mut packed,
        plane_v,
        stride_v as usize,
        chroma_width,
        chroma_height,
    )?;

    (packed.len() == capacity).then_some(packed)
}

fn pack_remote_video_frame(buffer: &dyn VideoBuffer) -> Option<Vec<u8>> {
    match buffer.buffer_type() {
        VideoBufferType::I420 => pack_remote_i420_frame(buffer.as_i420()?),
        VideoBufferType::Native => {
            let i420 = buffer.as_native()?.to_i420();
            pack_remote_i420_frame(&i420)
        }
        VideoBufferType::I420A => {
            let i420 = buffer.as_i420a()?.to_i420();
            pack_remote_i420_frame(&i420)
        }
        VideoBufferType::I422 => {
            let i420 = buffer.as_i422()?.to_i420();
            pack_remote_i420_frame(&i420)
        }
        VideoBufferType::I444 => {
            let i420 = buffer.as_i444()?.to_i420();
            pack_remote_i420_frame(&i420)
        }
        VideoBufferType::I010 => {
            let i420 = buffer.as_i010()?.to_i420();
            pack_remote_i420_frame(&i420)
        }
        VideoBufferType::NV12 => {
            let i420 = buffer.as_nv12()?.to_i420();
            pack_remote_i420_frame(&i420)
        }
        _ => None,
    }
}

type TimelineUpdateStream = Pin<Box<dyn Stream<Item = Vec<VectorDiff<Arc<TimelineItem>>>>>>;
type ReceiptMemberProfiles = HashMap<String, (Option<String>, Option<String>)>;

async fn room_receipt_member_profiles(room: &Room) -> ReceiptMemberProfiles {
    let members = room
        .members_no_sync(RoomMemberships::JOIN)
        .await
        .unwrap_or_default();

    members
        .into_iter()
        .map(|member| {
            (
                member.user_id().to_string(),
                (
                    member.display_name().map(str::to_owned),
                    member.avatar_url().map(ToString::to_string),
                ),
            )
        })
        .collect()
}

fn timeline_item_update_to_json(
    item: &TimelineItem,
    own_user_id: Option<&str>,
    receipt_profiles: &ReceiptMemberProfiles,
) -> Option<serde_json::Value> {
    let event = item.as_event()?;

    // The SDK represents a redaction as an updated timeline item (Set),
    // not as a structural vector removal. Emit a targeted tombstone so
    // QML can remove the matching event from both live and paginated history.
    if event.content().is_redacted() {
        let event_id = event.event_id()?.to_string();
        return Some(serde_json::json!({
            "operation": "remove",
            "event_id": event_id
        }));
    }

    timeline_item_to_json(item, own_user_id, receipt_profiles).map(|message| {
        serde_json::json!({
            "operation": "upsert",
            "message": message
        })
    })
}

fn timeline_item_to_json(
    item: &TimelineItem,
    own_user_id: Option<&str>,
    receipt_profiles: &ReceiptMemberProfiles,
) -> Option<serde_json::Value> {
    let event = item.as_event()?;
    let content = event.content();
    let is_encrypted = content.is_unable_to_decrypt();
    let (sender_display_name, sender_avatar) = match event.sender_profile() {
        matrix_sdk_ui::timeline::TimelineDetails::Ready(profile) => (
            profile.display_name.clone(),
            profile.avatar_url.as_ref().map(ToString::to_string),
        ),
        _ => (None, None),
    };

    // Convert selected non-message timeline items into readable room events.
    // These remain distinct from ordinary Matrix message events.
    let room_event_body = if is_encrypted {
        None
    } else {
        match content {
            TimelineItemContent::MembershipChange(change) => {
                let member_name = change
                    .display_name()
                    .unwrap_or_else(|| change.user_id().to_string());

                let action = match change.change() {
                    Some(MembershipChange::Joined) => Some("joined the room"),
                    Some(MembershipChange::Left) => Some("left the room"),
                    Some(MembershipChange::Invited) => Some("was invited"),
                    Some(MembershipChange::Kicked) => Some("was kicked"),
                    Some(MembershipChange::Banned) => Some("was banned"),
                    Some(MembershipChange::Unbanned) => Some("was unbanned"),
                    Some(MembershipChange::KickedAndBanned) => Some("was kicked and banned"),
                    Some(MembershipChange::InvitationAccepted) => Some("accepted an invitation"),
                    Some(MembershipChange::InvitationRejected) => Some("rejected an invitation"),
                    Some(MembershipChange::InvitationRevoked) => {
                        Some("had their invitation revoked")
                    }
                    Some(MembershipChange::Knocked) => Some("requested to join the room"),
                    Some(MembershipChange::KnockAccepted) => {
                        Some("had their join request accepted")
                    }
                    Some(MembershipChange::KnockRetracted) => Some("retracted their join request"),
                    Some(MembershipChange::KnockDenied) => Some("had their join request denied"),
                    _ => None,
                };

                action.map(|action| format!("{member_name} {action}"))
            }
            // Call signalling is represented by the dedicated incoming-call
            // pipeline. Do not turn its protocol events into chat timeline
            // entries that look like user-authored messages.
            TimelineItemContent::CallInvite | TimelineItemContent::RtcNotification { .. } => None,
            _ => None,
        }
    };

    let message = if is_encrypted {
        None
    } else {
        content.as_message()
    };

    let sticker = if is_encrypted {
        None
    } else {
        content.as_sticker()
    };

    // Ignore unsupported non-message events instead of displaying them
    // as encrypted messages. Keep the placeholder for genuinely encrypted
    // events that could not be decrypted.
    let poll = if is_encrypted { None } else { content.as_poll() };

    if !is_encrypted
        && room_event_body.is_none()
        && message.is_none()
        && sticker.is_none()
        && poll.is_none()
    {
        return None;
    }

    let poll_result = poll.map(|poll| poll.results());
    let fallback_body = message
        .map(|message| message.body())
        .or_else(|| sticker.map(|sticker| sticker.content().body.as_str()))
        .or_else(|| poll_result.as_ref().map(|poll| poll.question.as_str()))
        .unwrap_or("Encrypted message");

    let body = if let Some(event_body) = room_event_body.as_deref() {
        event_body.to_owned()
    } else if let Some(message) = message {
        match message.msgtype() {
            MessageType::Audio(audio) => audio.caption().unwrap_or("").to_owned(),
            MessageType::File(file) => file.caption().unwrap_or("").to_owned(),
            _ => fallback_body.to_owned(),
        }
    } else {
        fallback_body.to_owned()
    };

    // Preserve Matrix's formatted HTML body so the QML timeline can render
    // matrix.to mention links with Astro's theme accent colour.
    let formatted_body = message.and_then(|message| match message.msgtype() {
        MessageType::Text(text) => text
            .formatted
            .as_ref()
            .map(|formatted| formatted.body.clone()),
        _ => None,
    });

    let mut msgtype = if room_event_body.is_some() {
        "m.room.event"
    } else if poll_result.is_some() {
        "m.poll"
    } else {
        "m.text"
    };
    let mut media_source = None;
    let mut media_mimetype = None;
    let mut media_thumbnail_source = None;
    let mut media_thumbnail_width = None;
    let mut media_thumbnail_height = None;
    let mut media_file_name = None;
    let mut media_file_size = None;

    if let Some(message) = message {
        match message.msgtype() {
            MessageType::Audio(audio) => {
                msgtype = "m.audio";
                media_source = serde_json::to_value(&audio.source).ok();
                media_mimetype = audio.info.as_ref().and_then(|info| info.mimetype.clone());
                media_file_name = Some(audio.filename().to_owned());
                media_file_size = audio
                    .info
                    .as_ref()
                    .and_then(|info| info.size.as_ref())
                    .and_then(|size| serde_json::to_value(size).ok())
                    .and_then(|value| value.as_u64());
            }

            MessageType::Image(image) => {
                msgtype = "m.image";

                media_source = serde_json::to_value(&image.source).ok();

                media_mimetype = image.info.as_ref().and_then(|info| info.mimetype.clone());
            }

            MessageType::Video(video) => {
                msgtype = "m.video";

                media_source = serde_json::to_value(&video.source).ok();

                media_mimetype = video.info.as_ref().and_then(|info| info.mimetype.clone());

                media_thumbnail_source = video
                    .info
                    .as_ref()
                    .and_then(|info| info.thumbnail_source.as_ref())
                    .and_then(|source| serde_json::to_value(source).ok());

                media_thumbnail_width = video
                    .info
                    .as_ref()
                    .and_then(|info| info.thumbnail_info.as_ref())
                    .and_then(|thumbnail| serde_json::to_value(&thumbnail.width).ok())
                    .and_then(|value| value.as_u64());

                media_thumbnail_height = video
                    .info
                    .as_ref()
                    .and_then(|info| info.thumbnail_info.as_ref())
                    .and_then(|thumbnail| serde_json::to_value(&thumbnail.height).ok())
                    .and_then(|value| value.as_u64());
            }

            MessageType::File(file) => {
                msgtype = "m.file";
                media_source = serde_json::to_value(&file.source).ok();
                media_mimetype = file.info.as_ref().and_then(|info| info.mimetype.clone());
                media_file_name = Some(file.filename().to_owned());
                media_file_size = file
                    .info
                    .as_ref()
                    .and_then(|info| info.size.as_ref())
                    .and_then(|size| serde_json::to_value(size).ok())
                    .and_then(|value| value.as_u64());
            }

            _ => {}
        }
    }

    if let Some(sticker) = sticker {
        let sticker_content = sticker.content();

        msgtype = "m.sticker";
        media_source = serde_json::to_value(&sticker_content.source).ok();
        media_mimetype = sticker_content.info.mimetype.clone();
    }

    // Read receipts are tracked by the SDK Timeline and attached to the
    // event item. Only expose other users who have read our own messages.
    // This avoids rendering meaningless receipt indicators on incoming events.
    let read_receipts = if event.is_own() {
        event
            .read_receipts()
            .keys()
            .filter(|user_id| {
                own_user_id
                    .map(|own_id| user_id.as_str() != own_id)
                    .unwrap_or(true)
            })
            .map(|user_id| {
                let user_id_string = user_id.to_string();
                let (display_name, avatar_uri) = receipt_profiles
                    .get(&user_id_string)
                    .cloned()
                    .unwrap_or((None, None));
                serde_json::json!({
                    "user_id": user_id_string,
                    "display_name": display_name
                        .filter(|name| !name.trim().is_empty())
                        .unwrap_or_else(|| user_id.to_string()),
                    "avatar_uri": avatar_uri
                })
            })
            .collect::<Vec<_>>()
    } else {
        Vec::new()
    };

    let reactions = event
        .reactions()
        .iter()
        .map(|(key, senders)| {
            let sender_ids: Vec<String> = senders.keys().map(ToString::to_string).collect();

            let is_own = own_user_id
                .map(|user_id| senders.keys().any(|sender| sender.as_str() == user_id))
                .unwrap_or(false);

            serde_json::json!({
                "key": key,
                "count": senders.len(),
                "senders": sender_ids,
                "is_own": is_own
            })
        })
        .collect::<Vec<_>>();

    Some(serde_json::json!({
        "event_id": event.event_id().map(ToString::to_string),
        "sender": event.sender().to_string(),
        "sender_display_name": sender_display_name,
        "sender_avatar": sender_avatar,
        "body": body,
        "formatted_body": formatted_body,
        "msgtype": msgtype,
        "media_source": media_source,
        "media_mimetype": media_mimetype,
        "media_thumbnail_source": media_thumbnail_source,
        "media_thumbnail_width": media_thumbnail_width,
        "media_thumbnail_height": media_thumbnail_height,
        "media_file_name": media_file_name,
        "media_file_size": media_file_size,
        "poll": poll_result.map(|poll| {
            let total_votes = poll.votes.values()
                .flat_map(|voters| voters.iter())
                .collect::<HashSet<_>>()
                .len();
            serde_json::json!({
                "question": poll.question,
                "kind": if matches!(poll.kind, PollKind::Disclosed) { "disclosed" } else { "undisclosed" },
                "max_selections": poll.max_selections,
                "answers": poll.answers.into_iter().map(|answer| {
                    let voters = poll.votes.get(&answer.id).cloned().unwrap_or_default();
                    serde_json::json!({
                        "id": answer.id,
                        "text": answer.text,
                        "count": voters.len(),
                        "voted_by_me": own_user_id
                            .map(|user_id| voters.iter().any(|voter| voter.as_str() == user_id))
                            .unwrap_or(false)
                    })
                }).collect::<Vec<_>>(),
                "total_votes": total_votes,
                "ended": poll.end_time.is_some(),
                "end_time": poll.end_time.map(|time| u64::from(time.get())),
                "edited": poll.has_been_edited
            })
        }),
        "timestamp": u64::from(event.timestamp().get()),
        "is_own": event.is_own(),
        "is_encrypted": is_encrypted,
        "read_receipts": read_receipts,
        "reactions": reactions
    }))
}

/// Reports Matrix SDK undecryptable-event causes without logging message content.
#[derive(Debug)]
struct AstroUnableToDecryptLogger;

impl UnableToDecryptHook for AstroUnableToDecryptLogger {
    fn on_utd(&self, info: UnableToDecryptInfo) {
        let late_decryption_ms = info.time_to_decrypt.map(|duration| duration.as_millis());
        eprintln!(
            "ASTRO E2EE UTD: event_id={}, cause={:?}, late_decryption_ms={:?}, event_local_age_ms={}, own_identity_trusted={}, sender_homeserver={}, own_homeserver={:?}",
            info.event_id,
            info.cause,
            late_decryption_ms,
            info.event_local_age_millis,
            info.user_trusts_own_identity,
            info.sender_homeserver,
            info.own_homeserver
        );
    }
}

struct SyncTask {
    cancel: tokio::sync::oneshot::Sender<()>,
    thread: std::thread::JoinHandle<()>,
}

impl SyncTask {
    fn stop(self) {
        let _ = self.cancel.send(());

        if self.thread.join().is_err() {
            eprintln!("ASTRO DEBUG: Matrix sync thread panicked");
        }
    }
}

struct RtcStickyTask {
    cancel: tokio::sync::oneshot::Sender<()>,
    thread: std::thread::JoinHandle<()>,
}

impl RtcStickyTask {
    fn stop(self) {
        let _ = self.cancel.send(());

        if self.thread.join().is_err() {
            eprintln!("ASTRO DEBUG: Matrix RTC sticky-events thread panicked");
        }
    }
}

struct PendingVerificationRequest {
    user_id: String,
    flow_id: String,
    room_id: Option<String>,
    is_outgoing: bool,
    request: VerificationRequest,
}

#[derive(Clone)]
struct RtcParticipantProfile {
    display_name: Option<String>,
    avatar_url: Option<String>,
}

fn rtc_membership_state_key(room: &Room, user_id: &str, device_id: &str) -> String {
    let room_version = room
        .clone_info()
        .room_version()
        .map(ToString::to_string)
        .unwrap_or_default();

    let prefix = if matches!(
        room_version.as_str(),
        "org.matrix.msc3757" | "org.matrix.msc3779"
    ) {
        ""
    } else {
        "_"
    };

    format!("{prefix}{user_id}_{device_id}_m.call")
}

#[derive(Clone, Debug)]
struct RtcLiveKitTransport {
    // MSC4195 m.livekit transport: WebSocket URL; the homeserver issues the JWT.
    sfu_url: Option<String>,
    // Compatibility transport: standalone JWT service URL used with /sfu/get.
    legacy_service_url: Option<String>,
}

/// Discover both current MSC4195 and legacy LiveKit transport shapes.
///
/// The pinned Matrix SDK predates the m.livekit transport variant. Ruma
/// therefore deserializes it as a custom transport, whose data map preserves
/// the url field. Do not use only the typed legacy LiveKit variant here:
/// that would silently discard the modern SFU URL.
async fn discover_livekit_transport(client: &Client) -> Result<RtcLiveKitTransport, String> {
    let access_token = client.access_token().ok_or_else(|| {
        "Matrix access token is unavailable for RTC transport discovery".to_string()
    })?;
    let homeserver = client.homeserver();

    // The pinned Matrix SDK's typed discovery predates the stable response
    // field name and m.livekit transport. Fetch the raw response first so the
    // modern SFU URL cannot be dropped by an older Ruma deserializer.
    for path in [
        "_matrix/client/v1/rtc/transports",
        "_matrix/client/unstable/org.matrix.msc4143/rtc/transports",
    ] {
        let endpoint = homeserver.join(path).map_err(|error| {
            format!("Could not construct MatrixRTC transport endpoint: {error}")
        })?;
        let response = client
            .http_client()
            .raw()
            .get(endpoint)
            .bearer_auth(&access_token)
            .send()
            .await
            .map_err(|error| format!("MatrixRTC transport discovery failed: {error}"))?;
        let status = response.status();
        let bytes = response
            .bytes()
            .await
            .map_err(|error| format!("Could not read MatrixRTC transport response: {error}"))?;

        if status.as_u16() == 404 {
            continue;
        }
        if !status.is_success() {
            return Err(format!(
                "MatrixRTC transport discovery returned HTTP {status}"
            ));
        }

        let value: serde_json::Value = serde_json::from_slice(&bytes)
            .map_err(|error| format!("Invalid MatrixRTC transport response: {error}"))?;
        let entries = value
            .get("transports")
            .or_else(|| value.get("rtc_transports"))
            .and_then(serde_json::Value::as_array)
            .ok_or_else(|| "MatrixRTC transport response has no transports array".to_string())?;

        // Preserve both generations when the homeserver advertises them.
        // Membership format is selected from the active call, not inferred
        // from whichever transport entry happens to appear first.
        let mut modern_sfu_url = None;
        let mut legacy_service_url = None;
        for entry in entries {
            let transport_type = entry
                .get("type")
                .and_then(serde_json::Value::as_str)
                .unwrap_or("");
            let sfu_url = entry
                .get("url")
                .and_then(serde_json::Value::as_str)
                .filter(|url| !url.is_empty())
                .map(str::to_owned);
            let service_url = entry
                .get("livekit_service_url")
                .and_then(serde_json::Value::as_str)
                .filter(|url| !url.is_empty())
                .map(str::to_owned);

            if transport_type == "m.livekit" {
                modern_sfu_url = sfu_url.or(modern_sfu_url);
            } else if transport_type == "livekit" {
                if legacy_service_url.is_none() {
                    legacy_service_url = service_url;
                }
                if modern_sfu_url.is_none() {
                    modern_sfu_url = sfu_url;
                }
            }
        }

        if modern_sfu_url.is_some() || legacy_service_url.is_some() {
            return Ok(RtcLiveKitTransport {
                sfu_url: modern_sfu_url,
                legacy_service_url,
            });
        }
        return Err("The homeserver did not advertise a supported LiveKit transport".into());
    }

    // Older homeservers may expose transports only through .well-known. Let
    // the SDK retain that compatibility path after both Client-Server routes
    // proved unavailable.
    let transports = client
        .discover_rtc_transports()
        .await
        .map_err(|error| format!("Could not discover fallback MatrixRTC transports: {error}"))?;
    let Some(transports) = transports else {
        return Err("The homeserver did not advertise any MatrixRTC transports".into());
    };

    let mut modern_sfu_url = None;
    let mut legacy_service_url = None;
    for transport in transports {
        let transport_type = transport.transport_type();
        let data = transport.data();
        let url = data
            .get("url")
            .and_then(serde_json::Value::as_str)
            .filter(|url| !url.is_empty())
            .map(str::to_owned);
        if transport_type == "m.livekit" {
            modern_sfu_url = url.or(modern_sfu_url);
        } else if transport_type == "livekit" {
            if legacy_service_url.is_none() {
                legacy_service_url = data
                    .get("livekit_service_url")
                    .and_then(serde_json::Value::as_str)
                    .filter(|url| !url.is_empty())
                    .map(str::to_owned);
            }
            if modern_sfu_url.is_none() {
                modern_sfu_url = url;
            }
        }
    }

    if modern_sfu_url.is_some() || legacy_service_url.is_some() {
        Ok(RtcLiveKitTransport {
            sfu_url: modern_sfu_url,
            legacy_service_url,
        })
    } else {
        Err("The homeserver did not advertise a supported LiveKit transport".into())
    }
}

async fn fetch_modern_rtc_livekit_token(
    client: &Client,
    room: &Room,
    sfu_url: &str,
    member_id: &str,
) -> Result<String, String> {
    let access_token = client.access_token().ok_or_else(|| {
        "Matrix access token is unavailable for MSC4195 LiveKit authorization".to_string()
    })?;
    let body = serde_json::json!({
        "url": sfu_url,
        "room_id": room.room_id().as_str(),
        "slot_id": "m.call#room",
        "member_id": member_id
    });
    let homeserver = client.homeserver();
    // MSC4195 has both its stable and unstable client-server paths. Try the
    // stable route first, then fall back only when that route is absent.
    let endpoint_paths = [
        "_matrix/client/v1/rtc/livekit/get_token",
        "_matrix/client/unstable/io.element.msc4195/rtc/livekit/get_token",
    ];
    let mut last_status = None;
    for path in endpoint_paths {
        let endpoint = homeserver
            .join(path)
            .map_err(|error| format!("Could not construct MSC4195 token endpoint: {error}"))?;
        let request_body = serde_json::to_vec(&body)
            .map_err(|error| format!("Could not encode MSC4195 LiveKit token request: {error}"))?;
        let response = client
            .http_client()
            .raw()
            .post(endpoint)
            .bearer_auth(&access_token)
            .header("content-type", "application/json")
            .body(request_body)
            .send()
            .await
            .map_err(|error| format!("MSC4195 LiveKit token request failed: {error}"))?;
        let status = response.status();
        let bytes = response
            .bytes()
            .await
            .map_err(|error| format!("Could not read MSC4195 LiveKit token response: {error}"))?;
        if status.is_success() {
            let value: serde_json::Value = serde_json::from_slice(&bytes)
                .map_err(|error| format!("Invalid MSC4195 LiveKit token response: {error}"))?;
            return value
                .get("jwt")
                .and_then(serde_json::Value::as_str)
                .filter(|jwt| !jwt.is_empty())
                .map(str::to_owned)
                .ok_or_else(|| "MSC4195 LiveKit token response has no JWT".to_string());
        }

        if status.as_u16() == 404 {
            last_status = Some(status);
            continue;
        }

        let detail = serde_json::from_slice::<serde_json::Value>(&bytes)
            .ok()
            .and_then(|value| {
                value
                    .get("error")
                    .and_then(serde_json::Value::as_str)
                    .map(str::to_owned)
            });
        return Err(match detail {
            Some(detail) => {
                format!("Homeserver MSC4195 token endpoint returned HTTP {status}: {detail}")
            }
            None => format!("Homeserver MSC4195 token endpoint returned HTTP {status}"),
        });
    }

    Err(format!(
        "Homeserver does not expose either MSC4195 token endpoint (last response: HTTP {})",
        last_status.map(|status| status.as_u16()).unwrap_or(404)
    ))
}

async fn fetch_rtc_livekit_credentials(
    client: &Client,
    room: &Room,
    transport: &RtcLiveKitTransport,
    member_id: Option<&str>,
) -> Result<(String, String), String> {
    if let (Some(sfu_url), Some(member_id)) = (transport.sfu_url.as_deref(), member_id) {
        let jwt = fetch_modern_rtc_livekit_token(client, room, sfu_url, member_id).await?;
        return Ok((sfu_url.to_owned(), jwt));
    }

    let service_url = transport.legacy_service_url.as_deref().ok_or_else(|| {
        "The selected LiveKit transport requires an MSC4195 member ID and SFU URL".to_string()
    })?;
    let device_id = client
        .device_id()
        .ok_or_else(|| "Matrix device ID is unavailable".to_string())?
        .to_string();
    let openid_token = client
        .account()
        .request_openid_token()
        .await
        .map_err(|error| format!("Could not obtain Matrix OpenID token: {error}"))?;
    let token_type = serde_json::to_value(&openid_token.token_type)
        .map_err(|error| format!("Could not encode OpenID token type: {error}"))?;
    let token_type = token_type
        .as_str()
        .ok_or_else(|| "Matrix returned an invalid OpenID token type".to_string())?;
    let request_body = serde_json::json!({
        "room": room.room_id().as_str(), "device_id": device_id,
        "openid_token": {
            "access_token": openid_token.access_token, "token_type": token_type,
            "matrix_server_name": openid_token.matrix_server_name.to_string(),
            "expires_in": openid_token.expires_in.as_secs()
        }
    });
    let request_bytes = serde_json::to_vec(&request_body)
        .map_err(|error| format!("Could not encode LiveKit token request: {error}"))?;
    let endpoint = format!("{}/sfu/get", service_url.trim_end_matches('/'));
    let response = client
        .http_client()
        .raw()
        .post(&endpoint)
        .header("content-type", "application/json")
        .body(request_bytes)
        .send()
        .await
        .map_err(|error| format!("LiveKit authorization request failed: {error}"))?;
    let status = response.status();
    let response_bytes = response
        .bytes()
        .await
        .map_err(|error| format!("Could not read LiveKit authorization response: {error}"))?;
    if !status.is_success() {
        return Err(format!(
            "LiveKit authorization service returned HTTP {status}"
        ));
    }
    let value: serde_json::Value = serde_json::from_slice(&response_bytes)
        .map_err(|error| format!("Invalid LiveKit authorization response: {error}"))?;
    let url = value
        .get("url")
        .and_then(serde_json::Value::as_str)
        .filter(|v| !v.is_empty())
        .ok_or_else(|| "LiveKit authorization response has no URL".to_string())?
        .to_owned();
    let jwt = value
        .get("jwt")
        .and_then(serde_json::Value::as_str)
        .filter(|v| !v.is_empty())
        .ok_or_else(|| "LiveKit authorization response has no JWT".to_string())?
        .to_owned();
    Ok((url, jwt))
}

fn rtc_random_member_id() -> Result<String, String> {
    let mut bytes = [0u8; 16];
    getrandom::getrandom(&mut bytes)
        .map_err(|error| format!("Could not generate a secure MatrixRTC member ID: {error}"))?;
    Ok(bytes.iter().map(|byte| format!("{byte:02x}")).collect())
}

pub struct MatrixClientManager {
    client: Option<Client>,
    utd_hook: Arc<UtdHookManager>,
    rtc_livekit_audio_sessions: HashMap<String, LiveKitAudioSession>,
    rtc_pending_screenshare_stops: HashMap<String, Arc<Mutex<Option<Result<(), String>>>>>,
    rtc_remote_video_frames: Arc<Mutex<VecDeque<RtcRemoteVideoFrame>>>,
    rtc_remote_video_tasks: HashMap<String, tokio::task::AbortHandle>,
    rtc_remote_audio_frames: Arc<Mutex<VecDeque<RtcRemoteAudioFrame>>>,
    rtc_remote_audio_tasks: HashMap<String, tokio::task::AbortHandle>,
    rtc_participant_profiles: HashMap<(String, String), RtcParticipantProfile>,
    rtc_last_snapshots: HashMap<String, serde_json::Value>,
    rtc_local_memberships: HashMap<String, String>,
    rtc_outgoing_call_notifications: HashMap<String, (String, Vec<String>)>,
    rtc_modern_memberships: HashMap<String, (String, serde_json::Value)>,
    rtc_e2ee_sessions: HashMap<String, RtcE2eeSession>,
    rtc_livekit_services: HashMap<String, RtcLiveKitTransport>,
    rtc_modern_renewals: Arc<Mutex<HashMap<String, serde_json::Value>>>,
    rtc_renewals: Arc<Mutex<HashMap<String, String>>>,
    runtime: std::sync::Arc<Runtime>,
    // 0=healthy/unknown, 1=soft logout (re-authenticate with existing crypto store),
    // 2=hard logout (the homeserver invalidated this device session).
    session_auth_state: Arc<AtomicU8>,
    session_change_task: Option<tokio::task::JoinHandle<()>>,
    restore_task: Option<tokio::task::JoinHandle<Result<(), String>>>,
    session_path: PathBuf,
    sync_task: Option<SyncTask>,
    initial_sync_complete: Arc<AtomicBool>,
    rtc_sticky_task: Option<RtcStickyTask>,
    active_timeline_room: Arc<Mutex<Option<String>>>,
    pending_timeline_recovery: Arc<Mutex<Vec<String>>>,
    timelines: HashMap<String, Timeline>,
    timeline_update_streams: HashMap<String, TimelineUpdateStream>,
    timeline_member_profiles: HashMap<String, ReceiptMemberProfiles>,
    timeline_reached_start: Arc<Mutex<HashMap<String, bool>>>,
    last_unread_counts: HashMap<String, (u64, u64)>,
    last_unread_check: Option<Instant>,
    verification_requests: Arc<Mutex<Vec<PendingVerificationRequest>>>,
    notification_queue: NotificationQueue,
    active_verification_requests: HashMap<String, PendingVerificationRequest>,
    verification_sas_queue: Arc<Mutex<Vec<(String, SasVerification)>>>,
    active_verifications: HashMap<String, SasVerification>,
    last_verification_states: HashMap<String, String>,
    typing_tasks: HashMap<String, tokio::task::JoinHandle<()>>,
    typing_users: Arc<Mutex<HashMap<String, Vec<String>>>>,
}

struct LiveKitAudioSession {
    room: LiveKitRoom,
    events: tokio::sync::mpsc::UnboundedReceiver<RoomEvent>,
    _platform_audio: PlatformAudio,
    audio_processing: AudioProcessingModule,
    // Updated for each microphone frame from render-queue and capture-queue
    // timing estimates supplied by the native Qt audio path.
    echo_cancellation_enabled: bool,
    render_delay_ms: i32,
    aec_delay_diagnostics_last_report: Instant,
    aec_forward_frames_processed: u64,
    microphone_frames_dropped: u64,
    microphone_queue_diagnostics_last_report: Instant,
    microphone: LocalAudioTrack,
    microphone_sender: tokio::sync::mpsc::Sender<Vec<i16>>,
    microphone_samples_per_channel: u32,
    microphone_sample_rate: u32,
    microphone_channels: u32,
    muted: bool,
    // Active-speaker updates are event-driven. Keep their latest values so
    // the periodic UI poll does not overwrite a real speaking transition
    // with a stale local-participant snapshot.
    local_audio_level: f32,
    local_speaking: bool,
    video_source: Option<NativeVideoSource>,
    video_track: Option<LocalVideoTrack>,
    screen_share_source: Option<NativeVideoSource>,
    screen_share_track: Option<LocalVideoTrack>,
    screen_share_audio_source: Option<NativeAudioSource>,
    screen_share_audio_track: Option<LocalAudioTrack>,
    screen_share_audio_sender: Option<tokio::sync::mpsc::Sender<Vec<i16>>>,
    screen_share_frames_submitted: u64,
    screen_share_frames_accepted: u64,
    screen_share_frames_rejected: u64,
    screen_share_stats_last_report: Instant,
    e2ee_key_provider: Option<KeyProvider>,
    e2ee_installed_keys: HashMap<(String, u8), Vec<u8>>,
}

fn create_new_store(database_path: &Path) -> Result<(String, PathBuf), String> {
    let stores_root = database_path.join("matrix-stores");

    fs::create_dir_all(&stores_root)
        .map_err(|error| format!("Could not create Matrix store directory: {error}"))?;

    for _ in 0..10 {
        let timestamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_err(|error| format!("System clock error: {error}"))?
            .as_nanos();

        let counter = STORE_COUNTER.fetch_add(1, Ordering::Relaxed);

        let store_id = format!("{:x}-{:x}-{:x}", timestamp, std::process::id(), counter);

        let store_path = stores_root.join(&store_id);

        match fs::create_dir(&store_path) {
            Ok(()) => return Ok((store_id, store_path)),
            Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => {
                continue;
            }
            Err(error) => {
                return Err(format!("Could not create Matrix store: {error}"));
            }
        }
    }

    Err("Could not generate a unique Matrix store directory".into())
}

mod account;
mod account_handler;
pub use account_handler::AccountHandler;
mod account_index;
pub use account_index::AccountIndex;
mod devices;
mod key_export;
mod messaging;
mod rtc;
mod session;
mod sync;
mod verification;

impl MatrixClientManager {
    /// Current authentication state: 0=healthy/unknown, 1=soft logout, 2=hard logout.
    pub fn session_auth_state(&self) -> u8 {
        self.session_auth_state.load(Ordering::Acquire)
    }
}

impl Drop for MatrixClientManager {
    fn drop(&mut self) {
        if let Some(task) = self.session_change_task.take() {
            task.abort();
        }
        // Stop MatrixRTC sticky-event syncing before destroying the Matrix client.
        if let Some(task) = self.rtc_sticky_task.take() {
            task.stop();
        }

        // Cancel any pending asynchronous session restore before destroying the client.
        if let Some(task) = self.restore_task.take() {
            task.abort();
            let _ = self.runtime.block_on(task);
        }

        // Stop continuous syncing before destroying the Matrix client.
        if let Some(task) = self.sync_task.take() {
            task.stop();
        }

        // Make this runtime the current Tokio context while
        // Matrix SDK and SQLite resources are being destroyed.
        let _runtime_guard = self.runtime.enter();

        self.timeline_update_streams.clear();
        self.timelines.clear();

        eprintln!("ASTRO DEBUG: Dropping Matrix client manager");

        self.rtc_participant_profiles.clear();
        self.rtc_last_snapshots.clear();

        drop(self.client.take());

        eprintln!("ASTRO DEBUG: Matrix client manager cleanup completed");
    }
}
