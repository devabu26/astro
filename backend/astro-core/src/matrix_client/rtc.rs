use super::*;

// WebRTC APM accepts 10 ms frames. Normalize both capture and render audio to
// 48 kHz so Fairphone/Ubuntu Touch devices exposing 44.1 kHz PCM use the same
// processing clock as LiveKit's 48 kHz remote audio.
fn resample_audio_frames(
    pcm: &[i16],
    input_rate: u32,
    output_rate: u32,
    channels: u32,
) -> Result<Vec<i16>, String> {
    if channels == 0
        || channels > 2
        || input_rate < 8000
        || input_rate > 96000
        || input_rate % 100 != 0
        || output_rate < 8000
        || output_rate > 96000
        || output_rate % 100 != 0
    {
        return Err("Unsupported audio-processing PCM format".into());
    }
    let input_frame_samples = (input_rate / 100) as usize * channels as usize;
    let output_frame_samples = (output_rate / 100) as usize * channels as usize;
    if pcm.is_empty() || pcm.len() % input_frame_samples != 0 {
        return Err(format!(
            "Audio-processing input must contain complete 10 ms frames ({} samples per frame)",
            input_frame_samples
        ));
    }
    if input_rate == output_rate {
        return Ok(pcm.to_vec());
    }

    let frame_count = pcm.len() / input_frame_samples;
    let mut output = Vec::with_capacity(frame_count * output_frame_samples);
    let input_per_channel = (input_rate / 100) as usize;
    let output_per_channel = (output_rate / 100) as usize;

    for frame in pcm.chunks_exact(input_frame_samples) {
        for sample_index in 0..output_per_channel {
            let source_position =
                sample_index as f64 * input_per_channel as f64 / output_per_channel as f64;
            let source_index = source_position.floor() as usize;
            let fraction = source_position - source_index as f64;
            let next_index = (source_index + 1).min(input_per_channel - 1);
            for channel in 0..channels as usize {
                let first = frame[source_index * channels as usize + channel] as f64;
                let second = frame[next_index * channels as usize + channel] as f64;
                let value = first + (second - first) * fraction;
                output.push(value.round().clamp(-32768.0, 32767.0) as i16);
            }
        }
    }
    Ok(output)
}

fn combined_aec_delay_ms(render_delay_ms: i32, capture_delay_ms: i32) -> i32 {
    render_delay_ms
        .saturating_add(capture_delay_ms.clamp(0, 500))
        .clamp(0, 500)
}

#[cfg(test)]
mod aec_delay_tests {
    use super::combined_aec_delay_ms;

    #[test]
    fn combines_render_and_capture_delay() {
        assert_eq!(combined_aec_delay_ms(35, 15), 50);
    }

    #[test]
    fn preserves_negative_render_term_until_combined() {
        assert_eq!(combined_aec_delay_ms(-8, 24), 16);
    }

    #[test]
    fn clamps_only_the_final_total() {
        assert_eq!(combined_aec_delay_ms(480, 80), 500);
        assert_eq!(combined_aec_delay_ms(-600, 20), 0);
    }
}

impl MatrixClientManager {
    pub fn decline_rtc_call(
        &self,
        room_id: &str,
        notification_event_id: &str,
    ) -> Result<(), String> {
        let room_id = room_id.trim();
        let notification_event_id = notification_event_id.trim();
        if room_id.is_empty() || notification_event_id.is_empty() {
            return Err("Room ID and call notification event ID are required".into());
        }
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?
            .clone();
        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
            .map_err(|error| format!("Invalid room ID: {error}"))?;
        let parsed_event_id = matrix_sdk::ruma::EventId::parse(notification_event_id)
            .map_err(|error| format!("Invalid call notification event ID: {error}"))?;
        self.runtime.block_on(async move {
            let room = client
                .get_room(&parsed_room_id)
                .ok_or_else(|| "The call's Matrix room is no longer available".to_string())?;
            let content = serde_json::json!({
                "m.relates_to": {
                    "rel_type": "m.reference",
                    "event_id": parsed_event_id.as_str()
                }
            });
            room.send_raw("org.matrix.msc4310.rtc.decline", content)
                .await
                .map_err(|error| format!("Could not decline the MatrixRTC call: {error}"))?;
            Ok(())
        })
    }

    /// Publish Astro's membership-only presence using Element Call compatibility state.

    pub fn join_rtc_room(&mut self, room_id: &str) -> Result<(), String> {
        self.join_rtc_room_internal(room_id, true)
    }

    /// Accept an incoming ring without sending another ring notification.

    pub fn accept_rtc_call(&mut self, room_id: &str) -> Result<(), String> {
        self.join_rtc_room_internal(room_id, false)
    }

    pub(super) fn join_rtc_room_internal(
        &mut self,
        room_id: &str,
        notify_recipients: bool,
    ) -> Result<(), String> {
        let room_id = room_id.trim();
        if room_id.is_empty() {
            return Err("Room ID is empty".into());
        }
        // Reuse an existing membership, but repair any missing transport or
        // E2EE session before reporting a successful join. A previous attempt
        // can publish membership successfully and then fail while creating the
        // media-key exchange; returning here would leave encrypted calls
        // permanently unable to start.
        if self.rtc_local_memberships.contains_key(room_id) {
            let has_e2ee_session = self.rtc_e2ee_sessions.contains_key(room_id);
            let has_transport = self.rtc_livekit_services.contains_key(room_id);
            if has_e2ee_session && has_transport {
                eprintln!(
                    "ASTRO RTC NEGOTIATION: reusing complete membership; room={}, notify_recipients={}",
                    room_id, notify_recipients
                );
                return Ok(());
            }

            let client = self
                .client
                .as_ref()
                .ok_or_else(|| "No active Matrix session".to_string())?
                .clone();
            let lookup_client = client.clone();
            let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
                .map_err(|error| format!("Invalid room ID: {error}"))?;
            let existing_transport = self.rtc_livekit_services.get(room_id).cloned();
            let (room, encrypted, transport) = self.runtime.block_on(async move {
                let room = lookup_client.get_room(&parsed_room_id).ok_or_else(|| {
                    "The existing MatrixRTC membership refers to an unavailable room".to_string()
                })?;
                let encrypted = room
                    .latest_encryption_state()
                    .await
                    .map_err(|error| format!("Could not determine room encryption state: {error}"))?
                    .is_encrypted();
                let transport = match existing_transport {
                    Some(transport) => transport,
                    None => discover_livekit_transport(&lookup_client).await?,
                };
                Ok::<_, String>((room, encrypted, transport))
            })?;
            self.rtc_livekit_services
                .insert(room_id.to_owned(), transport);

            if encrypted && !self.rtc_e2ee_sessions.contains_key(room_id) {
                let session = if let Some((member_id, _)) = self.rtc_modern_memberships.get(room_id)
                {
                    RtcE2eeSession::start(
                        self.runtime.as_ref(),
                        client.clone(),
                        room,
                        member_id.clone(),
                    )?
                } else {
                    let user_id = client.user_id().ok_or_else(|| {
                        "Matrix user ID is unavailable for legacy RTC E2EE".to_string()
                    })?;
                    let device_id = client.device_id().ok_or_else(|| {
                        "Matrix device ID is unavailable for legacy RTC E2EE".to_string()
                    })?;
                    RtcE2eeSession::start_legacy(
                        self.runtime.as_ref(),
                        client.clone(),
                        room,
                        format!("{user_id}:{device_id}"),
                    )?
                };
                eprintln!(
                    "ASTRO RTC NEGOTIATION: repaired missing E2EE session for existing membership; room={}, membership_format={}",
                    room_id,
                    if self.rtc_modern_memberships.contains_key(room_id) { "msc4354_sticky" } else { "legacy_msc3401" }
                );
                self.rtc_e2ee_sessions.insert(room_id.to_owned(), session);
            }

            eprintln!(
                "ASTRO RTC NEGOTIATION: existing membership repaired; room={}, encrypted={}, had_e2ee_session={}, had_transport={}, has_e2ee_session={}, has_transport={}",
                room_id, encrypted, has_e2ee_session, has_transport,
                self.rtc_e2ee_sessions.contains_key(room_id),
                self.rtc_livekit_services.contains_key(room_id)
            );
            return Ok(());
        }

        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?
            .clone();

        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
            .map_err(|error| format!("Invalid room ID: {error}"))?;

        let result = self.runtime.block_on(async move {
            let room = client.joined_rooms().into_iter()
                .find(|room| room.room_id() == &parsed_room_id)
                .ok_or_else(|| "You must be joined to this room before joining its call presence".to_string())?;

            let user_id = client.user_id()
                .ok_or_else(|| "Matrix user ID is unavailable".to_string())?
                .to_string();
            let device_id = client.device_id()
                .ok_or_else(|| "Matrix device ID is unavailable".to_string())?
                .to_string();

            let encrypted = room.latest_encryption_state().await
                .map_err(|error| format!("Could not determine room encryption state: {error}"))?.is_encrypted();

            let livekit_transport = discover_livekit_transport(&client).await?;
            eprintln!(
                "ASTRO RTC NEGOTIATION: discovered transport; modern_sfu_url_present={}, legacy_authorization_url_present={}",
                livekit_transport.sfu_url.is_some(),
                livekit_transport.legacy_service_url.is_some()
            );

            // The active call's membership generation takes precedence over
            // local capability and transport discovery. In particular, older
            // Element Call/Cinny sessions publish MSC3401 room-state members
            // even when the homeserver also advertises the newer m.livekit
            // transport. Selecting MSC4354 solely from local capabilities can
            // connect to the SFU with an incompatible member/key identity.
            let sticky_events_supported = client.supports_sticky_events().await.unwrap_or(false);
            let native_sliding_sync_available =
                !client.available_sliding_sync_versions().await.is_empty();
            let sticky_supported = sticky_events_supported && native_sliding_sync_available;
            let active_legacy_membership = has_active_legacy_membership(&room).await;
            let active_modern_membership = has_active_modern_membership(&room);
            let modern_transport_available = livekit_transport.sfu_url.is_some();
            let legacy_transport_available = livekit_transport.legacy_service_url.is_some();

            if active_modern_membership && (!sticky_supported || !modern_transport_available) {
                return Err("This call already has MSC4354 sticky members, but Astro cannot use the matching modern MatrixRTC transport".into());
            }
            if active_legacy_membership && !active_modern_membership && !legacy_transport_available {
                return Err("This call uses legacy MSC3401 membership, but the homeserver did not advertise the legacy LiveKit authorization service required to join it".into());
            }

            let use_modern_membership = if active_modern_membership {
                true
            } else if active_legacy_membership {
                false
            } else {
                sticky_supported && modern_transport_available
            };
            eprintln!(
                "ASTRO RTC NEGOTIATION: membership decision; active_legacy_membership={}, active_modern_membership={}, sticky_events_supported={}, native_sliding_sync_available={}, modern_sfu_url_present={}, legacy_authorization_url_present={}, selected_membership_format={}, selection_reason={}",
                active_legacy_membership,
                active_modern_membership,
                sticky_events_supported,
                native_sliding_sync_available,
                modern_transport_available,
                legacy_transport_available,
                if use_modern_membership { "msc4354_sticky_m_rtc_member" } else { "legacy_msc3401_room_state" },
                if active_modern_membership { "existing_modern_call_member" }
                    else if active_legacy_membership { "existing_legacy_call_member" }
                    else if use_modern_membership { "new_call_modern_capability" }
                    else { "new_call_legacy_fallback" }
            );

            if use_modern_membership && !sticky_supported {
                return Err("The homeserver advertises the MSC4195 LiveKit transport, but Astro cannot use it without MatrixRTC sticky-event support".into());
            }
            if !use_modern_membership && !legacy_transport_available {
                return Err("The homeserver did not advertise the legacy LiveKit authorization service required for MSC3401 membership".into());
            }

            let mut modern_membership: Option<serde_json::Value> = None;
            let mut member_id: Option<String> = None;

            if use_modern_membership {
                let slot = room.get_state_event(
                    matrix_sdk::ruma::events::StateEventType::from("m.rtc.slot"), "m.call#room"
                ).await.map_err(|error| format!("Could not check the MatrixRTC room-call slot: {error}"))?;
                let slot_content = match slot {
                    Some(matrix_sdk::deserialized_responses::RawAnySyncOrStrippedState::Sync(raw)) =>
                        serde_json::from_str::<serde_json::Value>(raw.json().get()).ok().and_then(|v| v.get("content").cloned()),
                    Some(matrix_sdk::deserialized_responses::RawAnySyncOrStrippedState::Stripped(raw)) =>
                        serde_json::from_str::<serde_json::Value>(raw.json().get()).ok().and_then(|v| v.get("content").cloned()),
                    None => None,
                };
                if let Some(content) = slot_content {
                    let status = content["status"].as_str().unwrap_or("");
                    let application = content["application"]["type"].as_str().unwrap_or("");
                    let encryption_type = content["encryption"]["type"].as_str().unwrap_or("");
                    eprintln!(
                        "ASTRO RTC NEGOTIATION: existing room-call slot; status={}, application={}, encryption_type_present={}, encryption_type_m_per_member={}",
                        status,
                        application,
                        !encryption_type.is_empty(),
                        encryption_type == "m.per_member"
                    );
                    if status != "open" { return Err("The MatrixRTC room-call slot exists but is not open; ask an administrator to open it".into()); }
                    if application != "m.call" { return Err("The MatrixRTC room-call slot has an incompatible application type".into()); }
                    if encrypted && encryption_type != "m.per_member" { return Err("The encrypted room-call slot does not enable m.per_member encryption".into()); }
                    if !encrypted && encryption_type == "m.per_member" { return Err("The room-call slot requires per-member encryption, but this room is not encrypted".into()); }
                } else {
                    let mut content = serde_json::json!({
                        "status": "open", "application": { "type": "m.call" }
                    });
                    if encrypted { content["encryption"] = serde_json::json!({ "type": "m.per_member" }); }
                    room.send_state_event_raw("m.rtc.slot", "m.call#room", content)
                        .await.map_err(|error| format!("Could not create the MatrixRTC room-call slot; Astro may lack permission to send m.rtc.slot state events: {error}"))?;
                    eprintln!("ASTRO RTC: created m.call#room slot");
                }

                let id = rtc_random_member_id()?;
                let (livekit_url, _jwt) = fetch_rtc_livekit_credentials(
                    &client, &room, &livekit_transport, Some(&id)
                ).await?;
                let content = serde_json::json!({
                    "slot_id": "m.call#room",
                    "member": { "id": id, "membership": "join" },
                    "application": { "type": "m.call" },
                    "transports": {
                        "published": [{ "type": "m.livekit", "url": livekit_url }],
                        "can_subscribe": ["m.livekit"]
                    },
                    "sticky_key": id
                });
                room.send_raw("m.rtc.member", content.clone())
                    .with_sticky_duration(Duration::from_secs(60 * 60)).await
                    .map_err(|error| format!("Could not publish modern MatrixRTC membership: {error}"))?;
                member_id = Some(id);
                modern_membership = Some(content);
            } else {
                eprintln!(
                    "ASTRO RTC NEGOTIATION: using legacy membership; reason_sticky_or_native_sync_unavailable={}, reason_no_modern_sfu_url={}, reason_legacy_authorization_also_advertised={}",
                    !sticky_supported,
                    livekit_transport.sfu_url.is_none(),
                    livekit_transport.legacy_service_url.is_some()
                );
            }

            let state_key = rtc_membership_state_key(&room, &user_id, &device_id);

            let mut content = serde_json::json!({
                "application": "m.call",
                "call_id": "",
                "scope": "m.room",
                "device_id": device_id.as_str(),
                "expires": 14_400_000,
                "focus_active": {
                    "type": "livekit",
                    "focus_selection": "oldest_membership"
                }
            });
            // Only advertise the standalone JWT service in legacy state
            // membership. An MSC4195 SFU URL is not a /sfu/get endpoint.
            if let Some(service_url) = livekit_transport.legacy_service_url.as_deref() {
                content["foci_preferred"] = serde_json::json!([{
                    "type": "livekit",
                    "livekit_service_url": service_url
                }]);
            }

            let membership_response = room.send_state_event_raw(
                "org.matrix.msc3401.call.member",
                &state_key,
                content
            ).await
                .map_err(|error| format!("Could not publish MatrixRTC call presence: {error}"))?;

            // The MSC4075 RTC notification targets a modern MatrixRTC slot.
            // Keep the legacy membership event ID as its reference for older
            // notification parsers, but provide slot_id explicitly so current
            // matrix-js-sdk does not try to derive the slot from call_id="".
            let notification_event_id = membership_response.event_id;
            let has_modern_slot = member_id.is_some();
            let recipients = room.human_member_ids(RoomMemberships::JOIN).await
                .map_err(|error| format!("Could not load joined room members for call notification: {error}"))?
                .into_iter()
                .filter(|user_id| user_id != &client.user_id().expect("authenticated Matrix client"))
                .map(|user_id| user_id.to_string())
                .collect::<Vec<_>>();

            let mut outgoing_notification: Option<(String, Vec<String>)> = None;
            if notify_recipients && !recipients.is_empty() {
                let sender_ts = SystemTime::now()
                    .duration_since(UNIX_EPOCH)
                    .unwrap_or_default()
                    .as_millis() as u64;

                if has_modern_slot {
                    // Current Element Call / matrix-js-sdk validates that the
                    // notification's slot exists and is open. Explicit slot_id
                    // is essential: the compatibility MSC3401 membership has
                    // call_id="" and therefore cannot identify m.call#room.
                    let notification_content = serde_json::json!({
                        "slot_id": "m.call#room",
                        "sender_ts": sender_ts,
                        "lifetime": 30_000,
                        "notification_type": "ring",
                        "m.call.intent": "audio",
                        "m.mentions": {
                            "user_ids": recipients
                        },
                        "m.relates_to": {
                            "rel_type": "m.reference",
                            "event_id": notification_event_id
                        }
                    });

                    match room.send_raw(
                        "org.matrix.msc4075.rtc.notification",
                        notification_content
                    ).await {
                        Ok(response) => {
                            outgoing_notification = Some((
                                response.response.event_id.to_string(),
                                recipients.iter().map(ToString::to_string).collect()
                            ));
                            eprintln!(
                                "ASTRO RTC CALL: sent MSC4075 notification for m.call#room {} to {} other room member(s)",
                                response.response.event_id,
                                recipients.len()
                            );

                            // Send a separate authenticated wake-up request. The
                            // relay fetches this exact event and verifies its sender,
                            // membership reference and current joined recipients.
                            if let Some(access_token) = client.access_token() {
                                let relay_body = serde_json::json!({
                                    "homeserver": client.homeserver().to_string(),
                                    "room_id": room.room_id().as_str(),
                                    "event_id": response.response.event_id.as_str(),
                                    "membership_event_id": notification_event_id.as_str()
                                }).to_string();
                                let relay_result = client.http_client().raw()
                                    .post("https://astro-push-gateway.devabu.workers.dev/v1/call/notify")
                                    .bearer_auth(access_token)
                                    .header("Content-Type", "application/json")
                                    .body(relay_body)
                                    .timeout(Duration::from_secs(5))
                                    .send()
                                    .await;
                                match relay_result {
                                    Ok(relay_response) if relay_response.status().is_success() => {
                                        eprintln!("ASTRO RTC CALL: authenticated call relay accepted ring event");
                                    }
                                    Ok(relay_response) => {
                                        eprintln!("ASTRO RTC CALL: authenticated call relay declined request (HTTP {})", relay_response.status());
                                    }
                                    Err(_) => {
                                        eprintln!("ASTRO RTC CALL: authenticated call relay request failed");
                                    }
                                }
                            }
                        },
                        Err(error) => eprintln!(
                            "ASTRO RTC CALL: failed to send MSC4075 incoming-call notification: {error}"
                        ),
                    }
                } else {
                    eprintln!(
                        "ASTRO RTC CALL: skipping MSC4075 slot notification because this call uses legacy-only membership"
                    );
                }

                // The deprecated MSC4075 compatibility event has its own
                // namespaced event type. Its call_id identifies the room-wide
                // session (the room ID), not an empty call ID.
                let legacy_content = serde_json::json!({
                    "application": "m.call",
                    "m.mentions": {
                        "user_ids": recipients
                    },
                    "notify_type": "ring",
                    "call_id": room.room_id().as_str()
                });

                // Cinny Web and other matrix-js-sdk clients may still listen
                // for the stable legacy event name. Publish that compatibility
                // alias as well as the MSC4075 namespaced event above.
                match room.send_raw("m.call.notify", legacy_content.clone()).await {
                    Ok(response) => eprintln!(
                        "ASTRO RTC CALL: sent stable legacy call.notify {} to {} other room member(s)",
                        response.response.event_id,
                        recipients.len()
                    ),
                    Err(error) => eprintln!(
                        "ASTRO RTC CALL: failed to send stable legacy call.notify: {error}"
                    ),
                }

                match room.send_raw(
                    "org.matrix.msc4075.call.notify",
                    legacy_content
                ).await {
                    Ok(response) => eprintln!(
                        "ASTRO RTC CALL: sent deprecated MSC4075 call.notify {} to {} other room member(s)",
                        response.response.event_id,
                        recipients.len()
                    ),
                    Err(error) => eprintln!(
                        "ASTRO RTC CALL: failed to send deprecated MSC4075 call.notify: {error}"
                    ),
                }
            } else {
                eprintln!("ASTRO RTC CALL: no other joined room members to notify");
            }

            Ok::<(String, Option<String>, Option<serde_json::Value>, bool, Option<(String, Vec<String>)>, RtcLiveKitTransport), String>((state_key, member_id, modern_membership, encrypted, outgoing_notification, livekit_transport))
        });

        let (
            state_key,
            member_id,
            modern_membership,
            encrypted,
            outgoing_notification,
            livekit_transport,
        ) = result?;
        self.rtc_local_memberships
            .insert(room_id.to_owned(), state_key.clone());
        if let Some(notification) = outgoing_notification {
            self.rtc_outgoing_call_notifications
                .insert(room_id.to_owned(), notification);
        }
        if let (Some(member_id), Some(modern_membership)) = (member_id, modern_membership) {
            self.rtc_modern_memberships.insert(
                room_id.to_owned(),
                (member_id.clone(), modern_membership.clone()),
            );
            if let Ok(mut renewals) = self.rtc_modern_renewals.lock() {
                renewals.insert(room_id.to_owned(), modern_membership);
            }
        }
        self.rtc_livekit_services
            .insert(room_id.to_owned(), livekit_transport);

        if encrypted {
            let client = self
                .client
                .as_ref()
                .ok_or_else(|| "No active Matrix session".to_string())?
                .clone();
            let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
                .map_err(|error| format!("Invalid room ID for MatrixRTC E2EE: {error}"))?;
            let room = self.runtime.block_on(async {
                client.get_room(&parsed_room_id).ok_or_else(|| {
                    "Matrix room disappeared before E2EE key exchange could start".to_string()
                })
            })?;

            let session = if let Some((member_id, _)) = self.rtc_modern_memberships.get(room_id) {
                RtcE2eeSession::start(self.runtime.as_ref(), client, room, member_id.clone())?
            } else {
                // Legacy MatrixRTC identifies the LiveKit participant as
                // `$user_id:$device_id` unless a custom membershipID is set.
                // Astro does not set a custom membershipID in its state event.
                let user_id = client.user_id().ok_or_else(|| {
                    "Matrix user ID is unavailable for legacy RTC E2EE".to_string()
                })?;
                let device_id = client.device_id().ok_or_else(|| {
                    "Matrix device ID is unavailable for legacy RTC E2EE".to_string()
                })?;
                let legacy_member_id = format!("{user_id}:{device_id}");
                RtcE2eeSession::start_legacy(self.runtime.as_ref(), client, room, legacy_member_id)?
            };
            let key_identity = session.local_livekit_identity().to_owned();
            self.rtc_e2ee_sessions.insert(room_id.to_owned(), session);
            eprintln!(
                "ASTRO RTC E2EE NEGOTIATION: key exchange started; room={}, membership_format={}, local_livekit_identity={}",
                room_id,
                if self.rtc_modern_memberships.contains_key(room_id) { "msc4354_sticky" } else { "legacy_msc3401" },
                key_identity
            );
        }

        if let Ok(mut renewals) = self.rtc_renewals.lock() {
            renewals.insert(room_id.to_owned(), state_key);
        }

        Ok(())
    }

    /// Obtain LiveKit credentials for an active MatrixRTC membership.
    ///
    /// Uses the MSC4195 homeserver endpoint for modern transports and the
    /// standalone /sfu/get service for legacy transports.

    pub(super) fn rtc_livekit_credentials_json(&mut self, room_id: &str) -> Result<String, String> {
        let room_id = room_id.trim();
        if room_id.is_empty() {
            return Err("Room ID is empty".into());
        }

        if !self.rtc_local_memberships.contains_key(room_id) {
            return Err("Astro has no active MatrixRTC membership in this room".into());
        }

        let transport = self
            .rtc_livekit_services
            .get(room_id)
            .cloned()
            .ok_or_else(|| "No LiveKit transport was selected for this room".to_string())?;
        let member_id = self
            .rtc_modern_memberships
            .get(room_id)
            .map(|(member_id, _)| member_id.clone());

        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?
            .clone();

        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
            .map_err(|error| format!("Invalid room ID: {error}"))?;

        self.runtime.block_on(async move {
            let room = client
                .joined_rooms()
                .into_iter()
                .find(|room| room.room_id() == &parsed_room_id)
                .ok_or_else(|| "You are no longer joined to this room".to_string())?;
            let (livekit_url, jwt) =
                fetch_rtc_livekit_credentials(&client, &room, &transport, member_id.as_deref())
                    .await?;
            Ok(serde_json::json!({ "url": livekit_url, "jwt": jwt }).to_string())
        })
    }

    /// Connect to LiveKit and publish Astro's microphone.
    ///
    /// The session is owned by MatrixClientManager, not by a QML page.

    pub fn start_rtc_audio(
        &mut self,
        room_id: &str,
        sample_rate: u32,
        channels: u32,
        echo_cancellation_enabled: bool,
        noise_suppression_enabled: bool,
        high_pass_filter_enabled: bool,
        automatic_microphone_gain_enabled: bool,
    ) -> Result<(), String> {
        let room_id = room_id.trim().to_owned();

        if sample_rate < 8000 || sample_rate > 96000 || sample_rate % 100 != 0 {
            return Err(
                "Microphone sample rate must be between 8 kHz and 96 kHz in 10 ms increments"
                    .into(),
            );
        }
        if channels == 0 || channels > 2 {
            return Err("Microphone input must be mono or stereo".into());
        }

        if room_id.is_empty() {
            return Err("Room ID is empty".into());
        }

        if self.rtc_livekit_audio_sessions.contains_key(&room_id) {
            return Err("An audio call is already active in this room".into());
        }

        eprintln!(
            "ASTRO RTC NEGOTIATION: starting LiveKit; room={}, has_membership={}, has_modern_membership={}, has_transport={}, has_e2ee_session={}",
            room_id,
            self.rtc_local_memberships.contains_key(&room_id),
            self.rtc_modern_memberships.contains_key(&room_id),
            self.rtc_livekit_services.contains_key(&room_id),
            self.rtc_e2ee_sessions.contains_key(&room_id)
        );
        if !self.rtc_e2ee_sessions.contains_key(&room_id) {
            let client = self
                .client
                .as_ref()
                .ok_or_else(|| "No active Matrix session".to_string())?
                .clone();
            let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id.as_str())
                .map_err(|error| format!("Invalid room ID: {error}"))?;
            let encrypted = self.runtime.block_on(async {
                let room = client.get_room(&parsed_room_id).ok_or_else(|| {
                    "Matrix room is unavailable while checking call encryption".to_string()
                })?;
                room.latest_encryption_state()
                    .await
                    .map(|state| state.is_encrypted())
                    .map_err(|error| format!("Could not determine room encryption state: {error}"))
            })?;
            if encrypted {
                return Err("This Matrix room is encrypted, but Astro has no active MatrixRTC key exchange; refusing to connect without LiveKit E2EE".into());
            }
        }

        // If this Matrix room is encrypted, wait for the MatrixRTC key grace
        // period and refuse to connect without a usable local key. This prevents
        // accidentally publishing media into an encrypted call without E2EE.
        let e2ee_material = if let Some(e2ee_session) = self.rtc_e2ee_sessions.get(&room_id) {
            let local_identity = e2ee_session.local_livekit_identity().to_owned();
            let runtime = Arc::clone(&self.runtime);
            let keys = runtime.block_on(async {
                // Membership changes can rotate the local MatrixRTC key while
                // an incoming call is being accepted. Each successful key
                // distribution restarts the protocol's five-second activation
                // grace, so an eight-second connection deadline is too short
                // when the first membership snapshot is still settling.
                let activation_wait_started = std::time::Instant::now();
                for _ in 0..200 {
                    let snapshot = e2ee_session.livekit_key_snapshot();
                    if let Some((_, index, _)) = snapshot.iter()
                        .find(|(identity, _, _)| identity == &local_identity)
                    {
                        eprintln!(
                            "ASTRO RTC E2EE: local media key index {} became active after {} ms",
                            index,
                            activation_wait_started.elapsed().as_millis()
                        );
                        return Ok(snapshot);
                    }
                    tokio::time::sleep(Duration::from_millis(100)).await;
                }
                let snapshot = e2ee_session.livekit_key_snapshot();
                eprintln!(
                    "ASTRO RTC E2EE: local media key activation timed out after {} ms; active_key_count={}, expected_local_identity_present={}",
                    activation_wait_started.elapsed().as_millis(),
                    snapshot.len(),
                    snapshot.iter().any(|(identity, _, _)| identity == &local_identity)
                );
                Err("MatrixRTC local media key did not become active within 20 seconds; refusing an unencrypted LiveKit connection".to_string())
            })?;
            eprintln!(
                "ASTRO RTC E2EE NEGOTIATION: active key snapshot; local_identity={}, keys={}",
                local_identity,
                keys.iter()
                    .map(|(identity, index, _)| format!("{identity}#{index}"))
                    .collect::<Vec<_>>()
                    .join(",")
            );
            Some((local_identity, keys))
        } else {
            eprintln!("ASTRO RTC E2EE NEGOTIATION: no media E2EE session; room encryption check determines whether connection is refused");
            None
        };

        let mut e2ee_key_provider = None;
        let mut e2ee_installed_keys = HashMap::new();
        let mut expected_local_e2ee_identity: Option<String> = None;
        if let Some((local_identity, keys)) = e2ee_material {
            expected_local_e2ee_identity = Some(local_identity.clone());
            let mut key_options = KeyProviderOptions::default();
            key_options.key_ring_size = 256;
            key_options.key_derivation_algorithm = KeyDerivationAlgorithm::HKDF;
            // MSC4195 requires a 128-bit derived AES key. LiveKit's AES-GCM
            // frame cryptor uses 128-bit keys with this HKDF provider.
            let provider = KeyProvider::new(key_options);
            let mut keys = keys;
            // KeyProvider::set_key updates its default send index. Install
            // remote keys first and the local sender key last.
            keys.sort_by_key(|(identity, _, _)| identity == &local_identity);

            for (identity, index, key) in keys {
                eprintln!(
                    "ASTRO RTC E2EE: installing key for LiveKit participant {}; index={}",
                    identity, index
                );
                let participant_identity = ParticipantIdentity::from(identity.clone());
                if !provider.set_key(&participant_identity, i32::from(index), key.clone()) {
                    return Err(format!(
                        "LiveKit rejected MatrixRTC key index {index} for participant {identity}"
                    ));
                }
                e2ee_installed_keys.insert((identity, index), key);
            }

            if !e2ee_installed_keys
                .keys()
                .any(|(identity, _)| identity == &local_identity)
            {
                return Err("No active local MatrixRTC key is installed in LiveKit".into());
            }
            eprintln!(
                "ASTRO RTC E2EE: configured LiveKit HKDF key provider with {} participant key(s)",
                e2ee_installed_keys.len()
            );
            e2ee_key_provider = Some(provider);
        }

        // Retrieve credentials internally. The JWT never reaches QML.
        let credentials_json = self.rtc_livekit_credentials_json(&room_id)?;

        let credentials: serde_json::Value = serde_json::from_str(&credentials_json)
            .map_err(|error| format!("Invalid LiveKit credentials: {error}"))?;

        let livekit_url = credentials
            .get("url")
            .and_then(serde_json::Value::as_str)
            .filter(|value| !value.is_empty())
            .ok_or_else(|| "LiveKit credentials contain no URL".to_string())?
            .to_owned();

        let jwt = credentials
            .get("jwt")
            .and_then(serde_json::Value::as_str)
            .filter(|value| !value.is_empty())
            .ok_or_else(|| "LiveKit credentials contain no JWT".to_string())?
            .to_owned();

        // LiveKit and Matrix SDK can enable different rustls crypto backends.
        // When both aws-lc-rs and ring are linked, rustls cannot infer a default
        // provider and panics during the first TLS connection. Astro pins
        // aws-lc-rs in Cargo.toml, so install that provider before LiveKit connects.
        let _ = rustls::crypto::aws_lc_rs::default_provider().install_default();

        let platform_audio = PlatformAudio::new()
            .map_err(|error| format!("Could not initialise platform audio: {error}"))?;
        let audio_processing = AudioProcessingModule::new(
            echo_cancellation_enabled,
            automatic_microphone_gain_enabled,
            high_pass_filter_enabled,
            noise_suppression_enabled,
        );
        eprintln!(
            "ASTRO RTC AUDIO PROCESSING: AEC={}, NS={}, high-pass={}, AGC={}",
            echo_cancellation_enabled,
            noise_suppression_enabled,
            high_pass_filter_enabled,
            automatic_microphone_gain_enabled
        );

        let runtime = Arc::clone(&self.runtime);
        let (microphone_source, microphone) = {
            let _runtime_guard = runtime.enter();
            let source =
                NativeAudioSource::new(AudioSourceOptions::default(), sample_rate, channels, 100);
            let track = LocalAudioTrack::create_audio_track(
                "microphone",
                RtcAudioSource::Native(source.clone()),
            );
            (source, track)
        };
        let microphone_samples_per_channel = sample_rate / 100;
        let (microphone_sender, mut microphone_receiver) =
            tokio::sync::mpsc::channel::<Vec<i16>>(10);
        let microphone_source_for_task = microphone_source.clone();
        runtime.spawn(async move {
            while let Some(samples) = microphone_receiver.recv().await {
                let frame = AudioFrame {
                    data: std::borrow::Cow::Owned(samples),
                    sample_rate,
                    num_channels: channels,
                    samples_per_channel: microphone_samples_per_channel,
                };
                if let Err(error) = microphone_source_for_task.capture_frame(&frame).await {
                    eprintln!("ASTRO_MICROPHONE: LiveKit frame submission failed: {error}");
                }
            }
        });

        let audio_session = runtime.block_on(async move {
            let mut room_options = RoomOptions::default();
            if let Some(provider) = e2ee_key_provider.clone() {
                room_options.encryption = Some(E2eeOptions {
                    encryption_type: EncryptionType::Gcm,
                    key_provider: provider,
                });
            }

            let (room, events) = LiveKitRoom::connect(
                &livekit_url,
                &jwt,
                room_options,
            )
            .await
            .map_err(|error| format!("Could not connect to LiveKit: {error}"))?;

            if let Some(expected_identity) = expected_local_e2ee_identity.as_deref() {
                let actual_identity = room.local_participant().identity().to_string();
                if actual_identity != expected_identity {
                    let _ = room.close().await;
                    return Err(format!(
                        "LiveKit assigned participant identity '{actual_identity}', but MatrixRTC requires '{expected_identity}' for E2EE"
                    ));
                }
            }

            let publish_options = TrackPublishOptions {
                source: TrackSource::Microphone,
                ..Default::default()
            };

            if let Err(error) = room
                .local_participant()
                .publish_track(
                    LocalTrack::Audio(microphone.clone()),
                    publish_options,
                )
                .await
            {
                let _ = room.close().await;
                return Err(format!("Could not publish microphone: {error}"));
            }

            Ok::<LiveKitAudioSession, String>(LiveKitAudioSession {
                room,
                events,
                _platform_audio: platform_audio,
                audio_processing,
                echo_cancellation_enabled,
                render_delay_ms: 0,
                aec_delay_diagnostics_last_report: Instant::now(),
                aec_forward_frames_processed: 0,
                microphone_frames_dropped: 0,
                microphone_queue_diagnostics_last_report: Instant::now(),
                microphone,
                microphone_sender,
                microphone_samples_per_channel,
                microphone_sample_rate: sample_rate,
                microphone_channels: channels,
                muted: false,
                local_audio_level: 0.0,
                local_speaking: false,
                video_source: None,
                video_track: None,
                screen_share_source: None,
                screen_share_track: None,
                screen_share_audio_source: None,
                screen_share_audio_track: None,
                screen_share_audio_sender: None,
                screen_share_frames_submitted: 0,
                screen_share_frames_accepted: 0,
                screen_share_frames_rejected: 0,
                screen_share_stats_last_report: Instant::now(),
                e2ee_key_provider,
                e2ee_installed_keys,
            })
        })?;

        self.rtc_livekit_audio_sessions
            .insert(room_id, audio_session);

        Ok(())
    }

    /// Replace the active call's APM configuration. Rebuilding the processor
    /// resets its adaptive echo model, which then relearns from the next
    /// speaker-reference and microphone frames.
    pub fn set_rtc_audio_processing_options(
        &mut self,
        room_id: &str,
        echo_cancellation_enabled: bool,
        noise_suppression_enabled: bool,
        high_pass_filter_enabled: bool,
        automatic_microphone_gain_enabled: bool,
    ) -> Result<(), String> {
        let room_id = room_id.trim();
        let session = self
            .rtc_livekit_audio_sessions
            .get_mut(room_id)
            .ok_or_else(|| "No active LiveKit call in this room".to_string())?;
        session.audio_processing = AudioProcessingModule::new(
            echo_cancellation_enabled,
            automatic_microphone_gain_enabled,
            high_pass_filter_enabled,
            noise_suppression_enabled,
        );
        session.echo_cancellation_enabled = echo_cancellation_enabled;
        session.render_delay_ms = 0;
        session.aec_delay_diagnostics_last_report = Instant::now();
        session.aec_forward_frames_processed = 0;
        eprintln!(
            "ASTRO RTC AUDIO PROCESSING: updated active call; room={}, AEC={}, NS={}, high-pass={}, AGC={}",
            room_id,
            echo_cancellation_enabled,
            noise_suppression_enabled,
            high_pass_filter_enabled,
            automatic_microphone_gain_enabled
        );
        Ok(())
    }

    // ASTRO_RTC_VIDEO_STAGE1
    /// Publish a camera video track into an existing LiveKit audio session.
    /// Camera frames are supplied separately by the native video capture path.

    pub fn start_rtc_video(
        &mut self,
        room_id: &str,
        width: u32,
        height: u32,
    ) -> Result<(), String> {
        let room_id = room_id.trim();

        if room_id.is_empty() {
            return Err("Room ID is empty".into());
        }

        if width < 2 || height < 2 || width % 2 != 0 || height % 2 != 0 {
            return Err("Camera dimensions must be positive even numbers".into());
        }

        let runtime = Arc::clone(&self.runtime);
        let session = self
            .rtc_livekit_audio_sessions
            .get_mut(room_id)
            .ok_or_else(|| "No active LiveKit call in this room".to_string())?;

        if session.video_track.is_some() {
            return Err("Camera video is already active in this room".into());
        }

        let (source, track) = {
            let _runtime_guard = runtime.enter();

            let source = NativeVideoSource::new(VideoResolution { width, height }, false);

            let track = LocalVideoTrack::create_video_track(
                "camera",
                RtcVideoSource::Native(source.clone()),
            );

            (source, track)
        };

        let options = TrackPublishOptions {
            source: TrackSource::Camera,
            ..Default::default()
        };

        runtime.block_on(async {
            session
                .room
                .local_participant()
                .publish_track(LocalTrack::Video(track.clone()), options)
                .await
                .map_err(|error| format!("Could not publish LiveKit camera track: {error}"))
        })?;

        session.video_source = Some(source);
        session.video_track = Some(track);

        Ok(())
    }

    pub fn start_rtc_screenshare(
        &mut self,
        room_id: &str,
        width: u32,
        height: u32,
        include_device_audio: bool,
    ) -> Result<(), String> {
        let room_id = room_id.trim();

        if room_id.is_empty() {
            return Err("Room ID is empty".into());
        }

        if width < 2 || height < 2 || width % 2 != 0 || height % 2 != 0 {
            return Err("Screen-share dimensions must be positive even numbers".into());
        }

        let runtime = Arc::clone(&self.runtime);
        let session = self
            .rtc_livekit_audio_sessions
            .get_mut(room_id)
            .ok_or_else(|| "No active LiveKit call in this room".to_string())?;

        if session.screen_share_track.is_some() {
            return Err("Screen sharing is already active in this room".into());
        }

        let (source, track) = {
            let _runtime_guard = runtime.enter();

            let source = NativeVideoSource::new(VideoResolution { width, height }, true);

            let track = LocalVideoTrack::create_video_track(
                "screen_share",
                RtcVideoSource::Native(source.clone()),
            );

            (source, track)
        };

        let options = TrackPublishOptions {
            source: TrackSource::Screenshare,
            ..Default::default()
        };

        runtime.block_on(async {
            session
                .room
                .local_participant()
                .publish_track(LocalTrack::Video(track.clone()), options)
                .await
                .map_err(|error| format!("Could not publish LiveKit screen-share track: {error}"))
        })?;

        session.screen_share_source = Some(source);
        session.screen_share_track = Some(track.clone());

        if include_device_audio {
            let (audio_source, audio_track) = {
                let _runtime_guard = runtime.enter();
                let source = NativeAudioSource::new(AudioSourceOptions::default(), 48_000, 2, 100);
                let track = LocalAudioTrack::create_audio_track(
                    "screen_share_audio",
                    RtcAudioSource::Native(source.clone()),
                );
                (source, track)
            };

            let audio_options = TrackPublishOptions {
                source: TrackSource::ScreenshareAudio,
                ..Default::default()
            };

            if let Err(error) = runtime.block_on(async {
                session
                    .room
                    .local_participant()
                    .publish_track(LocalTrack::Audio(audio_track.clone()), audio_options)
                    .await
                    .map_err(|error| {
                        format!("Could not publish LiveKit screen-share audio track: {error}")
                    })
            }) {
                let video_sid = LocalTrack::Video(track.clone()).sid();
                let _ = runtime.block_on(async {
                    session
                        .room
                        .local_participant()
                        .unpublish_track(&video_sid)
                        .await
                });
                session.screen_share_source = None;
                session.screen_share_track = None;
                return Err(error);
            }

            // Keep LiveKit's async audio submission off the Qt capture thread.
            // A small bounded queue limits latency and drops stale samples rather
            // than allowing audio backpressure to stall screen capture.
            let (audio_sender, mut audio_receiver) = tokio::sync::mpsc::channel::<Vec<i16>>(20);
            let audio_source_for_task = audio_source.clone();
            runtime.spawn(async move {
                while let Some(samples) = audio_receiver.recv().await {
                    let frame = AudioFrame {
                        data: std::borrow::Cow::Owned(samples),
                        sample_rate: 48_000,
                        num_channels: 2,
                        samples_per_channel: 480,
                    };
                    if let Err(error) = audio_source_for_task.capture_frame(&frame).await {
                        eprintln!("ASTRO_SCREEN_SHARE_AUDIO: LiveKit submission failed: {error}");
                    }
                }
            });

            session.screen_share_audio_source = Some(audio_source);
            session.screen_share_audio_track = Some(audio_track);
            session.screen_share_audio_sender = Some(audio_sender);
        }

        Ok(())
    }

    // ASTRO_RTC_VIDEO_STAGE2
    /// Submit one tightly packed I420 frame to the active camera source.
    ///
    /// Layout: Y plane, followed by U plane, followed by V plane.
    /// Width and height must be even.

    pub fn push_rtc_video_frame(
        &mut self,
        room_id: &str,
        width: u32,
        height: u32,
        bytes: &[u8],
    ) -> Result<(), String> {
        let room_id = room_id.trim();

        if room_id.is_empty() {
            return Err("Room ID is empty".into());
        }

        let runtime = Arc::clone(&self.runtime);

        let frame_pixel_count = u64::from(width) * u64::from(height);
        if width < 2
            || height < 2
            || width > 1920
            || height > 1920
            || frame_pixel_count > 1920_u64 * 1920_u64
            || width % 2 != 0
            || height % 2 != 0
        {
            return Err("Video frame dimensions must be even, no larger than 1920 pixels per side, and within a 1920x1920 pixel budget".into());
        }

        let y_size = (width as usize)
            .checked_mul(height as usize)
            .ok_or_else(|| "Video frame dimensions overflow".to_string())?;
        let chroma_size = y_size / 4;
        let expected_size = y_size
            .checked_add(
                chroma_size
                    .checked_mul(2)
                    .ok_or_else(|| "Video frame size overflow".to_string())?,
            )
            .ok_or_else(|| "Video frame size overflow".to_string())?;

        if bytes.len() != expected_size {
            return Err(format!(
                "Invalid I420 frame size: expected {expected_size} bytes, received {}",
                bytes.len()
            ));
        }

        let session = self
            .rtc_livekit_audio_sessions
            .get(room_id)
            .ok_or_else(|| "No active LiveKit call in this room".to_string())?;

        let source = session
            .video_source
            .as_ref()
            .ok_or_else(|| "Camera video is not active in this room".to_string())?;

        let mut buffer = I420Buffer::new(width, height);
        let (plane_y, plane_u, plane_v) = buffer.data_mut();

        if plane_y.len() < y_size || plane_u.len() < chroma_size || plane_v.len() < chroma_size {
            return Err("LiveKit allocated an unexpectedly small I420 buffer".into());
        }

        plane_y[..y_size].copy_from_slice(&bytes[..y_size]);
        plane_u[..chroma_size].copy_from_slice(&bytes[y_size..y_size + chroma_size]);
        plane_v[..chroma_size].copy_from_slice(&bytes[y_size + chroma_size..expected_size]);

        let frame = VideoFrame::new(VideoRotation::VideoRotation0, buffer);

        let source_resolution = source.video_resolution();
        if source_resolution.width != width || source_resolution.height != height {
            return Err(format!(
                "Camera frame size {}x{} does not match LiveKit source size {}x{}",
                width, height, source_resolution.width, source_resolution.height
            ));
        }

        let captured = {
            let _runtime_guard = runtime.enter();
            source.capture_frame(&frame)
        };

        // Like the screen-share source below, LiveKit may return false
        // when its video adapter drops a frame during frame-rate or
        // resolution adaptation. This is not a malformed I420 buffer:
        // dimensions, packed plane sizes and source resolution were
        // validated above. A dropped frame must not be surfaced as a
        // camera-capture failure.
        let _frame_forwarded = captured;

        Ok(())
    }

    pub fn push_rtc_screenshare_i420_buffer(
        &mut self,
        room_id: &str,
        buffer: I420Buffer,
    ) -> Result<(), String> {
        let room_id = room_id.trim();
        if room_id.is_empty() {
            return Err("Room ID is empty".into());
        }

        let runtime = Arc::clone(&self.runtime);
        let width = buffer.width();
        let height = buffer.height();
        if width < 2
            || height < 2
            || width > 1920
            || height > 1920
            || width % 2 != 0
            || height % 2 != 0
            || (width as u64)
                .checked_mul(height as u64)
                .is_none_or(|pixels| pixels > 2_073_600)
        {
            return Err("Screen-share frame dimensions must be even, no larger than 1920 pixels per side, and within a 1080p pixel budget".into());
        }

        let session = self
            .rtc_livekit_audio_sessions
            .get_mut(room_id)
            .ok_or_else(|| "No active LiveKit call in this room".to_string())?;
        let source = session
            .screen_share_source
            .as_ref()
            .ok_or_else(|| "Screen-share video is not active in this room".to_string())?;

        let source_resolution = source.video_resolution();
        if source_resolution.width != width || source_resolution.height != height {
            return Err(format!(
                "Screen-share frame size {}x{} does not match LiveKit source size {}x{}",
                width, height, source_resolution.width, source_resolution.height
            ));
        }

        // The I420 allocation is transferred from the C++ capture stage.
        // capture_frame may retain it asynchronously, so never recycle or
        // mutate this buffer after handing it to LiveKit.
        let frame = VideoFrame::new(VideoRotation::VideoRotation0, buffer);
        let captured = {
            let _runtime_guard = runtime.enter();
            source.capture_frame(&frame)
        };

        session.screen_share_frames_submitted =
            session.screen_share_frames_submitted.saturating_add(1);
        if captured {
            session.screen_share_frames_accepted =
                session.screen_share_frames_accepted.saturating_add(1);
        } else {
            session.screen_share_frames_rejected =
                session.screen_share_frames_rejected.saturating_add(1);
        }

        if session.screen_share_stats_last_report.elapsed() >= Duration::from_secs(5) {
            session.screen_share_stats_last_report = Instant::now();
            eprintln!(
                "ASTRO_SCREEN_SHARE_RTC: submitted={} accepted={} rejected={} stats=disabled",
                session.screen_share_frames_submitted,
                session.screen_share_frames_accepted,
                session.screen_share_frames_rejected
            );
        }

        Ok(())
    }

    /// Unpublish the camera track without stopping the microphone.

    pub fn stop_rtc_video(&mut self, room_id: &str) -> Result<(), String> {
        let room_id = room_id.trim();

        if room_id.is_empty() {
            return Err("Room ID is empty".into());
        }

        let runtime = Arc::clone(&self.runtime);
        let session = self
            .rtc_livekit_audio_sessions
            .get_mut(room_id)
            .ok_or_else(|| "No active LiveKit call in this room".to_string())?;

        let Some(track) = session.video_track.as_ref() else {
            return Ok(());
        };

        let track_sid = LocalTrack::Video(track.clone()).sid();

        runtime.block_on(async {
            session
                .room
                .local_participant()
                .unpublish_track(&track_sid)
                .await
                .map_err(|error| format!("Could not unpublish LiveKit camera track: {error}"))
        })?;

        session.video_track = None;
        session.video_source = None;

        Ok(())
    }

    pub fn push_rtc_microphone_audio_frame(
        &mut self,
        room_id: &str,
        pcm: &[i16],
        capture_delay_ms: i32,
    ) -> Result<(), String> {
        let room_id = room_id.trim();
        if room_id.is_empty() {
            return Err("Room ID is empty".into());
        }
        let session = self
            .rtc_livekit_audio_sessions
            .get_mut(room_id)
            .ok_or_else(|| "No active LiveKit call in this room".to_string())?;
        if session.muted {
            return Ok(());
        }
        let expected =
            session.microphone_samples_per_channel as usize * session.microphone_channels as usize;
        if pcm.len() != expected {
            return Err(format!(
                "Invalid microphone frame: expected {expected} samples, received {}",
                pcm.len()
            ));
        }

        let processing_started = std::time::Instant::now();
        let mut processing_frame = resample_audio_frames(
            pcm,
            session.microphone_sample_rate,
            48_000,
            session.microphone_channels,
        )?;
        let mut aec_delay_diagnostics = None;
        if session.echo_cancellation_enabled {
            // Include time spent normalising the frame, then set the combined
            // render/capture delay immediately before ProcessStream. WebRTC
            // requires this on the forward path, not when reverse audio is
            // submitted.
            let capture_processing_ms = processing_started.elapsed().as_millis().min(500) as i32;
            let effective_capture_delay_ms = capture_delay_ms
                .clamp(0, 500)
                .saturating_add(capture_processing_ms)
                .clamp(0, 500);
            let render_delay_ms = session.render_delay_ms;
            let total_delay_ms = combined_aec_delay_ms(render_delay_ms, effective_capture_delay_ms);
            session.audio_processing
                .set_stream_delay_ms(total_delay_ms)
                .map_err(|error| format!(
                    "Could not set WebRTC echo-cancellation delay (render={} ms, capture={} ms, total={} ms): {error}",
                    render_delay_ms, effective_capture_delay_ms, total_delay_ms
                ))?;
            aec_delay_diagnostics =
                Some((render_delay_ms, effective_capture_delay_ms, total_delay_ms));
        }
        session
            .audio_processing
            .process_stream(
                &mut processing_frame,
                48_000,
                session.microphone_channels as i32,
            )
            .map_err(|error| format!("WebRTC microphone processing failed: {error}"))?;

        if let Some((render_delay_ms, capture_delay_ms, total_delay_ms)) = aec_delay_diagnostics {
            session.aec_forward_frames_processed += 1;
            if session
                .aec_delay_diagnostics_last_report
                .elapsed()
                .as_secs()
                >= 5
            {
                eprintln!(
                    "ASTRO RTC AEC: APM delay applied; room={}, forward_frames={}, render_ms={}, capture_ms={}, total_ms={}",
                    room_id,
                    session.aec_forward_frames_processed,
                    render_delay_ms,
                    capture_delay_ms,
                    total_delay_ms
                );
                session.aec_forward_frames_processed = 0;
                session.aec_delay_diagnostics_last_report = Instant::now();
            }
        }
        let processed_pcm = resample_audio_frames(
            &processing_frame,
            48_000,
            session.microphone_sample_rate,
            session.microphone_channels,
        )?;

        match session.microphone_sender.try_send(processed_pcm) {
            Ok(()) => Ok(()),
            Err(tokio::sync::mpsc::error::TrySendError::Full(_)) => {
                // Keep the capture callback non-blocking, but do not hide
                // sustained back-pressure that can make the outgoing audio
                // appear intermittent even when APM itself is healthy.
                session.microphone_frames_dropped += 1;
                if session
                    .microphone_queue_diagnostics_last_report
                    .elapsed()
                    .as_secs()
                    >= 5
                {
                    eprintln!(
                        "ASTRO_MICROPHONE: LiveKit sender queue full; dropped_frames={} room={}",
                        session.microphone_frames_dropped, room_id
                    );
                    session.microphone_frames_dropped = 0;
                    session.microphone_queue_diagnostics_last_report = Instant::now();
                }
                Ok(())
            }
            Err(tokio::sync::mpsc::error::TrySendError::Closed(_)) => {
                Err("LiveKit microphone sender has stopped".into())
            }
        }
    }

    /// Feed the exact PCM prepared for speaker playback into APM's reverse
    /// stream. This is the far-end reference used by acoustic echo cancellation.
    pub fn push_rtc_remote_audio_reference_frame(
        &mut self,
        room_id: &str,
        pcm: &[i16],
        sample_rate: u32,
        channels: u32,
        render_delay_ms: i32,
    ) -> Result<(), String> {
        let room_id = room_id.trim();
        if room_id.is_empty() {
            return Err("Room ID is empty".into());
        }
        let session = self
            .rtc_livekit_audio_sessions
            .get_mut(room_id)
            .ok_or_else(|| "No active LiveKit call in this room".to_string())?;
        if !session.echo_cancellation_enabled {
            return Ok(());
        }
        let mut reference_frame = resample_audio_frames(pcm, sample_rate, 48_000, channels)?;
        session.render_delay_ms = render_delay_ms.clamp(-500, 500);
        session
            .audio_processing
            .process_reverse_stream(&mut reference_frame, 48_000, channels as i32)
            .map_err(|error| format!("WebRTC speaker-reference processing failed: {error}"))?;
        Ok(())
    }

    pub fn push_rtc_screenshare_audio_frame(
        &mut self,
        room_id: &str,
        pcm: &[i16],
    ) -> Result<(), String> {
        let room_id = room_id.trim();
        if room_id.is_empty() {
            return Err("Room ID is empty".into());
        }
        if pcm.len() != 960 {
            return Err(format!(
                "Invalid screen-share audio frame: expected 960 samples, received {}",
                pcm.len()
            ));
        }

        let session = self
            .rtc_livekit_audio_sessions
            .get(room_id)
            .ok_or_else(|| "No active LiveKit call in this room".to_string())?;
        let sender = session
            .screen_share_audio_sender
            .as_ref()
            .ok_or_else(|| "Screen-share audio is not active in this room".to_string())?;

        // Never wait for LiveKit on the Qt audio callback. If the bounded
        // queue is full, discard this 10 ms frame to keep capture responsive.
        match sender.try_send(pcm.to_vec()) {
            Ok(()) => Ok(()),
            Err(tokio::sync::mpsc::error::TrySendError::Full(_)) => Ok(()),
            Err(tokio::sync::mpsc::error::TrySendError::Closed(_)) => {
                Err("Screen-share audio sender has stopped".into())
            }
        }
    }

    /// Begin unpublishing screen-share tracks without blocking the Qt worker.
    /// Returns true while LiveKit teardown is running on the existing Tokio runtime.

    pub fn stop_rtc_screenshare(&mut self, room_id: &str) -> Result<bool, String> {
        let room_id = room_id.trim();

        if room_id.is_empty() {
            return Err("Room ID is empty".into());
        }

        if self.rtc_pending_screenshare_stops.contains_key(room_id) {
            return Ok(true);
        }

        let session = self
            .rtc_livekit_audio_sessions
            .get_mut(room_id)
            .ok_or_else(|| "No active LiveKit call in this room".to_string())?;

        let video_track = session.screen_share_track.clone();
        let audio_track = session.screen_share_audio_track.clone();
        if video_track.is_none() && audio_track.is_none() {
            session.screen_share_audio_sender = None;
            session.screen_share_source = None;
            session.screen_share_track = None;
            session.screen_share_audio_source = None;
            session.screen_share_audio_track = None;
            return Ok(false);
        }

        let participant = session.room.local_participant();
        session.screen_share_audio_sender = None;
        session.screen_share_track = None;
        session.screen_share_source = None;
        session.screen_share_audio_track = None;
        session.screen_share_audio_source = None;

        let completion = Arc::new(Mutex::new(None));
        let task_completion = Arc::clone(&completion);
        self.runtime.spawn(async move {
            // LiveKit signalling can stall during shutdown on a weak or
            // disconnected mobile network. Bound the whole unpublish phase so
            // the Qt Stop action always receives a completion instead of
            // remaining pending forever.
            let unpublish = async {
                let mut failures = Vec::new();

                if let Some(track) = video_track {
                    let track_sid = LocalTrack::Video(track).sid();
                    if let Err(error) = participant.unpublish_track(&track_sid).await {
                        failures.push(format!(
                            "Could not unpublish LiveKit screen share track: {error}"
                        ));
                    }
                }

                if let Some(track) = audio_track {
                    let track_sid = LocalTrack::Audio(track).sid();
                    if let Err(error) = participant.unpublish_track(&track_sid).await {
                        failures.push(format!(
                            "Could not unpublish LiveKit screen-share audio track: {error}"
                        ));
                    }
                }

                if failures.is_empty() {
                    Ok(())
                } else {
                    Err(failures.join("; "))
                }
            };

            let result = match tokio::time::timeout(Duration::from_secs(12), unpublish).await {
                Ok(result) => result,
                Err(_) => Err(
                    "Timed out after 12 seconds while unpublishing the LiveKit screen share".into(),
                ),
            };

            *task_completion.lock().unwrap() = Some(result);
        });

        self.rtc_pending_screenshare_stops
            .insert(room_id.to_owned(), completion);

        Ok(true)
    }

    /// Poll an asynchronous screen-share teardown. None means it is still running.

    pub fn poll_rtc_screenshare_stop(
        &mut self,
        room_id: &str,
    ) -> Result<Option<Result<(), String>>, String> {
        let completion = self
            .rtc_pending_screenshare_stops
            .get(room_id)
            .cloned()
            .ok_or_else(|| "No pending screen-share teardown for this room".to_string())?;

        let result = completion.lock().unwrap().take();
        if result.is_some() {
            self.rtc_pending_screenshare_stops.remove(room_id);
        }

        Ok(result)
    }

    /// Disconnect the LiveKit audio session for a room.

    pub fn stop_rtc_audio(&mut self, room_id: &str) -> Result<(), String> {
        let room_id = room_id.trim();

        if room_id.is_empty() {
            return Err("Room ID is empty".into());
        }

        let runtime = Arc::clone(&self.runtime);

        {
            let Some(session) = self.rtc_livekit_audio_sessions.get(room_id) else {
                return Ok(());
            };

            runtime.block_on(async {
                session
                    .room
                    .close()
                    .await
                    .map_err(|error| format!("Could not close LiveKit room: {error}"))
            })?;
        }

        self.rtc_livekit_audio_sessions.remove(room_id);

        let room_prefix = format!("{room_id}\u{1f}");
        let task_keys: Vec<String> = self
            .rtc_remote_video_tasks
            .keys()
            .chain(self.rtc_remote_audio_tasks.keys())
            .filter(|key| key.starts_with(&room_prefix))
            .cloned()
            .collect::<HashSet<_>>()
            .into_iter()
            .collect();
        for key in task_keys {
            if let Some(task) = self.rtc_remote_video_tasks.remove(&key) {
                task.abort();
            }
            if let Some(task) = self.rtc_remote_audio_tasks.remove(&key) {
                task.abort();
            }
        }
        if let Ok(mut frames) = self.rtc_remote_video_frames.lock() {
            frames.retain(|frame| !frame.key.starts_with(&room_prefix));
        }
        if let Ok(mut frames) = self.rtc_remote_audio_frames.lock() {
            frames.retain(|frame| !frame.key.starts_with(&room_prefix));
        }

        Ok(())
    }

    /// Set the microphone mute state for a room's LiveKit session.

    pub fn set_rtc_audio_muted(&mut self, room_id: &str, muted: bool) -> Result<(), String> {
        let room_id = room_id.trim();

        if room_id.is_empty() {
            return Err("Room ID is empty".into());
        }

        let runtime = Arc::clone(&self.runtime);

        let session = self
            .rtc_livekit_audio_sessions
            .get_mut(room_id)
            .ok_or_else(|| "No active audio call in this room".to_string())?;

        if session.muted == muted {
            return Ok(());
        }

        {
            let _runtime_guard = runtime.enter();

            if muted {
                session.microphone.mute();
            } else {
                session.microphone.unmute();
            }
        }

        session.muted = muted;
        if muted {
            session.local_audio_level = 0.0;
            session.local_speaking = false;
        }
        Ok(())
    }

    /// Drain queued LiveKit events for the active audio sessions.
    ///
    /// This is intended to be called by StorageWorker's existing polling timer.

    pub fn poll_rtc_audio_events_json(&mut self) -> String {
        let mut updates = Vec::new();
        let runtime = Arc::clone(&self.runtime);
        let frame_queue = Arc::clone(&self.rtc_remote_video_frames);
        let audio_frame_queue = Arc::clone(&self.rtc_remote_audio_frames);
        let mut tasks_to_add = Vec::new();
        let mut audio_tasks_to_add = Vec::new();
        let mut cancelled_keys = HashSet::new();
        let mut cancelled_prefixes = HashSet::new();

        // Feed MatrixRTC rotations and newly received participant keys into
        // the already-connected LiveKit frame-cryptor key providers.
        let e2ee_snapshots: HashMap<String, Vec<(String, u8, Vec<u8>)>> = self
            .rtc_e2ee_sessions
            .iter()
            .map(|(room_id, e2ee)| (room_id.clone(), e2ee.livekit_key_snapshot()))
            .collect();

        for (room_id, session) in self.rtc_livekit_audio_sessions.iter_mut() {
            // Report the local microphone's LiveKit audio level alongside the
            // normal room events. This reuses the existing 100 ms RTC poll and
            // keeps the QML speaking indicator tied to actual microphone input.
            updates.push(serde_json::json!({
                "room_id": room_id,
                "type": "local_audio_level",
                "audio_level": if session.muted { 0.0 } else { session.local_audio_level },
                "speaking": !session.muted && session.local_speaking,
                "muted": session.muted
            }));

            if let (Some(provider), Some(keys)) = (
                session.e2ee_key_provider.as_ref(),
                e2ee_snapshots.get(room_id),
            ) {
                let local_identity = session.room.local_participant().identity().to_string();
                let mut local_key = None;
                let mut remote_key_attempted = false;

                // Remote keys may be installed at any time, but always restore
                // the local key index last because LiveKit tracks one latest
                // sending index on the KeyProvider.
                for (identity, index, key) in keys {
                    if identity == &local_identity {
                        local_key = Some((*index, key.clone()));
                        continue;
                    }

                    let cache_key = (identity.clone(), *index);
                    if session.e2ee_installed_keys.get(&cache_key) == Some(key) {
                        continue;
                    }

                    let participant_identity = ParticipantIdentity::from(identity.clone());
                    remote_key_attempted = true;
                    if provider.set_key(&participant_identity, i32::from(*index), key.clone()) {
                        session.e2ee_installed_keys.insert(cache_key, key.clone());
                        eprintln!(
                            "ASTRO RTC E2EE NEGOTIATION: provider accepted remote key; room={}, identity={}, index={}",
                            room_id, identity, index
                        );
                    } else {
                        eprintln!(
                            "ASTRO RTC E2EE NEGOTIATION: provider rejected remote key; room={}, identity={}, index={}",
                            room_id, identity, index
                        );
                    }
                }

                let mut active_local_key_index = None;
                if let Some((index, key)) = local_key {
                    let cache_key = (local_identity.clone(), index);
                    let local_key_changed =
                        session.e2ee_installed_keys.get(&cache_key) != Some(&key);
                    if remote_key_attempted || local_key_changed {
                        let participant_identity =
                            ParticipantIdentity::from(local_identity.clone());
                        if provider.set_key(&participant_identity, i32::from(index), key.clone()) {
                            session
                                .e2ee_installed_keys
                                .insert(cache_key.clone(), key.clone());
                        } else {
                            eprintln!(
                                "ASTRO RTC E2EE: LiveKit rejected local sender key index {}",
                                index
                            );
                        }
                    }

                    // livekit-rust-sdk 0.9.7 stores a newly supplied local key
                    // in the provider, but does not advance existing sender
                    // FrameCryptors to that key index. Element Call's JS SDK
                    // does advance its sender cryptors when a key is set.
                    // Keep every local audio/video sender on the same index
                    // that MatrixRTC has distributed, including tracks
                    // published after a rotation.
                    if session.e2ee_installed_keys.get(&cache_key) == Some(&key) {
                        active_local_key_index = Some(index);
                    }
                }

                if let Some(index) = active_local_key_index {
                    let expected_index = i32::from(index);
                    for ((identity, track_sid), cryptor) in
                        session.room.e2ee_manager().frame_cryptors()
                    {
                        if identity.to_string() != local_identity {
                            continue;
                        }

                        let current_index = cryptor.key_index();
                        if current_index != expected_index {
                            cryptor.set_key_index(expected_index);
                            eprintln!(
                                "ASTRO RTC E2EE: synchronized local LiveKit frame cryptor index; room={}, track={}, previous_index={}, key_index={}",
                                room_id, track_sid, current_index, expected_index
                            );
                        }
                    }
                }
            }
            // Bound work per room so a large event burst cannot monopolise the worker.
            for _ in 0..256 {
                let event = match session.events.try_recv() {
                    Ok(event) => event,
                    Err(_) => break,
                };

                let update = match event {
                    RoomEvent::ParticipantConnected(participant) => {
                        let participant_identity = participant.identity().to_string();
                        eprintln!("ASTRO_RTC_JOIN_DIAG: Rust ParticipantConnected begin; room={}, identity={}, sid={}", room_id, participant_identity, participant.sid());
                        let matching_installed_keys = session
                            .e2ee_installed_keys
                            .keys()
                            .filter(|(identity, _)| identity == &participant_identity)
                            .map(|(_, index)| index.to_string())
                            .collect::<Vec<_>>();
                        eprintln!(
                            "ASTRO RTC E2EE NEGOTIATION: remote participant connected; room={}, identity={}, installed_key_indexes={}",
                            room_id,
                            participant_identity,
                            if matching_installed_keys.is_empty() { "<none>".to_owned() } else { matching_installed_keys.join(",") }
                        );
                        tracing::info!(
                            room_id = %room_id,
                            participant = %participant.identity(),
                            participant_sid = %participant.sid(),
                            name = %participant.name(),
                            "LiveKit remote participant connected"
                        );
                        let event = serde_json::json!({
                            "room_id": room_id,
                            "type": "participant_connected",
                            "identity": participant.identity().to_string(),
                            "name": participant.name(),
                            "metadata": participant.metadata(),
                            "speaking": participant.is_speaking(),
                            "audio_level": participant.audio_level()
                        });
                        eprintln!("ASTRO_RTC_JOIN_DIAG: Rust ParticipantConnected event serialized; room={}, identity={}", room_id, participant_identity);
                        Some(event)
                    }
                    RoomEvent::ParticipantActive(participant) => {
                        tracing::info!(
                            room_id = %room_id,
                            participant = %participant.identity(),
                            participant_sid = %participant.sid(),
                            "LiveKit remote participant became active"
                        );
                        Some(serde_json::json!({
                            "room_id": room_id,
                            "type": "participant_active",
                            "identity": participant.identity().to_string(),
                            "name": participant.name(),
                            "metadata": participant.metadata(),
                            "speaking": participant.is_speaking(),
                            "audio_level": participant.audio_level()
                        }))
                    }
                    RoomEvent::ParticipantDisconnected(participant) => {
                        let prefix = format!("{room_id}\u{1f}{}\u{1f}", participant.identity());
                        cancelled_prefixes.insert(prefix);
                        tracing::info!(
                            room_id = %room_id,
                            participant = %participant.identity(),
                            participant_sid = %participant.sid(),
                            "LiveKit participant disconnected"
                        );
                        Some(serde_json::json!({
                            "room_id": room_id,
                            "type": "participant_disconnected",
                            "identity": participant.identity().to_string(),
                            "name": participant.name()
                        }))
                    }
                    RoomEvent::Connected {
                        participants_with_tracks,
                    } => {
                        let participant_count = participants_with_tracks.len();
                        let track_count: usize = participants_with_tracks
                            .iter()
                            .map(|(_, publications)| publications.len())
                            .sum();
                        tracing::info!(
                            room_id = %room_id,
                            participants = participant_count,
                            published_tracks = track_count,
                            "LiveKit room connected with existing remote publications"
                        );
                        for (participant, publications) in &participants_with_tracks {
                            tracing::info!(
                                room_id = %room_id,
                                participant = %participant.identity(),
                                participant_sid = %participant.sid(),
                                "LiveKit remote participant was already present when Astro connected"
                            );
                            for publication in publications {
                                tracing::info!(
                                    room_id = %room_id,
                                    participant = %participant.identity(),
                                    participant_sid = %participant.sid(),
                                    track_sid = %publication.sid(),
                                    track_kind = ?publication.kind(),
                                    track_source = ?publication.source(),
                                    muted = publication.is_muted(),
                                    subscribed = publication.is_subscribed(),
                                    "LiveKit existing remote track publication"
                                );
                            }
                        }
                        // ParticipantConnected is not guaranteed to be delivered
                        // for peers that were already in the room when this client
                        // finished connecting. Surface the existing participant to
                        // QML as an answer event as well, otherwise outgoing
                        // ringback can continue until the no-answer timer fires.
                        participants_with_tracks.first().map(|(participant, _)| {
                            serde_json::json!({
                                "room_id": room_id,
                                "type": "participant_connected",
                                "identity": participant.identity().to_string(),
                                "name": participant.name(),
                                "metadata": participant.metadata(),
                                "speaking": participant.is_speaking(),
                                "audio_level": participant.audio_level()
                            })
                        })
                    }
                    // LiveKit's active-speaker list includes the local participant.
                    // Use this event as the authoritative local speaking transition
                    // instead of relying only on a periodically sampled participant
                    // snapshot, which can remain stale between server updates.
                    RoomEvent::ActiveSpeakersChanged { speakers } => {
                        let local_identity =
                            session.room.local_participant().identity().to_string();
                        let local_speaker = speakers
                            .iter()
                            .find(|speaker| speaker.identity().to_string() == local_identity);
                        let audio_level = local_speaker
                            .map(|speaker| speaker.audio_level().clamp(0.0, 1.0))
                            .unwrap_or(0.0);
                        let speaking = !session.muted && local_speaker.is_some();

                        // This event is the authoritative speaking transition.
                        // Retain it until LiveKit reports the next transition;
                        // the 100 ms poll must not replace it with stale state.
                        session.local_audio_level = if session.muted { 0.0 } else { audio_level };
                        session.local_speaking = speaking;

                        Some(serde_json::json!({
                            "room_id": room_id,
                            "type": "local_audio_level",
                            "audio_level": audio_level,
                            "speaking": speaking,
                            "muted": session.muted
                        }))
                    }
                    RoomEvent::E2eeStateChanged { participant, state } => {
                        let state_name = format!("{state:?}");
                        tracing::warn!(
                            room_id = %room_id,
                            participant = %participant.identity(),
                            state = %state_name,
                            "LiveKit frame-cryptor E2EE state changed"
                        );
                        Some(serde_json::json!({
                            "room_id": room_id,
                            "type": "e2ee_state_changed",
                            "identity": participant.identity().to_string(),
                            "encryption_state": state_name
                        }))
                    }
                    RoomEvent::TrackPublished {
                        participant,
                        publication,
                    } => {
                        tracing::info!(
                            room_id = %room_id,
                            participant = %participant.identity(),
                            participant_sid = %participant.sid(),
                            track_sid = %publication.sid(),
                            track_kind = ?publication.kind(),
                            track_source = ?publication.source(),
                            muted = publication.is_muted(),
                            subscribed = publication.is_subscribed(),
                            "LiveKit remote track published"
                        );
                        if publication.source() == TrackSource::Microphone {
                            Some(serde_json::json!({
                                "room_id": room_id,
                                "type": "microphone_state_changed",
                                "identity": participant.identity().to_string(),
                                "microphone_available": true,
                                "microphone_muted": publication.is_muted()
                            }))
                        } else {
                            None
                        }
                    }
                    RoomEvent::TrackUnpublished {
                        participant,
                        publication,
                    } => {
                        if publication.source() == TrackSource::Microphone {
                            Some(serde_json::json!({
                                "room_id": room_id,
                                "type": "microphone_state_changed",
                                "identity": participant.identity().to_string(),
                                "microphone_available": false,
                                "microphone_muted": true
                            }))
                        } else {
                            None
                        }
                    }
                    RoomEvent::TrackMuted {
                        participant,
                        publication,
                    } => {
                        if publication.source() == TrackSource::Microphone {
                            Some(serde_json::json!({
                                "room_id": room_id,
                                "type": "microphone_state_changed",
                                "identity": participant.identity().to_string(),
                                "microphone_available": true,
                                "microphone_muted": true
                            }))
                        } else if publication.source() == TrackSource::Camera {
                            // Muting a camera does not necessarily unsubscribe its
                            // track. Tell the UI to discard the last decoded frame so
                            // the participant avatar becomes visible immediately.
                            Some(serde_json::json!({
                                "room_id": room_id,
                                "type": "camera_muted",
                                "identity": participant.identity().to_string()
                            }))
                        } else {
                            None
                        }
                    }
                    RoomEvent::TrackUnmuted {
                        participant,
                        publication,
                    } => {
                        if publication.source() == TrackSource::Microphone {
                            Some(serde_json::json!({
                                "room_id": room_id,
                                "type": "microphone_state_changed",
                                "identity": participant.identity().to_string(),
                                "microphone_available": true,
                                "microphone_muted": false
                            }))
                        } else {
                            None
                        }
                    }
                    RoomEvent::TrackSubscriptionFailed {
                        participant,
                        track_sid,
                        error,
                    } => {
                        tracing::error!(
                            room_id = %room_id,
                            participant = %participant.identity(),
                            participant_sid = %participant.sid(),
                            track_sid = %track_sid,
                            error = ?error,
                            "LiveKit remote track subscription failed"
                        );
                        Some(serde_json::json!({
                            "room_id": room_id,
                            "type": "track_subscription_failed",
                            "identity": participant.identity().to_string(),
                            "track_sid": track_sid.to_string(),
                            "error": format!("{error:?}")
                        }))
                    }
                    RoomEvent::TrackSubscribed {
                        participant, track, ..
                    } => {
                        tracing::info!(
                            room_id = %room_id,
                            participant = %participant.identity(),
                            participant_sid = %participant.sid(),
                            track_sid = %track.sid(),
                            track_kind = ?track.kind(),
                            track_source = ?track.source(),
                            muted = track.is_muted(),
                            "LiveKit remote track subscription succeeded"
                        );
                        if let RemoteTrack::Audio(audio_track) = &track {
                            let identity = participant.identity().to_string();
                            let track_sid = audio_track.sid().to_string();
                            let key = format!("{room_id}\u{1f}{identity}\u{1f}{track_sid}");
                            tracing::info!(
                                room_id = %room_id,
                                participant = %identity,
                                track_sid = %track_sid,
                                source = ?audio_track.source(),
                                muted = audio_track.is_muted(),
                                "LiveKit remote audio track subscribed"
                            );
                            let task_key = key.clone();
                            let task_room_id = room_id.clone();
                            let task_identity = identity.clone();
                            eprintln!("ASTRO_RTC_JOIN_DIAG: before NativeAudioStream::new; room={}, identity={}, track={}", room_id, identity, track_sid);
                            let mut stream =
                                NativeAudioStream::new(audio_track.rtc_track(), 48_000, 2);
                            eprintln!("ASTRO_RTC_JOIN_DIAG: after NativeAudioStream::new; room={}, identity={}, track={}", room_id, identity, track_sid);
                            let task_audio_queue = Arc::clone(&audio_frame_queue);
                            let task = runtime.spawn(async move {
                                let mut logged_first_frame = false;
                                while let Some(frame) = stream.next().await {
                                    if frame.data.is_empty()
                                        || frame.num_channels == 0
                                        || frame.sample_rate == 0
                                    {
                                        continue;
                                    }
                                    let mut pcm = Vec::with_capacity(frame.data.len() * 2);
                                    for sample in frame.data.iter() {
                                        pcm.extend_from_slice(&sample.to_le_bytes());
                                    }
                                    if !logged_first_frame {
                                        tracing::info!(
                                            room_id = %task_room_id,
                                            participant = %task_identity,
                                            sample_rate = frame.sample_rate,
                                            channels = frame.num_channels,
                                            samples = frame.samples_per_channel,
                                            "First decoded LiveKit remote audio frame received"
                                        );
                                        logged_first_frame = true;
                                    }
                                    if let Ok(mut frames) = task_audio_queue.lock() {
                                        if frames.len() >= RTC_AUDIO_FRAME_QUEUE_LIMIT {
                                            frames.pop_front();
                                        }
                                        frames.push_back(RtcRemoteAudioFrame {
                                            key: task_key.clone(),
                                            room_id: task_room_id.clone(),
                                            identity: task_identity.clone(),
                                            sample_rate: frame.sample_rate,
                                            channels: frame.num_channels,
                                            data: pcm,
                                        });
                                    }
                                }
                                tracing::info!(
                                    room_id = %task_room_id,
                                    participant = %task_identity,
                                    "LiveKit remote audio stream ended"
                                );
                            });
                            eprintln!("ASTRO_RTC_JOIN_DIAG: remote audio stream task spawned; room={}, identity={}, track={}", room_id, identity, track_sid);
                            audio_tasks_to_add.push((key, task.abort_handle()));
                        }
                        if let RemoteTrack::Video(video_track) = track {
                            let track_source = match video_track.source() {
                                TrackSource::Camera => Some("camera"),
                                TrackSource::Screenshare => Some("screenshare"),
                                _ => None,
                            };
                            if let Some(track_source) = track_source {
                                let identity = participant.identity().to_string();
                                let track_sid = video_track.sid().to_string();
                                tracing::info!(
                                    room_id = %room_id,
                                    participant = %identity,
                                    track_sid = %track_sid,
                                    source = track_source,
                                    "LiveKit remote video track subscribed"
                                );
                                let key = format!("{room_id}\u{1f}{identity}\u{1f}{track_sid}");
                                let task_key = key.clone();
                                let task_room_id = room_id.clone();
                                let task_identity = identity.clone();
                                let task_source = track_source.to_string();
                                eprintln!("ASTRO_RTC_JOIN_DIAG: before NativeVideoStream::new; room={}, identity={}, track={}, source={}", room_id, identity, track_sid, track_source);
                                let mut stream = NativeVideoStream::new(video_track.rtc_track());
                                eprintln!("ASTRO_RTC_JOIN_DIAG: after NativeVideoStream::new; room={}, identity={}, track={}, source={}", room_id, identity, track_sid, track_source);
                                let task_frame_queue = Arc::clone(&frame_queue);
                                let task = runtime.spawn(async move {
                                    let mut logged_first_frame = false;
                                    let mut logged_pack_failure = false;
                                    while let Some(frame) = stream.next().await {
                                        let width = frame.buffer.width();
                                        let height = frame.buffer.height();
                                        let data = match pack_remote_video_frame(frame.buffer.as_ref()) {
                                            Some(data) => data,
                                            None => {
                                                if !logged_pack_failure {
                                                    tracing::warn!(
                                                        room_id = %task_room_id,
                                                        participant = %task_identity,
                                                        width,
                                                        height,
                                                        "Could not pack decoded LiveKit remote video frame as I420"
                                                    );
                                                    logged_pack_failure = true;
                                                }
                                                continue;
                                            }
                                        };

                                        if !logged_first_frame {
                                            tracing::info!(
                                                room_id = %task_room_id,
                                                participant = %task_identity,
                                                width,
                                                height,
                                                "First decoded LiveKit camera frame received"
                                            );
                                            logged_first_frame = true;
                                        }

                                        let next_frame = RtcRemoteVideoFrame {
                                            key: task_key.clone(),
                                            room_id: task_room_id.clone(),
                                            identity: task_identity.clone(),
                                            source: task_source.clone(),
                                            width,
                                            height,
                                            data,
                                        };

                                        if let Ok(mut frames) = task_frame_queue.lock() {
                                            if let Some(existing) = frames.iter_mut()
                                                .find(|queued| queued.key == task_key)
                                            {
                                                *existing = next_frame;
                                            } else {
                                                if frames.len() >= RTC_VIDEO_FRAME_QUEUE_LIMIT {
                                                    frames.pop_front();
                                                }
                                                frames.push_back(next_frame);
                                            }
                                        }
                                    }
                                });
                                eprintln!("ASTRO_RTC_JOIN_DIAG: remote video stream task spawned; room={}, identity={}, track={}, source={}", room_id, identity, track_sid, track_source);
                                tasks_to_add.push((key, task.abort_handle()));
                            }
                        }

                        Some(serde_json::json!({
                            "room_id": room_id,
                            "type": "track_subscribed",
                            "identity": participant.identity().to_string(),
                            "name": participant.name()
                        }))
                    }
                    RoomEvent::TrackUnsubscribed {
                        participant, track, ..
                    } => {
                        let is_audio = matches!(&track, RemoteTrack::Audio(_));
                        let track_source = match &track {
                            RemoteTrack::Video(video_track) => match video_track.source() {
                                TrackSource::Camera => Some("camera"),
                                TrackSource::Screenshare => Some("screenshare"),
                                _ => None,
                            },
                            _ => None,
                        };
                        let is_camera = track_source == Some("camera");
                        let is_screenshare = track_source == Some("screenshare");
                        let key = match &track {
                            RemoteTrack::Audio(audio_track) => Some(format!(
                                "{room_id}\u{1f}{}\u{1f}{}",
                                participant.identity(),
                                audio_track.sid()
                            )),
                            RemoteTrack::Video(video_track) => Some(format!(
                                "{room_id}\u{1f}{}\u{1f}{}",
                                participant.identity(),
                                video_track.sid()
                            )),
                        };
                        if let Some(key) = key {
                            cancelled_keys.insert(key);
                        }
                        Some(serde_json::json!({
                            "room_id": room_id,
                            "type": "track_unsubscribed",
                            "is_camera": is_camera,
                            "is_screenshare": is_screenshare,
                            "is_audio": is_audio,
                            "identity": participant.identity().to_string(),
                            "name": participant.name()
                        }))
                    }
                    RoomEvent::ConnectionStateChanged(state) => Some(serde_json::json!({
                        "room_id": room_id,
                        "type": "connection_state_changed",
                        "state": format!("{state:?}")
                    })),
                    RoomEvent::Reconnecting => Some(serde_json::json!({
                        "room_id": room_id,
                        "type": "reconnecting"
                    })),
                    RoomEvent::Reconnected => Some(serde_json::json!({
                        "room_id": room_id,
                        "type": "reconnected"
                    })),
                    RoomEvent::Disconnected { reason } => {
                        cancelled_prefixes.insert(format!("{room_id}\u{1f}"));
                        Some(serde_json::json!({
                            "room_id": room_id,
                            "type": "disconnected",
                            "reason": format!("{reason:?}")
                        }))
                    }
                    _ => None,
                };

                if let Some(update) = update {
                    updates.push(update);
                }
            }
        }

        // Capture diagnostic counts before consuming the task vectors below.
        let diagnostic_video_task_count = tasks_to_add.len();
        let diagnostic_audio_task_count = audio_tasks_to_add.len();

        for (key, task) in tasks_to_add {
            if let Some(previous) = self.rtc_remote_video_tasks.insert(key, task) {
                previous.abort();
            }
        }
        for (key, task) in audio_tasks_to_add {
            if let Some(previous) = self.rtc_remote_audio_tasks.insert(key, task) {
                previous.abort();
            }
        }

        if !cancelled_keys.is_empty() || !cancelled_prefixes.is_empty() {
            let task_keys: Vec<String> = self
                .rtc_remote_video_tasks
                .keys()
                .chain(self.rtc_remote_audio_tasks.keys())
                .filter(|key| {
                    cancelled_keys.contains(*key)
                        || cancelled_prefixes
                            .iter()
                            .any(|prefix| key.starts_with(prefix))
                })
                .cloned()
                .collect::<HashSet<_>>()
                .into_iter()
                .collect();

            for key in &task_keys {
                if let Some(task) = self.rtc_remote_video_tasks.remove(key) {
                    task.abort();
                }
                if let Some(task) = self.rtc_remote_audio_tasks.remove(key) {
                    task.abort();
                }
            }

            if let Ok(mut frames) = self.rtc_remote_audio_frames.lock() {
                frames.retain(|frame| {
                    !cancelled_keys.contains(&frame.key)
                        && !cancelled_prefixes
                            .iter()
                            .any(|prefix| frame.key.starts_with(prefix))
                });
            }

            if let Ok(mut frames) = self.rtc_remote_video_frames.lock() {
                frames.retain(|frame| {
                    !cancelled_keys.contains(&frame.key)
                        && !cancelled_prefixes
                            .iter()
                            .any(|prefix| frame.key.starts_with(prefix))
                });
            }
        }

        let diagnostic_events: Vec<String> = updates
            .iter()
            .filter_map(|event| event.get("type").and_then(|value| value.as_str()))
            .filter(|event_type| *event_type != "local_audio_level")
            .map(str::to_owned)
            .collect();
        if !diagnostic_events.is_empty() {
            eprintln!("ASTRO_RTC_JOIN_DIAG: Rust poll returning events; count={}, types={:?}, pending_video_tasks={}, pending_audio_tasks={}", diagnostic_events.len(), diagnostic_events, diagnostic_video_task_count, diagnostic_audio_task_count);
        }
        serde_json::json!({ "events": updates }).to_string()
    }

    pub fn take_rtc_audio_frame(&mut self) -> Option<(String, String, u32, u32, Vec<u8>)> {
        let frame = self.rtc_remote_audio_frames.lock().ok()?.pop_front()?;
        Some((
            frame.room_id,
            frame.identity,
            frame.sample_rate,
            frame.channels,
            frame.data,
        ))
    }

    pub fn take_rtc_video_frame(&mut self) -> Option<(String, String, String, u32, u32, Vec<u8>)> {
        let frame = self.rtc_remote_video_frames.lock().ok()?.pop_front()?;
        Some((
            frame.room_id,
            frame.identity,
            frame.source,
            frame.width,
            frame.height,
            frame.data,
        ))
    }

    /// Withdraw Astro's own compatibility-mode MatrixRTC membership.

    pub fn leave_rtc_room(&mut self, room_id: &str) -> Result<(), String> {
        let room_id = room_id.trim();
        if room_id.is_empty() {
            return Err("Room ID is empty".into());
        }

        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?
            .clone();

        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
            .map_err(|error| format!("Invalid room ID: {error}"))?;

        let remembered_key = self.rtc_local_memberships.get(room_id).cloned();
        let remembered_modern = self.rtc_modern_memberships.get(room_id).cloned();

        let state_key = self.runtime.block_on(async move {
            let room = client
                .joined_rooms()
                .into_iter()
                .find(|room| room.room_id() == &parsed_room_id)
                .ok_or_else(|| "You are no longer joined to this room".to_string())?;

            let key = match remembered_key {
                Some(key) => key,
                None => {
                    let user_id = client
                        .user_id()
                        .ok_or_else(|| "Matrix user ID is unavailable".to_string())?
                        .to_string();
                    let device_id = client
                        .device_id()
                        .ok_or_else(|| "Matrix device ID is unavailable".to_string())?
                        .to_string();
                    rtc_membership_state_key(&room, &user_id, &device_id)
                }
            };

            room.send_state_event_raw(
                "org.matrix.msc3401.call.member",
                &key,
                serde_json::json!({}),
            )
            .await
            .map_err(|error| format!("Could not withdraw MatrixRTC call presence: {error}"))?;
            if let Some((_member_id, mut modern_content)) = remembered_modern {
                modern_content["member"]["membership"] = serde_json::json!("leave");
                room.send_raw("m.rtc.member", modern_content)
                    .with_sticky_duration(Duration::from_secs(60 * 60))
                    .await
                    .map_err(|error| {
                        format!("Could not publish MatrixRTC leave membership: {error}")
                    })?;
            }
            Ok::<String, String>(key)
        })?;

        self.rtc_local_memberships.remove(room_id);
        self.rtc_outgoing_call_notifications.remove(room_id);
        self.rtc_modern_memberships.remove(room_id);
        self.rtc_e2ee_sessions.remove(room_id);
        if let Ok(mut renewals) = self.rtc_modern_renewals.lock() {
            renewals.remove(room_id);
        }
        self.rtc_livekit_services.remove(room_id);
        if let Ok(mut renewals) = self.rtc_renewals.lock() {
            renewals.remove(room_id);
        }

        // Force the next membership poll to publish the cleared state to QML.
        self.rtc_last_snapshots.remove(room_id);

        let _ = state_key;
        Ok(())
    }

    pub fn poll_rtc_memberships_json(&mut self) -> String {
        let Some(client) = self.client.as_ref().cloned() else {
            return serde_json::json!({ "updates": [] }).to_string();
        };

        let own_user_id = client.user_id().map(|id| id.to_string());
        let mut changed_updates = Vec::new();
        let mut current_rooms = HashSet::new();

        for room in client.joined_rooms() {
            let room_id = room.room_id().to_string();
            current_rooms.insert(room_id.clone());

            let mut memberships = Vec::new();

            let state_events = self
                .runtime
                .block_on(
                    room.get_state_events(matrix_sdk::ruma::events::StateEventType::from(
                        "org.matrix.msc3401.call.member",
                    )),
                )
                .unwrap_or_default();

            let now_ms = std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .map(|duration| duration.as_millis() as u64)
                .unwrap_or(0);

            for event in state_events {
                let event_json = match event {
                    matrix_sdk::deserialized_responses::RawAnySyncOrStrippedState::Sync(raw) => {
                        raw.json().get().to_owned()
                    }
                    matrix_sdk::deserialized_responses::RawAnySyncOrStrippedState::Stripped(
                        raw,
                    ) => raw.json().get().to_owned(),
                };

                let Ok(raw_event) = serde_json::from_str::<serde_json::Value>(&event_json) else {
                    continue;
                };

                let sender = raw_event["sender"].as_str().unwrap_or("");
                if sender.is_empty() {
                    continue;
                }

                let content = &raw_event["content"];
                if !content.is_object() || content.as_object().is_some_and(|v| v.is_empty()) {
                    continue;
                }

                let entries: Vec<&serde_json::Value> =
                    if let Some(array) = content["memberships"].as_array() {
                        array.iter().collect()
                    } else {
                        vec![content]
                    };

                for member in entries {
                    let application = member["application"]
                        .as_str()
                        .or_else(|| content["application"].as_str())
                        .unwrap_or("");

                    let call_id = member["call_id"].as_str().unwrap_or("");
                    let scope = member["scope"].as_str().unwrap_or("");

                    if application != "m.call"
                        || !call_id.is_empty()
                        || (!scope.is_empty() && scope != "m.room")
                    {
                        continue;
                    }

                    let device_id = member["device_id"].as_str().unwrap_or("");
                    let state_key = raw_event["state_key"].as_str().unwrap_or("");
                    if state_key.is_empty() || device_id.is_empty() {
                        continue;
                    }
                    let member_id = state_key;

                    // Legacy memberships use an expiry duration. Session
                    // memberships normally have no timestamp-based expiry.
                    let absolute_expiry = member["expires_ts"].as_u64().or_else(|| {
                        let duration = member["expires"].as_u64()?;
                        let event_ts = raw_event["origin_server_ts"].as_u64();
                        let created_ts = member["created_ts"].as_u64();

                        let base = created_ts.or(event_ts)?;

                        base.checked_add(duration)
                    });

                    if absolute_expiry.is_some_and(|expiry| now_ms > expiry) {
                        continue;
                    }

                    let cache_key = (room_id.clone(), sender.to_owned());

                    if !self.rtc_participant_profiles.contains_key(&cache_key) {
                        if let Ok(user_id) = matrix_sdk::ruma::UserId::parse(sender) {
                            // MatrixRTC can advertise a participant before this
                            // client's lazy-loaded room-member cache contains their
                            // m.room.member event. get_member() ensures that member
                            // state is fetched when needed; get_member_no_sync()
                            // silently returns None in that situation.
                            let profile_result = self.runtime.block_on(room.get_member(&user_id));

                            match profile_result {
                                Ok(Some(profile)) => {
                                    let display_name = profile.display_name().map(str::to_owned);
                                    let avatar_url = profile.avatar_url().map(ToString::to_string);

                                    eprintln!(
                                        "ASTRO RTC PROFILE: room={} user={} member_found=true display_name={} avatar={}",
                                        room_id,
                                        sender,
                                        display_name.is_some(),
                                        avatar_url.is_some()
                                    );

                                    self.rtc_participant_profiles.insert(
                                        cache_key.clone(),
                                        RtcParticipantProfile {
                                            display_name,
                                            avatar_url,
                                        },
                                    );
                                }
                                Ok(None) => {
                                    eprintln!(
                                        "ASTRO RTC PROFILE: room={} user={} member_found=false",
                                        room_id, sender
                                    );
                                }
                                Err(error) => {
                                    eprintln!(
                                        "ASTRO RTC PROFILE: room={} user={} lookup_failed={}",
                                        room_id, sender, error
                                    );
                                }
                            }
                        }
                    }

                    let profile = self.rtc_participant_profiles.get(&cache_key);

                    memberships.push(serde_json::json!({
                        "sender": sender,
                        "member_id": member_id,
                        "slot_id": "",
                        "display_name": profile.and_then(|p| p.display_name.clone()),
                        "avatar_url": profile.and_then(|p| p.avatar_url.clone())
                    }));
                }
            } //Congrats you found Devabu's secret comment :); 24.11.26

            // MSC4354 modern MatrixRTC memberships are message-like sticky
            // events, not m.room state events. The SDK maintains their live
            // map from the all-room Sliding Sync subscription above, including
            // replaying still-live memberships when the connection starts.
            let mut modern_memberships = Vec::new();
            let mut modern_senders = HashSet::new();

            for sticky_event in room.sticky_events().live() {
                if sticky_event.key.event_type.to_string() != "m.rtc.member" {
                    continue;
                }

                let Ok(raw_event) =
                    serde_json::from_str::<serde_json::Value>(sticky_event.raw().json().get())
                else {
                    continue;
                };

                let sender = sticky_event.key.sender.to_string();
                let content = &raw_event["content"];
                let member = &content["member"];
                let application = content["application"]["type"].as_str().unwrap_or("");
                let membership = member["membership"].as_str().unwrap_or("");
                let slot_id = content["slot_id"].as_str().unwrap_or("");
                let member_id = member["id"].as_str().unwrap_or("");

                if application != "m.call"
                    || membership != "join"
                    || slot_id != "m.call#room"
                    || member_id.is_empty()
                {
                    continue;
                }

                let cache_key = (room_id.clone(), sender.clone());

                if !self.rtc_participant_profiles.contains_key(&cache_key) {
                    if let Ok(user_id) = matrix_sdk::ruma::UserId::parse(&sender) {
                        match self.runtime.block_on(room.get_member(&user_id)) {
                            Ok(Some(profile)) => {
                                self.rtc_participant_profiles.insert(
                                    cache_key.clone(),
                                    RtcParticipantProfile {
                                        display_name: profile.display_name().map(str::to_owned),
                                        avatar_url: profile.avatar_url().map(ToString::to_string),
                                    },
                                );
                            }
                            Ok(None) => {}
                            Err(error) => eprintln!(
                                "ASTRO RTC PROFILE: room={} user={} modern_lookup_failed={}",
                                room_id, sender, error
                            ),
                        }
                    }
                }

                let profile = self.rtc_participant_profiles.get(&cache_key);
                modern_senders.insert(sender.clone());
                modern_memberships.push(serde_json::json!({
                    "sender": sender,
                    "member_id": member_id,
                    "slot_id": slot_id,
                    "display_name": profile.and_then(|p| p.display_name.clone()),
                    "avatar_url": profile.and_then(|p| p.avatar_url.clone())
                }));
            }

            // Astro can publish both formats for compatibility. Prefer the
            // modern entry for a sender when present, otherwise retain their
            // legacy memberships. This avoids showing every Astro participant
            // twice while still supporting rooms with mixed client versions.
            memberships.retain(|item| {
                !item["sender"]
                    .as_str()
                    .is_some_and(|sender| modern_senders.contains(sender))
            });
            memberships.extend(modern_memberships);

            memberships.sort_by(|a, b| {
                a["sender"]
                    .as_str()
                    .cmp(&b["sender"].as_str())
                    .then_with(|| a["member_id"].as_str().cmp(&b["member_id"].as_str()))
            });

            let slot_available = true;

            let local_member_id = self.rtc_local_memberships.get(&room_id);
            let modern_member_id = self
                .rtc_modern_memberships
                .get(&room_id)
                .map(|(member_id, _)| member_id);

            let joined_by_me = memberships.iter().any(|item| {
                item["sender"].as_str() == own_user_id.as_deref()
                    && (local_member_id.is_some_and(|local_id| {
                        item["member_id"].as_str() == Some(local_id.as_str())
                    }) || modern_member_id.is_some_and(|member_id| {
                        item["member_id"].as_str() == Some(member_id.as_str())
                    }))
            });

            let snapshot = serde_json::json!({
                "memberships": memberships,
                "slot_available": slot_available,
                "joined_by_me": joined_by_me
            });

            if self.rtc_last_snapshots.get(&room_id) != Some(&snapshot) {
                self.rtc_last_snapshots
                    .insert(room_id.clone(), snapshot.clone());

                changed_updates.push(serde_json::json!({
                    "room_id": room_id,
                    "memberships": snapshot["memberships"],
                    "slot_available": slot_available,
                    "joined_by_me": joined_by_me
                }));
            }
        }

        // Clear QML state for rooms which are no longer joined.
        let departed_rooms: Vec<String> = self
            .rtc_last_snapshots
            .keys()
            .filter(|room_id| !current_rooms.contains(*room_id))
            .cloned()
            .collect();

        for room_id in departed_rooms {
            self.rtc_last_snapshots.remove(&room_id);
            self.rtc_local_memberships.remove(&room_id);
            self.rtc_livekit_services.remove(&room_id);
            if let Ok(mut renewals) = self.rtc_renewals.lock() {
                renewals.remove(&room_id);
            }

            changed_updates.push(serde_json::json!({
                "room_id": room_id,
                "memberships": [],
                "slot_available": false,
                "joined_by_me": false
            }));
        }

        serde_json::json!({ "updates": changed_updates }).to_string()
    }
}
