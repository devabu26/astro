use super::*;

use matrix_sdk::notification_settings::{IsEncrypted, IsOneToOne, RoomNotificationMode};
use matrix_sdk::ruma::api::client::room::create_room::v3::{
    Request as CreateRoomRequest, RoomPreset,
};
use matrix_sdk::ruma::events::{
    room::{encryption::RoomEncryptionEventContent, join_rules::JoinRule},
    InitialStateEvent,
};
use matrix_sdk::ruma::UserId;

// Build an HTML fallback containing Matrix-compatible links for selected mentions.
// The plain-text body remains unchanged for clients that do not render HTML.
fn escape_matrix_html(value: &str) -> String {
    value
        .replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
        .replace('\'', "&#39;")
}

fn parse_mention_token(value: &str) -> Option<(usize, usize, String)> {
    let mut parts = value.splitn(3, ':');
    let start = parts.next()?.parse::<usize>().ok()?;
    let length = parts.next()?.parse::<usize>().ok()?;
    let user_id = parts.next()?.to_owned();
    Some((start, length, user_id))
}

fn utf16_range_to_byte_range(message: &str, start: usize, length: usize) -> Option<(usize, usize)> {
    let end = start.checked_add(length)?;
    let mut units = 0usize;
    let mut byte_start = None;
    let mut byte_end = None;

    for (byte_index, ch) in message.char_indices() {
        if units == start {
            byte_start = Some(byte_index);
        }
        if units == end {
            byte_end = Some(byte_index);
            break;
        }
        units += ch.len_utf16();
        if units > start && byte_start.is_none() {
            return None;
        }
        if units > end {
            return None;
        }
    }
    if units == start && byte_start.is_none() {
        byte_start = Some(message.len());
    }
    if units == end && byte_end.is_none() {
        byte_end = Some(message.len());
    }
    Some((byte_start?, byte_end?))
}

fn render_formatted_inline(message: &str, mention_links: &[(usize, usize, String)]) -> String {
    let mut output = String::new();
    let mut cursor = 0usize;
    let mut links = mention_links.to_vec();
    links.sort_by_key(|(start, _, _)| *start);

    while cursor < message.len() {
        if let Some((start, end, user_id)) = links.iter().find(|(start, end, _)| {
            *start == cursor
                && *end > *start
                && *end <= message.len()
                && message.is_char_boundary(*end)
        }) {
            let label = &message[*start..*end];
            if label.starts_with('@') {
                let href = format!("https://matrix.to/#/{user_id}");
                output.push_str(&format!(
                    "<a href=\"{}\">{}</a>",
                    escape_matrix_html(&href),
                    escape_matrix_html(label)
                ));
                cursor = *end;
                continue;
            }
        }

        let formats = [
            ("**", "<strong>", "</strong>"),
            ("~~", "<del>", "</del>"),
            ("`", "<code>", "</code>"),
            ("*", "<em>", "</em>"),
            ("_", "<em>", "</em>"),
        ];
        let mut matched = false;
        for (marker, open, close) in formats {
            if message[cursor..].starts_with(marker) {
                let inner_start = cursor + marker.len();
                if let Some(relative_end) = message[inner_start..].find(marker) {
                    let inner_end = inner_start + relative_end;
                    if inner_end > inner_start && message.is_char_boundary(inner_end) {
                        let inner_links: Vec<(usize, usize, String)> = links
                            .iter()
                            .filter_map(|(link_start, link_end, user_id)| {
                                if *link_start >= inner_start && *link_end <= inner_end {
                                    Some((
                                        *link_start - inner_start,
                                        *link_end - inner_start,
                                        user_id.clone(),
                                    ))
                                } else {
                                    None
                                }
                            })
                            .collect();
                        output.push_str(open);
                        output.push_str(&render_formatted_inline(
                            &message[inner_start..inner_end],
                            &inner_links,
                        ));
                        output.push_str(close);
                        cursor = inner_end + marker.len();
                        matched = true;
                        break;
                    }
                }
            }
        }
        if matched {
            continue;
        }

        let ch = message[cursor..]
            .chars()
            .next()
            .expect("cursor is within message");
        if ch == '\n' {
            output.push_str("<br />");
        } else {
            output.push_str(&escape_matrix_html(&ch.to_string()));
        }
        cursor += ch.len_utf8();
    }
    output
}

fn formatted_mention_body(message: &str, mention_links: &[(usize, usize, String)]) -> String {
    render_formatted_inline(message, mention_links)
}

fn contains_supported_formatting(message: &str) -> bool {
    ["**", "~~", "`", "*", "_"]
        .iter()
        .any(|marker| message.match_indices(marker).count() >= 2)
}

/// Turn Matrix SDK send failures into user-facing guidance while retaining
/// the full SDK detail in the application log. Match narrow, known error
/// descriptions; unknown errors get a safe generic message rather than leaking
/// raw implementation details into the composer.
fn matrix_message_send_error(error: &impl std::fmt::Display) -> String {
    let detail = error.to_string();
    let normalized = detail.to_ascii_lowercase();

    eprintln!("ASTRO_MATRIX_SEND_ERROR: {}", detail);

    if normalized.contains("cross-signing is not set up on your account")
        || normalized.contains("crosssigningnotsetup")
    {
        return concat!(
            "This Matrix account has not finished setting up cross-signing, which is ",
            "required to send encrypted messages securely. Open Settings → Privacy & ",
            "Security → Matrix Security and complete the account security setup, ",
            "then try sending again."
        ).to_owned();
    }

    if normalized.contains("your device is not verified")
        || normalized.contains("sender device is not verified")
        || normalized.contains("sendingfromunverifieddevice")
    {
        return concat!(
            "This Astro session is not verified as part of your Matrix identity, so ",
            "it cannot send encrypted messages. Verify this device from another ",
            "trusted Matrix session, then try again. Open Settings → Privacy & ",
            "Security → Matrix Security to review this session."
        ).to_owned();
    }

    if normalized.contains("verifieduserchangedidentity")
        || normalized.contains("users that were verified have changed their identity")
    {
        return concat!(
            "A member's previously verified Matrix identity has changed. Astro has ",
            "blocked this message to protect the room. Ask the affected member to ",
            "verify their current device or confirm their identity change, then retry."
        ).to_owned();
    }

    if normalized.contains("verifieduserhasunsigneddevice")
        || normalized.contains("verified users have unsigned devices")
    {
        return concat!(
            "A verified room member has an unverified device. Astro cannot safely ",
            "share the room's encryption key with it. Ask that member to verify or ",
            "review the new device from a trusted Matrix session, then try again."
        ).to_owned();
    }

    if normalized.contains("encryption failed due to an error collecting the recipient devices")
        || normalized.contains("sessionrecipientcollectionerror")
    {
        return concat!(
            "Astro could not prepare the encryption keys for this room's devices. ",
            "Check your connection, allow the room to finish syncing, and try again. ",
            "If it continues, review Matrix Security and the device verification state."
        ).to_owned();
    }

    if normalized.contains("m_unknown_token")
        || normalized.contains("unknown token")
        || normalized.contains("401 unauthorized")
    {
        return concat!(
            "Your Matrix session has expired or been rejected by the homeserver. ",
            "Open Settings → Accounts and sign in to this account again. Your message ",
            "has not been sent."
        ).to_owned();
    }

    if normalized.contains("m_limit_exceeded")
        || normalized.contains("rate limit")
        || normalized.contains("too many requests")
    {
        return "The homeserver is temporarily rate-limiting messages. Wait a short while, then try again.".to_owned();
    }

    if normalized.contains("m_forbidden")
        || normalized.contains("403 forbidden")
        || normalized.contains("not allowed to send")
    {
        return "The homeserver refused this message. You may no longer have permission to send in this room; check your room membership and permissions.".to_owned();
    }

    if normalized.contains("timeout")
        || normalized.contains("network")
        || normalized.contains("connection")
        || normalized.contains("dns")
        || normalized.contains("transport")
    {
        return "Astro could not reach the homeserver to send this message. Check your internet connection and try again. Your message is still in the composer.".to_owned();
    }

    if normalized.contains("room not found")
        || normalized.contains("not joined")
        || normalized.contains("m_not_found")
    {
        return "Astro could not send to this room. It may have been left, removed, or is no longer available to this account. Refresh your room list and try again.".to_owned();
    }

    "Astro could not send this message. It has not been sent and remains in the composer. Check your connection and Matrix Security settings, then try again. Technical details have been recorded in the log.".to_owned()
}

fn plain_text_from_formatting(message: &str) -> String {
    let mut output = String::new();
    let mut cursor = 0usize;
    let formats = ["**", "~~", "`", "*", "_"];
    while cursor < message.len() {
        let mut matched = false;
        for marker in formats {
            if message[cursor..].starts_with(marker) {
                let inner_start = cursor + marker.len();
                if let Some(relative_end) = message[inner_start..].find(marker) {
                    let inner_end = inner_start + relative_end;
                    if inner_end > inner_start && message.is_char_boundary(inner_end) {
                        output.push_str(&plain_text_from_formatting(
                            &message[inner_start..inner_end],
                        ));
                        cursor = inner_end + marker.len();
                        matched = true;
                        break;
                    }
                }
            }
        }
        if matched {
            continue;
        }
        let ch = message[cursor..]
            .chars()
            .next()
            .expect("cursor is within message");
        output.push(ch);
        cursor += ch.len_utf8();
    }
    output
}

#[cfg(test)]
mod mention_format_tests {
    use super::{
        formatted_mention_body, parse_mention_token, plain_text_from_formatting,
        utf16_range_to_byte_range,
    };

    #[test]
    fn exact_ranges_link_only_the_selected_occurrence() {
        let message = "literal @Alice then @Alice";
        let (start, end) = utf16_range_to_byte_range(message, 20, 6).unwrap();
        let html =
            formatted_mention_body(message, &[(start, end, "@alice:example.org".to_owned())]);
        assert!(html.starts_with("literal @Alice then "));
        assert!(html.contains("<a href=\"https://matrix.to/#/@alice:example.org\">@Alice</a>"));
    }

    #[test]
    fn converts_utf16_offsets_after_astral_characters() {
        let message = "😀 @Alice";
        let (start, end) = utf16_range_to_byte_range(message, 3, 6).unwrap();
        assert_eq!(&message[start..end], "@Alice");
    }

    #[test]
    fn parses_encoded_mention_tokens_with_server_colons() {
        let parsed = parse_mention_token("12:6:@alice:example.org").unwrap();
        assert_eq!(parsed, (12, 6, "@alice:example.org".to_owned()));
    }

    #[test]
    fn renders_supported_inline_formatting_as_matrix_html() {
        let html = formatted_mention_body("**bold** and *italic* and ~~removed~~ and `code`", &[]);
        assert_eq!(
            html,
            "<strong>bold</strong> and <em>italic</em> and <del>removed</del> and <code>code</code>"
        );
    }

    #[test]
    fn plain_fallback_removes_formatting_markers() {
        assert_eq!(
            plain_text_from_formatting("**bold** and *italic* and `code`"),
            "bold and italic and code"
        );
    }

    #[test]
    fn formatting_does_not_disable_mention_links() {
        let message = "**hello @Alice**";
        let (start, end) = utf16_range_to_byte_range(message, 8, 6).unwrap();
        let html =
            formatted_mention_body(message, &[(start, end, "@alice:example.org".to_owned())]);
        assert!(html.starts_with("<strong>hello "));
        assert!(html.contains("<a href=\"https://matrix.to/#/@alice:example.org\">@Alice</a>"));
        assert!(html.ends_with("</strong>"));
    }

    #[test]
    fn escapes_untrusted_message_text() {
        let html = formatted_mention_body("<script>alert(1)</script>", &[]);
        assert_eq!(html, "&lt;script&gt;alert(1)&lt;/script&gt;");
    }

    #[test]
    fn explains_unverified_sender_device_error() {
        let message = matrix_message_send_error(
            &"Encryption failed because your device is not verified"
        );
        assert!(message.contains("This Astro session is not verified"));
        assert!(message.contains("Verify this device"));
        assert!(message.contains("Matrix Security"));
    }

    #[test]
    fn explains_missing_cross_signing() {
        let message = matrix_message_send_error(
            &"Encryption failed because cross-signing is not set up on your account"
        );
        assert!(message.contains("has not finished setting up cross-signing"));
        assert!(message.contains("Matrix Security"));
    }

    #[test]
    fn explains_changed_recipient_identity() {
        let message = matrix_message_send_error(
            &"one or more users that were verified have changed their identity"
        );
        assert!(message.contains("previously verified Matrix identity has changed"));
        assert!(message.contains("blocked this message"));
    }

    #[test]
    fn explains_recipient_device_collection_failure() {
        let message = matrix_message_send_error(
            &"encryption failed due to an error collecting the recipient devices: timeout"
        );
        assert!(message.contains("could not prepare the encryption keys"));
        assert!(message.contains("finish syncing"));
    }

    #[test]
    fn explains_expired_matrix_session() {
        let message = matrix_message_send_error(&"M_UNKNOWN_TOKEN");
        assert!(message.contains("session has expired"));
        assert!(message.contains("sign in"));
    }

    #[test]
    fn gives_friendly_fallback_for_unknown_errors() {
        let message = matrix_message_send_error(&"some unexpected SDK failure");
        assert!(message.contains("Astro could not send this message"));
        assert!(message.contains("Technical details have been recorded"));
    }
}

fn wav_voice_waveform(data: &[u8], bins: usize) -> Option<Vec<f32>> {
    if bins == 0 || data.len() < 44 || &data[0..4] != b"RIFF" || &data[8..12] != b"WAVE" {
        return None;
    }

    let mut offset = 12usize;
    let mut pcm_16bit_mono = false;
    while offset.checked_add(8)? <= data.len() {
        let chunk_size =
            u32::from_le_bytes(data.get(offset + 4..offset + 8)?.try_into().ok()?) as usize;
        let chunk_start = offset.checked_add(8)?;
        let chunk_end = chunk_start.checked_add(chunk_size)?;
        if chunk_end > data.len() {
            return None;
        }

        if &data[offset..offset + 4] == b"fmt " {
            if chunk_size < 16 {
                return None;
            }
            let format = u16::from_le_bytes(data[chunk_start..chunk_start + 2].try_into().ok()?);
            let channels =
                u16::from_le_bytes(data[chunk_start + 2..chunk_start + 4].try_into().ok()?);
            let bits_per_sample =
                u16::from_le_bytes(data[chunk_start + 14..chunk_start + 16].try_into().ok()?);
            pcm_16bit_mono = format == 1 && channels == 1 && bits_per_sample == 16;
        } else if &data[offset..offset + 4] == b"data" {
            if !pcm_16bit_mono || chunk_end <= chunk_start {
                return None;
            }

            let sample_count = (chunk_end - chunk_start) / 2;
            if sample_count == 0 {
                return None;
            }

            let mut waveform = Vec::with_capacity(bins);
            for bin in 0..bins {
                let first = bin * sample_count / bins;
                let last = ((bin + 1) * sample_count / bins)
                    .max(first + 1)
                    .min(sample_count);
                let byte_start = chunk_start + first * 2;
                let byte_end = chunk_start + last * 2;
                let peak = data[byte_start..byte_end]
                    .chunks_exact(2)
                    .map(|sample| {
                        i16::from_le_bytes([sample[0], sample[1]]).unsigned_abs() as f32 / 32768.0
                    })
                    .fold(0.0f32, f32::max);
                waveform.push(peak.clamp(0.0, 1.0));
            }
            return Some(waveform);
        }

        offset = chunk_start
            .checked_add(chunk_size)?
            .checked_add(chunk_size & 1)?;
    }

    None
}

#[cfg(test)]
mod voice_waveform_tests {
    use super::wav_voice_waveform;

    fn pcm_wav(samples: &[i16]) -> Vec<u8> {
        let data_size = (samples.len() * 2) as u32;
        let mut wav = Vec::new();
        wav.extend_from_slice(b"RIFF");
        wav.extend_from_slice(&(36 + data_size).to_le_bytes());
        wav.extend_from_slice(b"WAVEfmt ");
        wav.extend_from_slice(&16u32.to_le_bytes());
        wav.extend_from_slice(&1u16.to_le_bytes());
        wav.extend_from_slice(&1u16.to_le_bytes());
        wav.extend_from_slice(&48000u32.to_le_bytes());
        wav.extend_from_slice(&96000u32.to_le_bytes());
        wav.extend_from_slice(&2u16.to_le_bytes());
        wav.extend_from_slice(&16u16.to_le_bytes());
        wav.extend_from_slice(b"data");
        wav.extend_from_slice(&data_size.to_le_bytes());
        for sample in samples {
            wav.extend_from_slice(&sample.to_le_bytes());
        }
        wav
    }

    #[test]
    fn waveform_uses_real_pcm_peak_levels() {
        let wav = pcm_wav(&[0, 16384, -32768, 0]);
        let waveform = wav_voice_waveform(&wav, 2).unwrap();
        assert_eq!(waveform, vec![0.5, 1.0]);
    }

    #[test]
    fn waveform_rejects_non_wav_and_empty_audio() {
        assert!(wav_voice_waveform(b"not a wav", 16).is_none());
        let wav = pcm_wav(&[]);
        assert!(wav_voice_waveform(&wav, 16).is_none());
    }
}

impl MatrixClientManager {
    pub fn create_direct_chat(&self, user_id: &str, encrypted: bool) -> Result<String, String> {
        let parsed_user_id = UserId::parse(user_id.trim()).map_err(|error| {
            format!("Invalid Matrix username. Use a full ID such as @alice:example.org: {error}")
        })?;

        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        self.runtime.block_on(async {
            // Do not make a duplicate decision from the pre-sync room cache.
            if !self.initial_sync_complete.load(Ordering::Acquire) {
                return Err(
                    "Matrix is still synchronising. Please try starting the conversation again shortly."
                        .to_string()
                );
            }

            let current_user_id = client.user_id().map(|user_id| user_id.to_owned());
            for room in client.joined_rooms() {
                let info = room.clone_info();
                if info.room_type() == Some(&RoomType::Space)
                    || info.joined_members_count() != 2
                {
                    continue;
                }

                // Do not require the m.direct account-data marker here: older
                // one-to-one conversations may not be indexed there. A private,
                // invite-only room with exactly these two joined users is still
                // the existing conversation. Public rooms are never reused.
                // If join-rule state is absent, fail closed rather than risk a
                // duplicate while the local room cache is incomplete.
                match info.join_rule() {
                    Some(JoinRule::Invite) => {}
                    Some(_) => continue,
                    None => {
                        return Err(format!(
                            "Could not verify whether existing direct room {} is private. Please retry after synchronisation.",
                            room.room_id()
                        ));
                    }
                }

                // Lazy member loading makes members_no_sync() incomplete.
                // Synchronise candidate membership before deciding to create.
                let members = room.members(RoomMemberships::JOIN).await
                    .map_err(|error| format!(
                        "Could not verify members of existing direct room {}: {error}",
                        room.room_id()
                    ))?;
                if members.len() != 2 {
                    continue;
                }

                let other_members: Vec<_> = members
                    .iter()
                    .filter(|member| {
                        Some(member.user_id()) != current_user_id.as_deref()
                    })
                    .collect();

                if other_members.len() == 1
                    && other_members[0].user_id().as_str() == parsed_user_id.as_str()
                {
                    return Ok(room.room_id().to_string());
                }
            }

            let mut request = CreateRoomRequest::new();
            request.invite = vec![parsed_user_id];
            request.is_direct = true;
            request.preset = Some(RoomPreset::TrustedPrivateChat);

            if encrypted {
                request.initial_state.push(
                    InitialStateEvent::with_empty_state_key(
                        RoomEncryptionEventContent::with_recommended_defaults(),
                    )
                    .to_raw_any(),
                );
            }

            let room = client
                .create_room(request)
                .await
                .map_err(|error| format!("Could not create direct chat: {error}"))?;

            Ok(room.room_id().to_string())
        })
    }

    /// Invite a Matrix user to an existing room.
    pub fn invite_user_to_room(&self, room_id: &str, user_id: &str) -> Result<(), String> {
        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id.trim())
            .map_err(|error| format!("Invalid Matrix room ID: {error}"))?;
        let parsed_user_id = UserId::parse(user_id.trim())
            .map_err(|error| format!("Invalid Matrix user ID. Use @user:server.org: {error}"))?;
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;
        let room = client
            .get_room(&parsed_room_id)
            .ok_or_else(|| format!("Matrix room not found: {room_id}"))?;
        self.runtime.block_on(async {
            room.invite_user_by_id(&parsed_user_id)
                .await
                .map_err(|error| format!("Could not invite {user_id}: {error}"))
        })
    }

    /// Update the account-level Matrix push rule for one room.
    pub fn set_room_notifications_muted(&self, room_id: &str, muted: bool) -> Result<(), String> {
        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id.trim())
            .map_err(|error| format!("Invalid Matrix room ID: {error}"))?;
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;
        let room = client
            .get_room(&parsed_room_id)
            .ok_or_else(|| format!("Matrix room not found: {room_id}"))?;
        let settings = self.runtime.block_on(client.notification_settings());

        self.runtime.block_on(async {
            if muted {
                settings
                    .set_room_notification_mode(&parsed_room_id, RoomNotificationMode::Mute)
                    .await
                    .map_err(|error| format!("Could not mute room notifications: {error}"))
            } else {
                let is_encrypted = room
                    .latest_encryption_state()
                    .await
                    .map_err(|error| format!("Could not determine room encryption: {error}"))?
                    .is_encrypted();
                let is_one_to_one = room.compute_is_dm().await.map_err(|error| {
                    format!("Could not determine whether room is a direct chat: {error}")
                })?;
                settings
                    .unmute_room(
                        &parsed_room_id,
                        IsEncrypted::from(is_encrypted),
                        IsOneToOne::from(is_one_to_one),
                    )
                    .await
                    .map_err(|error| format!("Could not unmute room notifications: {error}"))
            }
        })
    }

    /// Leave a Matrix room and remove the user's membership.
    pub fn leave_room(&self, room_id: &str) -> Result<(), String> {
        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
            .map_err(|error| format!("Invalid Matrix room ID: {error}"))?;

        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;
        let room = client
            .get_room(&parsed_room_id)
            .ok_or_else(|| format!("Matrix room not found: {room_id}"))?;

        self.runtime.block_on(async {
            room.leave()
                .await
                .map_err(|error| format!("Could not leave Matrix room: {error}"))
        })?;

        Ok(())
    }

    pub fn send_room_message(
        &self,
        room_id: &str,
        message: &str,
        mention_user_ids: &[String],
    ) -> Result<String, String> {
        if message.trim().is_empty() {
            return Err("Message must not be empty".into());
        }

        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
            .map_err(|error| format!("Invalid Matrix room ID: {error}"))?;

        let room = client
            .get_room(&parsed_room_id)
            .ok_or_else(|| format!("Matrix room not found: {room_id}"))?;

        self.runtime.block_on(async {
            let joined_members: std::collections::HashMap<String, String> = room
                .members_no_sync(RoomMemberships::JOIN)
                .await
                .unwrap_or_default()
                .into_iter()
                .map(|member| {
                    let user_id = member.user_id().to_string();
                    let display_name = member
                        .display_name()
                        .filter(|name| !name.trim().is_empty())
                        .unwrap_or(&user_id)
                        .to_owned();
                    (user_id, display_name)
                })
                .collect();
            let parsed_mentions: Vec<_> = mention_user_ids
                .iter()
                .filter_map(|token| {
                    let (start, length, user_id) = parse_mention_token(token)?;
                    let parsed = UserId::parse(user_id).ok()?;
                    // A room member may mention themselves too. Matrix mention
                    // metadata is valid for the sender as well as other joined users.
                    if !joined_members.contains_key(parsed.as_str()) {
                        return None;
                    }
                    Some((start, length, parsed))
                })
                .collect();
            let mut mentioned_users = Vec::new();
            for (_, _, user_id) in &parsed_mentions {
                if !mentioned_users.contains(user_id) {
                    mentioned_users.push(user_id.clone());
                }
            }
            let mention_links: Vec<(usize, usize, String)> = parsed_mentions
                .iter()
                .filter_map(|(start, length, user_id)| {
                    let (byte_start, byte_end) =
                        utf16_range_to_byte_range(message, *start, *length)?;
                    Some((byte_start, byte_end, user_id.to_string()))
                })
                .collect();
            let mut content = if mention_links.is_empty() && !contains_supported_formatting(message)
            {
                RoomMessageEventContent::text_plain(message.to_owned())
            } else {
                RoomMessageEventContent::text_html(
                    plain_text_from_formatting(message),
                    formatted_mention_body(message, &mention_links),
                )
            };
            if !mentioned_users.is_empty() {
                content = content.add_mentions(Mentions::with_user_ids(mentioned_users));
            }

            let response = room
                .send(content)
                .await
                .map_err(|error| matrix_message_send_error(&error))?;

            Ok(response.response.event_id.to_string())
        })
    }

    /// Create a native MSC3381 poll in a Matrix room.
    pub fn create_room_poll(
        &self,
        room_id: &str,
        question: &str,
        answer_texts: &[String],
        max_selections: u32,
        disclosed: bool,
    ) -> Result<String, String> {
        let question = question.trim();
        if question.is_empty() {
            return Err("Poll question must not be empty".into());
        }
        if answer_texts.len() < 2 || answer_texts.len() > 20 {
            return Err("A poll must have between 2 and 20 answers".into());
        }
        if max_selections == 0 || max_selections as usize > answer_texts.len() {
            return Err("Poll selection limit is invalid".into());
        }
        if question.chars().count() > 255 {
            return Err("Poll question must be 255 characters or fewer".into());
        }

        let mut normalized_answers = Vec::with_capacity(answer_texts.len());
        let mut unique_answers = HashSet::new();
        for answer in answer_texts {
            let answer = answer.trim();
            if answer.is_empty() {
                return Err("Poll answers must not be empty".into());
            }
            if answer.chars().count() > 255 {
                return Err("Poll answers must be 255 characters or fewer".into());
            }
            if !unique_answers.insert(answer.to_lowercase()) {
                return Err("Poll answers must be unique".into());
            }
            normalized_answers.push(answer.to_owned());
        }

        let client = self.client.as_ref().ok_or_else(|| "No active Matrix session".to_string())?;
        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
            .map_err(|error| format!("Invalid Matrix room ID: {error}"))?;
        let room = client.get_room(&parsed_room_id)
            .ok_or_else(|| format!("Matrix room not found: {room_id}"))?;

        self.runtime.block_on(async {
            let answers = normalized_answers.into_iter().enumerate()
                .map(|(index, text)| UnstablePollAnswer::new(format!("answer_{index}"), text))
                .collect::<Vec<_>>();
            let answers = UnstablePollAnswers::try_from(answers)
                .map_err(|error| format!("Invalid poll answers: {error}"))?;
            let mut poll = UnstablePollStartContentBlock::new(question, answers);
            poll.max_selections = max_selections.into();
            poll.kind = if disclosed { PollKind::Disclosed } else { PollKind::Undisclosed };

            let fallback = format!(
                "{}\n{}",
                question,
                answer_texts.iter().enumerate()
                    .map(|(index, answer)| format!("{}. {}", index + 1, answer.trim()))
                    .collect::<Vec<_>>().join("\n")
            );
            let content = NewUnstablePollStartEventContent::plain_text(fallback, poll);
            let event_content =
                AnyMessageLikeEventContent::UnstablePollStart(content.into());
            let response = room.send(event_content)
                .await
                .map_err(|error| format!("Could not create Matrix poll: {error}"))?;
            Ok(response.response.event_id.to_string())
        })
    }

    /// Submit a native Matrix poll response.
    pub fn vote_room_poll(
        &self,
        room_id: &str,
        poll_event_id: &str,
        answer_ids: &[String],
    ) -> Result<String, String> {
        if answer_ids.is_empty() {
            return Err("Select at least one poll answer".into());
        }
        if answer_ids.len() > 20 {
            return Err("Too many poll answers selected".into());
        }
        let mut unique = HashSet::new();
        if answer_ids.iter().any(|answer| answer.trim().is_empty() || !unique.insert(answer)) {
            return Err("Poll answer selection is invalid".into());
        }

        let client = self.client.as_ref().ok_or_else(|| "No active Matrix session".to_string())?;
        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
            .map_err(|error| format!("Invalid Matrix room ID: {error}"))?;
        let parsed_event_id = matrix_sdk::ruma::EventId::parse(poll_event_id)
            .map_err(|error| format!("Invalid poll event ID: {error}"))?;
        let room = client.get_room(&parsed_room_id)
            .ok_or_else(|| format!("Matrix room not found: {room_id}"))?;

        self.runtime.block_on(async {
            let content = UnstablePollResponseEventContent::new(answer_ids.to_vec(), parsed_event_id);
            let event_content = AnyMessageLikeEventContent::UnstablePollResponse(content);
            let response = room.send(event_content).await
                .map_err(|error| format!("Could not vote in Matrix poll: {error}"))?;
            Ok(response.response.event_id.to_string())
        })
    }

    /// End a native Matrix poll.
    pub fn end_room_poll(
        &self,
        room_id: &str,
        poll_event_id: &str,
    ) -> Result<String, String> {
        let client = self.client.as_ref().ok_or_else(|| "No active Matrix session".to_string())?;
        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
            .map_err(|error| format!("Invalid Matrix room ID: {error}"))?;
        let parsed_event_id = matrix_sdk::ruma::EventId::parse(poll_event_id)
            .map_err(|error| format!("Invalid poll event ID: {error}"))?;
        let room = client.get_room(&parsed_room_id)
            .ok_or_else(|| format!("Matrix room not found: {room_id}"))?;

        self.runtime.block_on(async {
            let content = UnstablePollEndEventContent::new("Poll ended", parsed_event_id);
            let event_content = AnyMessageLikeEventContent::UnstablePollEnd(content);
            let response = room.send(event_content).await
                .map_err(|error| format!("Could not end Matrix poll: {error}"))?;
            Ok(response.response.event_id.to_string())
        })
    }

    pub fn subscribe_room_typing(&mut self, room_id: &str) -> Result<(), String> {
        if self.typing_tasks.contains_key(room_id) {
            return Ok(());
        }
        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
            .map_err(|error| format!("Invalid Matrix room ID: {error}"))?;
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;
        let room = client
            .get_room(&parsed_room_id)
            .ok_or_else(|| format!("Matrix room not found: {room_id}"))?;
        let (guard, mut receiver) = room.subscribe_to_typing_notifications();
        let shared_users = Arc::clone(&self.typing_users);
        let room_key = room_id.to_owned();
        let task = self.runtime.spawn(async move {
            let _subscription_guard = guard;
            loop {
                match receiver.recv().await {
                    Ok(users) => {
                        let ids = users
                            .into_iter()
                            .map(|user_id| user_id.to_string())
                            .collect();
                        if let Ok(mut all_users) = shared_users.lock() {
                            all_users.insert(room_key.clone(), ids);
                        }
                    }
                    Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => continue,
                    Err(tokio::sync::broadcast::error::RecvError::Closed) => break,
                }
            }
        });
        if let Ok(mut all_users) = self.typing_users.lock() {
            all_users.insert(room_id.to_owned(), Vec::new());
        }
        self.typing_tasks.insert(room_id.to_owned(), task);
        Ok(())
    }

    pub fn unsubscribe_room_typing(&mut self, room_id: &str) {
        if let Some(task) = self.typing_tasks.remove(room_id) {
            task.abort();
        }
        if let Ok(mut all_users) = self.typing_users.lock() {
            all_users.remove(room_id);
        }
    }

    pub fn set_room_typing_notice(&self, room_id: &str, typing: bool) -> Result<(), String> {
        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
            .map_err(|error| format!("Invalid Matrix room ID: {error}"))?;
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;
        let room = client
            .get_room(&parsed_room_id)
            .ok_or_else(|| format!("Matrix room not found: {room_id}"))?;
        self.runtime.block_on(async {
            room.typing_notice(typing)
                .await
                .map_err(|error| format!("Could not update Matrix typing notice: {error}"))
        })
    }

    pub fn poll_room_typing(&self, room_id: &str) -> Result<String, String> {
        let users = self
            .typing_users
            .lock()
            .map_err(|_| "Could not access Matrix typing state".to_string())?
            .get(room_id)
            .cloned()
            .unwrap_or_default();
        serde_json::to_string(&users)
            .map_err(|error| format!("Could not encode Matrix typing state: {error}"))
    }

    /// Send a plain-text reply to an existing room timeline event.

    pub fn send_room_reply(
        &self,
        room_id: &str,
        event_id: &str,
        message: &str,
        mention_user_ids: &[String],
    ) -> Result<(), String> {
        if message.trim().is_empty() {
            return Err("Reply must not be empty".into());
        }

        let parsed_event_id = matrix_sdk::ruma::EventId::parse(event_id)
            .map_err(|error| format!("Invalid Matrix event ID: {error}"))?;

        let timeline = self
            .timelines
            .get(room_id)
            .ok_or_else(|| format!("No active timeline for room: {room_id}"))?;

        self.runtime.block_on(async {
            let own_user_id = self
                .client
                .as_ref()
                .and_then(|client| client.user_id().map(ToString::to_string));
            let joined_members: std::collections::HashMap<String, String> = timeline
                .room()
                .members_no_sync(RoomMemberships::JOIN)
                .await
                .unwrap_or_default()
                .into_iter()
                .map(|member| {
                    let user_id = member.user_id().to_string();
                    let display_name = member
                        .display_name()
                        .filter(|name| !name.trim().is_empty())
                        .unwrap_or(&user_id)
                        .to_owned();
                    (user_id, display_name)
                })
                .collect();
            let parsed_mentions: Vec<_> = mention_user_ids
                .iter()
                .filter_map(|token| {
                    let (start, length, user_id) = parse_mention_token(token)?;
                    let parsed = UserId::parse(user_id).ok()?;
                    if own_user_id.as_deref() == Some(parsed.as_str())
                        || !joined_members.contains_key(parsed.as_str())
                    {
                        return None;
                    }
                    Some((start, length, parsed))
                })
                .collect();
            let mut mentioned_users = Vec::new();
            for (_, _, user_id) in &parsed_mentions {
                if !mentioned_users.contains(user_id) {
                    mentioned_users.push(user_id.clone());
                }
            }
            let mention_links: Vec<(usize, usize, String)> = parsed_mentions
                .iter()
                .filter_map(|(start, length, user_id)| {
                    let (byte_start, byte_end) =
                        utf16_range_to_byte_range(message, *start, *length)?;
                    Some((byte_start, byte_end, user_id.to_string()))
                })
                .collect();
            let mut content = if mention_links.is_empty() {
                RoomMessageEventContentWithoutRelation::text_plain(message.to_owned())
            } else {
                RoomMessageEventContentWithoutRelation::text_html(
                    message.to_owned(),
                    formatted_mention_body(message, &mention_links),
                )
            };
            if !mentioned_users.is_empty() {
                content = content.add_mentions(Mentions::with_user_ids(mentioned_users));
            }

            timeline
                .send_reply(content, parsed_event_id)
                .await
                .map(|_| ())
                .map_err(|error| format!("Could not send Matrix reply: {error}"))
        })
    }

    /// Edit an existing plain-text room message.

    pub fn edit_room_message(
        &self,
        room_id: &str,
        event_id: &str,
        message: &str,
    ) -> Result<(), String> {
        if message.trim().is_empty() {
            return Err("Edited message must not be empty".into());
        }

        let parsed_event_id = matrix_sdk::ruma::EventId::parse(event_id)
            .map_err(|error| format!("Invalid Matrix event ID: {error}"))?;

        let timeline = self
            .timelines
            .get(room_id)
            .ok_or_else(|| format!("No active timeline for room: {room_id}"))?;

        let item_id = TimelineEventItemId::EventId(parsed_event_id);
        let content = RoomMessageEventContentWithoutRelation::text_plain(message.to_owned());

        self.runtime.block_on(async {
            timeline
                .edit(&item_id, EditedContent::RoomMessage(content))
                .await
                .map_err(|error| format!("Could not edit Matrix message: {error}"))
        })
    }

    /// Redact an existing room timeline event.

    pub fn redact_room_event(&self, room_id: &str, event_id: &str) -> Result<(), String> {
        let parsed_event_id = matrix_sdk::ruma::EventId::parse(event_id)
            .map_err(|error| format!("Invalid Matrix event ID: {error}"))?;

        let timeline = self
            .timelines
            .get(room_id)
            .ok_or_else(|| format!("No active timeline for room: {room_id}"))?;

        let item_id = TimelineEventItemId::EventId(parsed_event_id);

        self.runtime.block_on(async {
            timeline
                .redact(&item_id, None)
                .await
                .map_err(|error| format!("Could not redact Matrix event: {error}"))
        })
    }

    /// Upload and send an attachment to a Matrix room.
    ///
    /// The SDK selects the appropriate media event type and handles
    /// encrypted media automatically for encrypted rooms.

    pub fn send_room_attachment(
        &self,
        room_id: &str,
        file_path: &str,
        content_type: &str,
        caption: &str,
        progress_callback: Option<extern "C" fn(*mut c_void, usize, usize)>,
        progress_context: *mut c_void,
    ) -> Result<String, String> {
        const MAX_ATTACHMENT_SIZE: u64 = 256 * 1024 * 1024;

        if file_path.trim().is_empty() {
            return Err("Attachment file path must not be empty".into());
        }

        if content_type.trim().is_empty() {
            return Err("Attachment MIME type must not be empty".into());
        }

        let path = Path::new(file_path);

        let file_name = path
            .file_name()
            .and_then(|name| name.to_str())
            .filter(|name| !name.is_empty())
            .ok_or_else(|| "Could not determine attachment filename".to_string())?
            .to_owned();

        let metadata =
            fs::metadata(path).map_err(|error| format!("Could not inspect attachment: {error}"))?;

        if !metadata.is_file() {
            return Err("Attachment path is not a regular file".into());
        }

        if metadata.len() == 0 {
            return Err("Attachment file is empty".into());
        }

        if metadata.len() > MAX_ATTACHMENT_SIZE {
            return Err("Attachment exceeds the 256 MiB upload limit".into());
        }

        let content_type: mime::Mime = content_type
            .parse()
            .map_err(|error| format!("Invalid attachment MIME type: {error}"))?;

        let data = fs::read(path).map_err(|error| format!("Could not read attachment: {error}"))?;

        if data.is_empty() {
            return Err("Attachment file is empty".into());
        }

        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
            .map_err(|error| format!("Invalid Matrix room ID: {error}"))?;

        let room = client
            .get_room(&parsed_room_id)
            .ok_or_else(|| format!("Matrix room not found: {room_id}"))?;

        let caption = if caption.trim().is_empty() {
            None
        } else {
            Some(TextMessageEventContent::plain(caption.to_owned()))
        };

        let config = matrix_sdk::attachment::AttachmentConfig::new().caption(caption);

        let progress = SharedObservable::new(TransmissionProgress::default());

        let mut subscriber = progress.subscribe();
        let send_progress = progress.clone();

        let send_future = async move {
            room.send_attachment(file_name, &content_type, data, config)
                .with_send_progress_observable(send_progress)
                .await
        };

        let result = self.runtime.block_on(async {
            tokio::pin!(send_future);

            loop {
                tokio::select! {
                    result = &mut send_future => {
                        break result;
                    }

                    update = subscriber.next() => {
                        if let Some(update) = update {
                            if let Some(callback) = progress_callback {
                                callback(
                                    progress_context,
                                    update.current,
                                    update.total,
                                );
                            }
                        }
                    }
                }
            }
        });

        result
            .map(|response| response.event_id.to_string())
            .map_err(|error| format!("Could not upload and send attachment: {error}"))
    }

    /// Upload and send a recorded Matrix voice message.
    ///
    /// This uses AttachmentInfo::Voice so the SDK emits the MSC3245 voice
    /// marker and MSC1767 audio details, while retaining normal encrypted
    /// media upload for encrypted rooms.
    pub fn send_room_voice_message(
        &self,
        room_id: &str,
        file_path: &str,
        duration_ms: u64,
        progress_callback: Option<extern "C" fn(*mut c_void, usize, usize)>,
        progress_context: *mut c_void,
    ) -> Result<String, String> {
        const MAX_VOICE_SIZE: u64 = 64 * 1024 * 1024;
        const MAX_VOICE_DURATION_MS: u64 = 5 * 60 * 1000;

        if file_path.trim().is_empty() {
            return Err("Voice recording path must not be empty".into());
        }
        if duration_ms == 0 || duration_ms > MAX_VOICE_DURATION_MS {
            return Err("Voice recording duration must be between 1 ms and 5 minutes".into());
        }

        let path = Path::new(file_path);
        let metadata = fs::metadata(path)
            .map_err(|error| format!("Could not inspect voice recording: {error}"))?;
        if !metadata.is_file() || metadata.len() <= 44 || metadata.len() > MAX_VOICE_SIZE {
            return Err("Voice recording is empty, invalid, or exceeds the 64 MiB limit".into());
        }

        let data =
            fs::read(path).map_err(|error| format!("Could not read voice recording: {error}"))?;
        let waveform = wav_voice_waveform(&data, 48)
            .ok_or_else(|| "Voice recording is not a supported PCM WAV file".to_string())?;

        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;
        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
            .map_err(|error| format!("Invalid Matrix room ID: {error}"))?;
        let room = client
            .get_room(&parsed_room_id)
            .ok_or_else(|| format!("Matrix room not found: {room_id}"))?;

        let file_size = matrix_sdk::ruma::UInt::try_from(data.len() as u64)
            .map_err(|_| "Voice recording size is outside the Matrix metadata range".to_string())?;
        let config = matrix_sdk::attachment::AttachmentConfig::new().info(
            matrix_sdk::attachment::AttachmentInfo::Voice(matrix_sdk::attachment::BaseAudioInfo {
                duration: Some(Duration::from_millis(duration_ms)),
                size: Some(file_size),
                waveform: Some(waveform),
            }),
        );

        let progress = SharedObservable::new(TransmissionProgress::default());
        let mut subscriber = progress.subscribe();
        let send_progress = progress.clone();

        let content_type: mime::Mime = "audio/wav".parse().expect("static WAV MIME type is valid");
        let send_future = async move {
            room.send_attachment("voice-message.wav".to_owned(), &content_type, data, config)
                .with_send_progress_observable(send_progress)
                .await
        };

        let result = self.runtime.block_on(async {
            tokio::pin!(send_future);
            loop {
                tokio::select! {
                    result = &mut send_future => break result,
                    update = subscriber.next() => {
                        if let Some(update) = update {
                            if let Some(callback) = progress_callback {
                                callback(progress_context, update.current, update.total);
                            }
                        }
                    }
                }
            }
        });

        result
            .map(|response| response.event_id.to_string())
            .map_err(|error| format!("Could not upload and send voice message: {error}"))
    }

    /// Toggle a Matrix reaction on an existing room timeline event.
    ///
    /// Returns true when added and false when removed.

    pub fn toggle_room_reaction(
        &self,
        room_id: &str,
        event_id: &str,
        reaction_key: &str,
    ) -> Result<bool, String> {
        if reaction_key.is_empty() {
            return Err("Reaction key must not be empty".into());
        }

        let parsed_event_id = matrix_sdk::ruma::EventId::parse(event_id)
            .map_err(|error| format!("Invalid Matrix event ID: {error}"))?;

        let timeline = self
            .timelines
            .get(room_id)
            .ok_or_else(|| format!("No active timeline for room: {room_id}"))?;

        let item_id = TimelineEventItemId::EventId(parsed_event_id);

        self.runtime.block_on(async {
            timeline
                .toggle_reaction(&item_id, reaction_key)
                .await
                .map_err(|error| format!("Could not toggle Matrix reaction: {error}"))
        })
    }

    pub fn thumbnail(
        &self,
        source: matrix_sdk::ruma::events::room::MediaSource,
        width: u32,
        height: u32,
    ) -> Result<Vec<u8>, String> {
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        self.runtime.block_on(async {
            let media = MediaManager::new(client);

            media.thumbnail(source, width, height).await
        })
    }

    pub fn image(
        &self,
        source: matrix_sdk::ruma::events::room::MediaSource,
    ) -> Result<Vec<u8>, String> {
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        self.runtime.block_on(async {
            let media = MediaManager::new(client);
            media.image(source).await
        })
    }

    pub fn video(
        &self,
        source: matrix_sdk::ruma::events::room::MediaSource,
    ) -> Result<Vec<u8>, String> {
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        self.runtime.block_on(async {
            let media = MediaManager::new(client);
            media.video(source).await
        })
    }

    pub fn register_push_token(
        &self,
        push_token: &str,
        privacy_level: &str,
        show_caller_name: bool,
    ) -> Result<(), String> {
        if push_token.is_empty() {
            return Err("Ubuntu push token must not be empty".to_string());
        }

        let privacy_level = match privacy_level {
            "sender_room" | "full_message" | "private" => privacy_level,
            _ => "sender_room",
        };

        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        let pusher = PusherInit {
            ids: PusherIds::new(push_token.to_owned(), "astro.madabu_astro".to_owned()),
            app_display_name: "Astro".to_owned(),
            kind: {
                let mut http_data = HttpPusherData::new(
                    "https://astro-push-gateway.devabu.workers.dev/_matrix/push/v1/notify"
                        .to_owned(),
                );

                http_data.data.insert(
                    "privacy_level".to_owned(),
                    serde_json::Value::String(privacy_level.to_owned()),
                );

                PusherKind::Http(http_data)
            },
            lang: "en".to_owned(),
            device_display_name: "Astro on Ubuntu Touch".to_owned(),
            profile_tag: None,
        };

        self.runtime.block_on(async {
            // Remove the previous Astro pusher ID used before the Ubuntu
            // PushClient app ID was aligned with the package hook ID.
            let legacy_ids = PusherIds::new(push_token.to_owned(), "astro.madabu".to_owned());
            if let Err(error) = client.pusher().delete(legacy_ids).await {
                eprintln!(
                    "ASTRO PUSH: legacy pusher cleanup was not needed or failed: {}",
                    error
                );
            }

            client
                .pusher()
                .set(pusher.into(), false)
                .await
                .map_err(|error| format!("Could not register Matrix push pusher: {error}"))?;

            // Register this installation directly with the authenticated call relay.
            // The relay independently resolves the Matrix user/device through /whoami;
            // no caller-supplied Matrix identity is trusted.
            if let Some(access_token) = client.access_token() {
                let relay_body = serde_json::json!({
                    "homeserver": client.homeserver().to_string(),
                    "push_token": push_token,
                    "privacy_level": privacy_level,
                    "show_caller_name": show_caller_name
                })
                .to_string();
                let relay_result = client
                    .http_client()
                    .raw()
                    .post("https://astro-push-gateway.devabu.workers.dev/v1/call/register")
                    .bearer_auth(access_token)
                    .header("Content-Type", "application/json")
                    .body(relay_body)
                    .timeout(std::time::Duration::from_secs(5))
                    .send()
                    .await;
                match relay_result {
                    Ok(response) if response.status().is_success() => {
                        eprintln!("ASTRO PUSH: authenticated call relay device registered");
                    }
                    Ok(response) => {
                        eprintln!(
                            "ASTRO PUSH: call relay registration unavailable (HTTP {})",
                            response.status()
                        );
                    }
                    Err(_) => {
                        eprintln!("ASTRO PUSH: call relay registration request failed");
                    }
                }
            }

            // Matrix does not currently provide a default push rule for
            // MSC4075 call notifications on every homeserver. Install
            // recipient-specific rules so the homeserver forwards ring
            // events to the registered Ubuntu Push gateway.
            let own_user_id = client
                .user_id()
                .ok_or_else(|| "No authenticated Matrix user for call push rules".to_owned())?
                .to_string();
            let notification_settings = client.notification_settings().await;

            for (rule_id, event_type, legacy_format, room_mention) in [
                (
                    "astro_rtc_ring_msc4075_v3",
                    "org.matrix.msc4075.rtc.notification",
                    false,
                    false,
                ),
                (
                    "astro_rtc_ring_stable_v3",
                    "m.rtc.notification",
                    false,
                    false,
                ),
                ("astro_rtc_ring_legacy_v3", "m.call.notify", true, false),
                (
                    "astro_rtc_ring_legacy_unstable_v3",
                    "org.matrix.msc4075.call.notify",
                    true,
                    false,
                ),
                (
                    "astro_rtc_ring_msc4075_room_v3",
                    "org.matrix.msc4075.rtc.notification",
                    false,
                    true,
                ),
                (
                    "astro_rtc_ring_stable_room_v3",
                    "m.rtc.notification",
                    false,
                    true,
                ),
                ("astro_rtc_ring_legacy_room_v3", "m.call.notify", true, true),
                (
                    "astro_rtc_ring_legacy_unstable_room_v3",
                    "org.matrix.msc4075.call.notify",
                    true,
                    true,
                ),
            ] {
                let mut conditions = vec![PushCondition::EventMatch(EventMatchConditionData::new(
                    "type".to_owned(),
                    event_type.to_owned(),
                ))];

                if room_mention {
                    conditions.push(PushCondition::EventPropertyIs(
                        EventPropertyIsConditionData::new(
                            r"content.m\.mentions.room".to_owned(),
                            true.into(),
                        ),
                    ));
                } else {
                    conditions.push(PushCondition::EventPropertyContains(
                        EventPropertyContainsConditionData::new(
                            r"content.m\.mentions.user_ids".to_owned(),
                            own_user_id.clone().into(),
                        ),
                    ));
                }

                if legacy_format {
                    if event_type == "m.call.notify" {
                        conditions.push(PushCondition::EventPropertyIs(
                            EventPropertyIsConditionData::new(
                                "content.application".to_owned(),
                                "m.call".into(),
                            ),
                        ));
                    }
                    conditions.push(PushCondition::EventPropertyIs(
                        EventPropertyIsConditionData::new(
                            "content.notify_type".to_owned(),
                            "ring".into(),
                        ),
                    ));
                }

                let actions = vec![
                    PushAction::Notify,
                    PushAction::SetTweak(Tweak::Sound("ring".to_owned().into())),
                ];

                match notification_settings
                    .is_push_rule_enabled(RuleKind::Override, rule_id)
                    .await
                {
                    Ok(true) => {
                        eprintln!("ASTRO PUSH: {} push rule already enabled", rule_id);
                        continue;
                    }
                    Ok(false) => {
                        match notification_settings
                            .set_push_rule_enabled(RuleKind::Override, rule_id, true)
                            .await
                        {
                            Ok(()) => {
                                eprintln!("ASTRO PUSH: re-enabled {} push rule", rule_id);
                            }
                            Err(error) => {
                                eprintln!(
                                    "ASTRO PUSH: could not re-enable {} push rule: {}",
                                    rule_id, error
                                );
                            }
                        }
                        continue;
                    }
                    Err(_) => {}
                }

                if let Err(error) = notification_settings
                    .create_custom_conditional_push_rule(
                        rule_id.to_owned(),
                        RuleKind::Override,
                        actions,
                        conditions,
                    )
                    .await
                {
                    eprintln!(
                        "ASTRO PUSH: could not install {} push rule: {}",
                        rule_id, error
                    );
                } else {
                    eprintln!("ASTRO PUSH: installed {} push rule", rule_id);
                }
            }
            Ok(())
        })
    }

    pub fn unregister_push_token(&self, push_token: &str) -> Result<(), String> {
        if push_token.is_empty() {
            return Err("Ubuntu push token must not be empty".to_string());
        }

        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        let pusher_ids = PusherIds::new(push_token.to_owned(), "astro.madabu_astro".to_owned());

        self.runtime.block_on(async {
            // Revoke the device-scoped call relay registration before removing
            // the standard Matrix pusher. Relay failure must not block logout
            // or notification disablement; registrations also expire server-side.
            if let Some(access_token) = client.access_token() {
                let relay_body = serde_json::json!({
                    "homeserver": client.homeserver().to_string()
                })
                .to_string();
                let _ = client
                    .http_client()
                    .raw()
                    .delete("https://astro-push-gateway.devabu.workers.dev/v1/call/register")
                    .bearer_auth(access_token)
                    .header("Content-Type", "application/json")
                    .body(relay_body)
                    .timeout(std::time::Duration::from_secs(5))
                    .send()
                    .await;
            }

            client
                .pusher()
                .delete(pusher_ids)
                .await
                .map_err(|error| format!("Could not unregister Matrix push pusher: {error}"))?;

            let legacy_ids = PusherIds::new(push_token.to_owned(), "astro.madabu".to_owned());
            if let Err(error) = client.pusher().delete(legacy_ids).await {
                eprintln!("ASTRO PUSH: legacy pusher cleanup failed: {}", error);
            }

            Ok(())
        })
    }
}
