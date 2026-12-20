use matrix_sdk::{
    notification_settings::RoomNotificationMode,
    ruma::{
        events::{
            room::message::{MessageType, OriginalSyncRoomMessageEvent},
            AnySyncMessageLikeEvent, AnySyncStateEvent, StateEventType, SyncMessageLikeEvent,
            rtc::notification::{CallIntent, NotificationType},
        },
        serde::Raw,
        UserId,
    },
    Client, Room,
};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{fs, io::Write, path::PathBuf};
use crate::media::MediaManager;
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

/// A message received from Matrix that may produce a user notification.
#[derive(Debug)]
struct NotificationEvent {
    room_id: String,
    event_id: String,
    sender: String,
    body: String,
}

/// A live MatrixRTC ring addressed to this account.
#[derive(Debug)]
struct IncomingCallEvent {
    room_id: String,
    event_id: String,
    sender: String,
    display_name: String,
    avatar_url: Option<String>,
    call_intent: String,
    expires_at_ms: u64,
}

/// A decline referencing one of Astro's outgoing MSC4075 notifications.
#[derive(Debug)]
struct IncomingCallDecline {
    room_id: String,
    notification_event_id: String,
    sender: String,
}

/// Thread-safe queues shared by Matrix sync handlers and polling code.
#[derive(Clone, Default)]
pub struct NotificationQueue {
    events: Arc<Mutex<Vec<NotificationEvent>>>,
    incoming_calls: Arc<Mutex<Vec<IncomingCallEvent>>>,
    incoming_call_declines: Arc<Mutex<Vec<IncomingCallDecline>>>,
}

impl NotificationQueue {
    fn push(&self, event: NotificationEvent) {
        if let Ok(mut events) = self.events.lock() {
            events.push(event);
        }
    }

    fn push_incoming_call(&self, event: IncomingCallEvent) {
        if let Ok(mut events) = self.incoming_calls.lock() {
            if events.iter().any(|queued| queued.event_id == event.event_id) {
                return;
            }
            events.push(event);
        }
    }

    /// Take pending message notifications and convert them to JSON.
    pub fn drain_json(&self) -> Vec<Value> {
        self.events
            .lock()
            .map(|mut events| {
                std::mem::take(&mut *events)
                    .into_iter()
                    .map(|event| {
                        serde_json::json!({
                            "room_id": event.room_id,
                            "event_id": event.event_id,
                            "sender": event.sender,
                            "body": event.body
                        })
                    })
                    .collect()
            })
            .unwrap_or_default()
    }

    fn push_incoming_call_decline(&self, event: IncomingCallDecline) {
        if let Ok(mut events) = self.incoming_call_declines.lock() {
            events.push(event);
        }
    }

    /// Take declines that refer to an outgoing call notification.
    pub fn drain_incoming_call_declines(&self) -> Vec<(String, String, String)> {
        self.incoming_call_declines
            .lock()
            .map(|mut events| {
                std::mem::take(&mut *events)
                    .into_iter()
                    .map(|event| (event.room_id, event.notification_event_id, event.sender))
                    .collect()
            })
            .unwrap_or_default()
    }

    /// Take pending incoming-call notifications and convert them to JSON.
    pub fn drain_incoming_calls_json(&self) -> Vec<Value> {
        self.incoming_calls
            .lock()
            .map(|mut events| {
                std::mem::take(&mut *events)
                    .into_iter()
                    .map(|event| {
                        serde_json::json!({
                            "room_id": event.room_id,
                            "event_id": event.event_id,
                            "sender": event.sender,
                            "display_name": event.display_name,
                            "avatar_url": event.avatar_url,
                            "call_intent": event.call_intent,
                            "expires_at_ms": event.expires_at_ms
                        })
                    })
                    .collect()
            })
            .unwrap_or_default()
    }
}

/// Persist joined room display names for the Ubuntu Push helper. The homeserver
/// push gateway supplies room IDs but usually has no room display names.
pub fn save_notification_room_names(rooms_json: &str) {
    let Ok(value) = serde_json::from_str::<Value>(rooms_json) else { return; };
    let Some(rooms) = value.get("rooms").and_then(Value::as_array) else { return; };
    let mut names = serde_json::Map::new();
    for room in rooms {
        if room.get("kind").and_then(Value::as_str) != Some("room") { continue; }
        let (Some(room_id), Some(name)) = (
            room.get("room_id").and_then(Value::as_str),
            room.get("name").and_then(Value::as_str),
        ) else { continue; };
        let name = name.trim();
        if room_id.is_empty() || name.is_empty() || name == room_id || name.len() > 256 { continue; }
        names.insert(room_id.to_owned(), Value::String(name.to_owned()));
    }
    let Some(home) = std::env::var_os("HOME") else { return; };
    let directory = PathBuf::from(home).join(".cache").join("astro.madabu");
    if fs::create_dir_all(&directory).is_err() { return; }
    let destination = directory.join("notification-rooms.json");
    let nonce = SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_nanos();
    let temporary = directory.join(format!(".notification-rooms.{}.{}.tmp", std::process::id(), nonce));
    let Ok(bytes) = serde_json::to_vec(&Value::Object(names)) else { return; };
    let result = (|| -> std::io::Result<()> {
        let mut options = fs::OpenOptions::new();
        options.write(true).create_new(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            options.mode(0o600);
        }
        let mut file = options.open(&temporary)?;
        file.write_all(&bytes)?;
        file.sync_all()?;
        fs::rename(&temporary, &destination)?;
        Ok(())
    })();
    if result.is_err() { let _ = fs::remove_file(&temporary); }
}

/// Cache a tiny authenticated Matrix thumbnail for use by Ubuntu Push.
/// Only image bytes are stored; Matrix access tokens remain inside the SDK.
async fn cache_notification_avatar(client: &Client, user_id: &UserId, avatar_url: Option<&str>) {
    let Some(avatar_url) = avatar_url.filter(|value| !value.is_empty()) else { return; };
    let mxc = matrix_sdk::ruma::OwnedMxcUri::from(avatar_url);
    if !mxc.is_valid() { return; }
    let Some(home) = std::env::var_os("HOME") else { return; };
    let cache_root = PathBuf::from(home).join(".cache");
    let directory = cache_root.join("astro.madabu").join("avatars");
    let user_key = format!("{:x}", Sha256::digest(user_id.as_str().as_bytes()));
    let avatar_key = format!("{:x}", Sha256::digest(avatar_url.as_bytes()));
    let prefix = format!("{user_key}-{avatar_key}");
    if fs::read_dir(&directory).ok().is_some_and(|entries| entries.flatten().any(|entry| {
        entry.file_name().to_string_lossy().starts_with(&prefix)
            && entry.file_type().ok().is_some_and(|kind| kind.is_file())
    })) { return; }
    let source = matrix_sdk::ruma::events::room::MediaSource::Plain(mxc);
    let Ok(bytes) = (MediaManager::new(client).thumbnail(source, 32, 32).await) else { return; };
    if bytes.is_empty() || bytes.len() > 32 * 1024 { return; }
    let extension = if bytes.starts_with(b"\x89PNG\r\n\x1a\n") { "png" }
        else if bytes.starts_with(b"\xff\xd8\xff") { "jpg" }
        else if bytes.len() >= 12 && &bytes[..4] == b"RIFF" && &bytes[8..12] == b"WEBP" { "webp" }
        else { return; };
    if fs::create_dir_all(&directory).is_err() { return; }
    let filename = format!("{prefix}.{extension}");
    let destination = directory.join(&filename);
    let temporary = directory.join(format!(".{filename}.{}.tmp", std::process::id()));
    let write_result = (|| -> std::io::Result<()> {
        let mut file = fs::OpenOptions::new().write(true).create_new(true).open(&temporary)?;
        file.write_all(&bytes)?;
        file.sync_all()?;
        fs::rename(&temporary, &destination)?;
        Ok(())
    })();
    if write_result.is_err() { let _ = fs::remove_file(&temporary); return; }
    if let Ok(entries) = fs::read_dir(&directory) {
        for entry in entries.flatten() {
            let name = entry.file_name().to_string_lossy().into_owned();
            if name.starts_with(&format!("{user_key}-")) && name != filename {
                let _ = fs::remove_file(entry.path());
            }
        }
    }
}

/// Call lifecycle notices are often ordinary m.room.message events such as
/// "[call started]". They are protocol status, not user-authored chat.
fn is_call_lifecycle_message(body: &str) -> bool {
    let normalized = body.trim().trim_start_matches('[').trim_end_matches(']')
        .trim().to_ascii_lowercase();
    let lifecycle = [
        "call started", "call ended", "call joined", "call left",
        "call ringing", "call missed", "call has started", "call has ended",
        "voice call started", "voice call ended",
        "video call started", "video call ended",
        "started a call", "ended a call", "joined the call", "left the call",
        "call was started", "call was ended",
    ];
    if lifecycle.contains(&normalized.as_str()) {
        return true;
    }

    // Some clients prefix the generated notice with the caller's display
    // name, e.g. "[Alice Smith started a call]". Match only the known
    // lifecycle suffixes; ordinary user-authored messages remain untouched.
    lifecycle.iter().any(|phrase| {
        normalized.strip_suffix(phrase)
            .is_some_and(|prefix| prefix.trim().ends_with(|ch: char| ch.is_alphanumeric()))
            && normalized.ends_with(&format!(" {phrase}"))
    })
}

/// Read the account-level room push rule before creating a local notification.
/// The SDK keeps this ruleset current when another Matrix session changes it.
async fn room_notifications_muted(client: &Client, room: &Room) -> bool {
    let settings = client.notification_settings().await;
    matches!(
        settings.get_user_defined_room_notification_mode(room.room_id()).await,
        Some(RoomNotificationMode::Mute)
    )
}

/// Register a global Matrix sync handler. This does not depend on an open
/// room timeline, so messages in other joined rooms are also collected.
pub fn register_notification_handler(client: &Client, queue: NotificationQueue) {
    client.add_event_handler(
        move |event: OriginalSyncRoomMessageEvent, room: Room, client: Client| {
            let queue = queue.clone();

            async move {
                // Respect the account-level room mute rule for Astro's local
                // notification queue as well as the homeserver push rules.
                if room_notifications_muted(&client, &room).await {
                    return;
                }

                // Ignore messages sent by the currently logged-in account.
                let sender = event.sender.to_string();
                let own_user_id = client.user_id().map(|id| id.to_string());

                if own_user_id.as_deref() == Some(sender.as_str()) {
                    return;
                }

                // Verification requests and generated call-state notices are
                // handled by their own subsystems, not as chat notifications.
                if matches!(&event.content.msgtype, MessageType::VerificationRequest(_))
                    || is_call_lifecycle_message(event.content.body()) {
                    return;
                }

                if let Ok(Some(member)) = room.get_member(&event.sender).await {
                    let avatar = member.avatar_url().map(ToString::to_string);
                    let cache_client = client.clone();
                    let cache_user = event.sender.clone();
                    tokio::spawn(async move {
                        cache_notification_avatar(&cache_client, &cache_user, avatar.as_deref()).await;
                    });
                }

                queue.push(NotificationEvent {
                    room_id: room.room_id().to_string(),
                    event_id: event.event_id.to_string(),
                    sender,
                    body: event.content.body().to_owned(),
                });
            }
        },
    );
}

/// Register a global handler for MSC4075 incoming-call notifications.
/// Only live ring events explicitly mentioning this account are surfaced.
pub fn register_incoming_call_handler(client: &Client, queue: NotificationQueue) {
    let membership_queue = queue.clone();
    let decline_queue = queue.clone();
    client.add_event_handler(
        // Use the catch-all message-like event type and filter by variant.
        // matrix-sdk 0.19.1's typed handler dispatch matches the canonical
        // event type string exactly, so a typed m.rtc.notification handler
        // does not receive the MSC4075 unstable org.matrix.msc4075.* alias.
        // AnySyncMessageLikeEvent has no single static event type and lets us
        // accept both the stable and unstable names.
        move |event: AnySyncMessageLikeEvent, room: Room, client: Client| {
            let queue = queue.clone();

            async move {
                // A room mute suppresses all room notification banners,
                // including incoming-call alerts generated by Astro.
                if room_notifications_muted(&client, &room).await {
                    return;
                }

                let AnySyncMessageLikeEvent::RtcNotification(
                    SyncMessageLikeEvent::Original(event)
                ) = event else {
                    return;
                };

                if event.content.notification_type != NotificationType::Ring {
                    return;
                }

                // A valid MSC4075 ring must reference the MatrixRTC membership
                // event that established the caller's presence. Reject
                // incomplete or unrelated ring-shaped events.
                if event.content.relates_to.is_none() {
                    return;
                }

                let Some(own_user_id) = client.user_id() else {
                    return;
                };

                if event.sender == own_user_id {
                    return;
                }

                let addressed_to_user = event.content.mentions.as_ref().is_some_and(
                    |mentions| {
                        mentions.room
                            || mentions.user_ids.iter().any(|user_id| user_id == &own_user_id)
                    },
                );

                if !addressed_to_user {
                    return;
                }

                // MSC4075 uses sender_ts unless it differs from the homeserver
                // timestamp by more than 20 seconds. Ignore expired rings.
                let expires_at_ms: u64 = event
                    .content
                    .expiration_ts(event.origin_server_ts, None)
                    .get()
                    .into();
                let now_ms = SystemTime::now()
                    .duration_since(UNIX_EPOCH)
                    .unwrap_or_default()
                    .as_millis() as u64;

                if expires_at_ms <= now_ms {
                    return;
                }

                let call_intent = match event.content.call_intent.as_ref() {
                    Some(CallIntent::Audio) => "audio",
                    Some(CallIntent::Video) => "video",
                    Some(_) | None => "unknown",
                };

                let sender = event.sender.to_string();
                // A caller who is no longer a joined room member cannot
                // produce an actionable incoming-call banner.
                let Some(sender_member) = room.get_member(&event.sender).await.ok().flatten() else {
                    return;
                };
                // Resolve the display name locally only after the decrypted
                // ring event and current room membership have been checked.
                let display_name = sender_member.display_name()
                    .map(str::trim)
                    .filter(|name| !name.is_empty())
                    .map(str::to_owned)
                    .unwrap_or_else(|| sender.clone());
                let avatar_url = sender_member.avatar_url().map(ToString::to_string);
                let cache_client = client.clone();
                let cache_user = event.sender.clone();
                tokio::spawn(async move {
                    cache_notification_avatar(&cache_client, &cache_user, avatar_url.as_deref()).await;
                });

                queue.push_incoming_call(IncomingCallEvent {
                    room_id: room.room_id().to_string(),
                    event_id: event.event_id.to_string(),
                    sender,
                    display_name,
                    avatar_url,
                    call_intent: call_intent.to_owned(),
                    expires_at_ms,
                });
            }
        },
    );

    // Cinny and other MatrixRTC clients may publish only MSC3401 room-state
    // memberships, without an MSC4075 ring event. Treat a fresh membership
    // from the other participant in a two-person room as incoming-call activity.
    // This path identifies the caller; it does not implement legacy invites or
    // create Answer/Decline actions.
    client.add_event_handler(
        move |event: Raw<AnySyncStateEvent>, room: Room, client: Client| {
            let queue = membership_queue.clone();

            async move {
                let Ok(value) = serde_json::from_str::<Value>(event.json().get()) else {
                    return;
                };
                if value.get("type").and_then(Value::as_str)
                    != Some("org.matrix.msc3401.call.member") {
                    return;
                }

                let Some(own_user_id) = client.user_id() else { return; };
                let Some(sender_str) = value.get("sender").and_then(Value::as_str) else { return; };
                let Ok(sender) = UserId::parse(sender_str) else { return; };
                if sender == own_user_id {
                    return;
                }

                let Some(state_key) = value.get("state_key").and_then(Value::as_str) else { return; };
                let Some(content) = value.get("content").filter(|content| content.is_object()) else {
                    return;
                };
                let Some(device_id) = content.get("device_id").and_then(Value::as_str)
                    .filter(|device_id| !device_id.is_empty()) else { return; };
                let expected_state_key = format!("_{sender}_{device_id}_m.call");
                let alternate_state_key = format!("{sender}_{device_id}_m.call");
                if state_key != expected_state_key && state_key != alternate_state_key {
                    return;
                }
                if content.get("application").and_then(Value::as_str) != Some("m.call")
                    || content.get("scope").and_then(Value::as_str) != Some("m.room") {
                    return;
                }

                // Empty content or an absent expiry is a cleared/inactive
                // membership, not an incoming call.
                let Some(expires) = content.get("expires").and_then(Value::as_u64)
                    .filter(|expires| *expires > 0 && *expires <= 24 * 60 * 60 * 1000)
                    else { return; };
                let Some(origin_server_ts) = value.get("origin_server_ts").and_then(Value::as_u64)
                    else { return; };
                let expires_at_ms = origin_server_ts.saturating_add(expires);
                let now_ms = SystemTime::now()
                    .duration_since(UNIX_EPOCH)
                    .unwrap_or_default()
                    .as_millis() as u64;
                if expires_at_ms <= now_ms || origin_server_ts > now_ms.saturating_add(20_000) {
                    return;
                }

                // Only surface the event while it remains the current state
                // for this exact sender/device membership key.
                let event_id = value.get("event_id").and_then(Value::as_str)
                    .unwrap_or_default().to_owned();
                if event_id.is_empty() {
                    return;
                }
                let Ok(state_events) = room.get_state_events(
                    StateEventType::from("org.matrix.msc3401.call.member")
                ).await else { return; };
                let mut is_current = false;
                let mut own_active_membership = false;
                for state_event in state_events {
                    let raw = match state_event {
                        matrix_sdk::deserialized_responses::RawAnySyncOrStrippedState::Sync(raw) => raw,
                        matrix_sdk::deserialized_responses::RawAnySyncOrStrippedState::Stripped(_) => continue,
                    };
                    let Ok(current) = serde_json::from_str::<Value>(raw.json().get()) else { continue; };
                    if current.get("state_key").and_then(Value::as_str) == Some(state_key)
                        && current.get("event_id").and_then(Value::as_str) == Some(event_id.as_str()) {
                        is_current = true;
                    }

                    // If this account already has an active RTC membership
                    // from one of its devices, this is a participant update,
                    // not a new incoming call for the account.
                    if current.get("sender").and_then(Value::as_str) == Some(own_user_id.as_str()) {
                        let own_content = current.get("content").unwrap_or(&Value::Null);
                        let own_expiry = own_content.get("expires").and_then(Value::as_u64);
                        let own_timestamp = current.get("origin_server_ts").and_then(Value::as_u64);
                        if own_content.get("application").and_then(Value::as_str) == Some("m.call")
                            && own_content.get("scope").and_then(Value::as_str) == Some("m.room")
                            && own_expiry.is_some_and(|expiry| expiry > 0)
                            && own_timestamp.is_some_and(|timestamp| {
                                timestamp.saturating_add(own_expiry.unwrap_or_default()) > now_ms
                            }) {
                            own_active_membership = true;
                        }
                    }
                }
                if !is_current || own_active_membership {
                    return;
                }

                // Do not identify a participant in a group call as a direct
                // caller. Require exactly two joined human members.
                let Ok(joined_ids) = room.human_member_ids(matrix_sdk::RoomMemberships::JOIN).await
                    else { return; };
                if joined_ids.len() != 2
                    || !joined_ids.iter().any(|id| id.as_str() == own_user_id.as_str())
                    || !joined_ids.iter().any(|id| id.as_str() == sender.as_str()) {
                    return;
                }

                let Some(sender_member) = room.get_member(&sender).await.ok().flatten() else {
                    return;
                };
                let sender_id = sender.to_string();
                let display_name = sender_member.display_name()
                    .map(str::trim)
                    .filter(|name| !name.is_empty())
                    .map(str::to_owned)
                    .unwrap_or_else(|| sender_id.clone());
                let avatar_url = sender_member.avatar_url().map(ToString::to_string);
                let cache_client = client.clone();
                let cache_user = sender.clone();
                tokio::spawn(async move {
                    cache_notification_avatar(&cache_client, &cache_user, avatar_url.as_deref()).await;
                });
                let call_intent = match content.get("m.call.intent").and_then(Value::as_str) {
                    Some("audio") => "audio",
                    Some("video") => "video",
                    _ => "unknown",
                };

                queue.push_incoming_call(IncomingCallEvent {
                    room_id: room.room_id().to_string(),
                    event_id,
                    sender: sender_id,
                    display_name,
                    avatar_url,
                    call_intent: call_intent.to_owned(),
                    expires_at_ms,
                });
            }
        },
    );

    // MSC4310 declines are relations to the exact MSC4075 notification event.
    // The caller uses this to stop ringing, and for one-to-one calls to end
    // its LiveKit session and withdraw its MatrixRTC membership.
    client.add_event_handler(
        move |event: AnySyncMessageLikeEvent, room: Room| {
            let queue = decline_queue.clone();

            async move {
                let AnySyncMessageLikeEvent::RtcDecline(
                    SyncMessageLikeEvent::Original(event)
                ) = event else {
                    return;
                };

                queue.push_incoming_call_decline(IncomingCallDecline {
                    room_id: room.room_id().to_string(),
                    notification_event_id: event.content.relates_to.event_id.to_string(),
                    sender: event.sender.to_string(),
                });
            }
        },
    );
}
