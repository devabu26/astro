use super::*;
use futures_util::stream::{self, StreamExt};

async fn sync_room_avatar_to_push_gateway(
    client: &Client,
    room_id: &str,
    avatar_url: Option<&str>,
) {
    let Some(access_token) = client.access_token() else {
        return;
    };
    let body = serde_json::json!({
        "homeserver": client.homeserver().to_string(),
        "room_id": room_id,
        "avatar_url": avatar_url
    });
    let result = client
        .http_client()
        .raw()
        .put("https://astro-push-gateway.devabu.workers.dev/v1/room/avatar")
        .bearer_auth(access_token)
        .header("Content-Type", "application/json")
        .body(body.to_string())
        .timeout(std::time::Duration::from_secs(8))
        .send()
        .await;
    match result {
        Ok(response) if response.status().is_success() => {}
        Ok(response) => eprintln!(
            "ASTRO PUSH: room avatar sync returned HTTP {}",
            response.status()
        ),
        Err(_) => eprintln!("ASTRO PUSH: room avatar sync request failed"),
    }
}

impl MatrixClientManager {
    /// Temporarily stop the continuous sync task while importing room keys.
    /// MatrixRTC sticky-event renewal is intentionally left running.
    pub(super) fn pause_sync(&mut self) -> Result<(), String> {
        if let Some(task) = self.sync_task.take() {
            task.stop();
        }
        Ok(())
    }

    pub(super) fn start_sync_task(&mut self) -> Result<(), String> {
        // Start continuous syncing once the initial room sync has succeeded.
        if self
            .sync_task
            .as_ref()
            .map_or(true, |task| task.thread.is_finished())
        {
            // Reap a previous sync thread if it has finished.

            if let Some(task) = self.sync_task.take() {
                task.stop();
            }

            let client = self
                .client
                .as_ref()
                .ok_or_else(|| "No active Matrix session".to_string())?
                .clone();

            let runtime = std::sync::Arc::clone(&self.runtime);
            let active_timeline_room = Arc::clone(&self.active_timeline_room);
            let pending_timeline_recovery = Arc::clone(&self.pending_timeline_recovery);
            let initial_sync_complete = Arc::clone(&self.initial_sync_complete);
            let (cancel_tx, mut cancel_rx) = tokio::sync::oneshot::channel::<()>();

            let thread = std::thread::Builder::new()
                .name("astro-matrix-sync".to_string())
                .spawn(move || {
                    eprintln!("ASTRO DEBUG: Matrix continuous sync thread started");

                    let local = tokio::task::LocalSet::new();

                    local.block_on(&runtime, async move {
                        // Configure lazy member loading inside the background
                        // sync thread so filter lookup/upload never delays the
                        // cached room snapshot reaching the UI.
                        let sync_settings = async {
                            let mut filter = FilterDefinition::default();
                            filter.room.state.lazy_load_options =
                                LazyLoadOptions::Enabled { include_redundant_members: false };

                            match client
                                .get_or_upload_filter("astro-lazy-room-members-v1", filter)
                                .await
                            {
                                Ok(filter_id) => SyncSettings::new()
                                    .filter(SyncFilter::FilterId(filter_id)),
                                Err(error) => {
                                    eprintln!("ASTRO DEBUG: Could not configure lazy member loading; using default sync filter: {error}");
                                    SyncSettings::default()
                                }
                            }
                        }.await;

                        let mut retry_delay_secs = 2u64;
                        let sync_was_disconnected = Arc::new(AtomicBool::new(false));

                        loop {
                            let callback_room = Arc::clone(&active_timeline_room);
                            let callback_recovery_queue =
                                Arc::clone(&pending_timeline_recovery);
                            let callback_disconnected = Arc::clone(&sync_was_disconnected);
                            let callback_initial_sync_complete = Arc::clone(&initial_sync_complete);

                            let sync_result = tokio::select! {
                                _ = &mut cancel_rx => {
                                    eprintln!("ASTRO DEBUG: Matrix continuous sync cancelled");
                                    break;
                                }
                                result = client.sync_with_result_callback(
                                    sync_settings.clone(),
                                    move |result| {
                                        let active_room = Arc::clone(&callback_room);
                                        let recovery_queue =
                                            Arc::clone(&callback_recovery_queue);
                                        let disconnected = Arc::clone(&callback_disconnected);
                                        let initial_sync_complete = Arc::clone(&callback_initial_sync_complete);

                                        async move {
                                            match result {
                                                Err(error) => {
                                                    disconnected.store(true, Ordering::Release);
                                                    Err(error)
                                                }
                                                Ok(_) => {
                                                    // The SDK store is ready for duplicate-safe room lookups
                                                    // only after a successful homeserver response is applied.
                                                    initial_sync_complete.store(true, Ordering::Release);
                                                    if disconnected.swap(false, Ordering::AcqRel) {
                                                        let room_id = active_room
                                                            .lock()
                                                            .ok()
                                                            .and_then(|room| room.clone());

                                                        if let Some(room_id) = room_id {
                                                            match recovery_queue.lock() {
                                                                Ok(mut queue) => {
                                                                    if !queue.contains(&room_id) {
                                                                        queue.push(room_id.clone());
                                                                    }

                                                                    eprintln!(
                                                                        "ASTRO DEBUG: Matrix connection restored; queued timeline snapshot recovery: {room_id}"
                                                                    );
                                                                }
                                                                Err(_) => {
                                                                    eprintln!(
                                                                        "ASTRO DEBUG: Could not queue room timeline recovery"
                                                                    );
                                                                    disconnected.store(
                                                                        true,
                                                                        Ordering::Release
                                                                    );
                                                                }
                                                            }
                                                        }
                                                    }

                                                    Ok(LoopCtrl::Continue)
                                                }
                                            }
                                        }
                                    }
                                ) => result,
                            };

                            match sync_result {
                                Ok(()) => {
                                    eprintln!(
                                        "ASTRO DEBUG: Matrix continuous sync ended; restarting"
                                    );
                                    retry_delay_secs = 2;
                                }
                                Err(error) => {
                                    eprintln!(
                                        "ASTRO DEBUG: Matrix continuous sync failed; retrying in {retry_delay_secs}s: {error}"
                                    );
                                }
                            }

                            tokio::select! {
                                _ = &mut cancel_rx => {
                                    eprintln!("ASTRO DEBUG: Matrix continuous sync cancelled during retry wait");
                                    break;
                                }
                                _ = tokio::time::sleep(Duration::from_secs(retry_delay_secs)) => {}
                            }

                            retry_delay_secs = (retry_delay_secs * 2).min(30);
                        }
                    });
                })
                .map_err(|error| format!("Could not start Matrix sync thread: {error}"))?;

            self.sync_task = Some(SyncTask {
                cancel: cancel_tx,
                thread,
            });
        }

        Ok(())
    }

    /// Start the MatrixRTC compatibility state-event listener and renewal task.

    pub(super) fn start_rtc_sticky_task(&mut self) -> Result<(), String> {
        if let Some(task) = self.rtc_sticky_task.as_ref() {
            if !task.thread.is_finished() {
                return Ok(());
            }
        }

        if let Some(task) = self.rtc_sticky_task.take() {
            task.stop();
        }

        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?
            .clone();

        let runtime = std::sync::Arc::clone(&self.runtime);
        let (cancel_tx, mut cancel_rx) = tokio::sync::oneshot::channel::<()>();
        let renewals = Arc::clone(&self.rtc_renewals);
        let modern_renewals = Arc::clone(&self.rtc_modern_renewals);

        let thread = std::thread::Builder::new()
            .name("astro-matrix-rtc-compat".to_string())
            .spawn(move || {
                eprintln!("ASTRO DEBUG: MatrixRTC compatibility thread started");

                let local = tokio::task::LocalSet::new();

                local.block_on(&runtime, async move {
                    let mut retry_delay_secs = 2u64;
                    let mut room_info_updates = client.room_info_notable_update_receiver();

                    loop {
                        let available_versions =
                            client.available_sliding_sync_versions().await;

                        let sliding_sync_version = available_versions.first().cloned();
                        let native_available = sliding_sync_version.is_some();

                        if !native_available {
                            eprintln!(
                                "ASTRO DEBUG: Native Sliding Sync unavailable; compatibility memberships will use regular Matrix sync and renewal"
                            );

                            let active = renewals.lock()
                                .map(|items| items.clone())
                                .unwrap_or_default();

                            let joined_rooms = client.joined_rooms();

                            for (room_id, state_key) in active {
                                let Some(room) = joined_rooms.iter().find(|room| {
                                    room.room_id().as_str() == room_id
                                }) else {
                                    if let Ok(mut items) = renewals.lock() {
                                        items.remove(&room_id);
                                    }
                                    continue;
                                };

                                let event = room.get_state_event(
                                    matrix_sdk::ruma::events::StateEventType::from(
                                        "org.matrix.msc3401.call.member"
                                    ),
                                    &state_key,
                                ).await;

                                let content = match event {
                                    Ok(Some(matrix_sdk::deserialized_responses::RawAnySyncOrStrippedState::Sync(raw))) => {
                                        serde_json::from_str::<serde_json::Value>(
                                            raw.json().get()
                                        ).ok().and_then(|value| value.get("content").cloned())
                                    }
                                    Ok(Some(matrix_sdk::deserialized_responses::RawAnySyncOrStrippedState::Stripped(raw))) => {
                                        serde_json::from_str::<serde_json::Value>(
                                            raw.json().get()
                                        ).ok().and_then(|value| value.get("content").cloned())
                                    }
                                    _ => None,
                                };

                                let Some(content) = content.filter(|value| {
                                    value.is_object() && !value.as_object().unwrap().is_empty()
                                }) else {
                                    continue;
                                };

                                if let Err(error) = room.send_state_event_raw(
                                    "org.matrix.msc3401.call.member",
                                    &state_key,
                                    content,
                                ).await {
                                    eprintln!(
                                        "ASTRO DEBUG: MatrixRTC compatibility renewal failed in {room_id}: {error}"
                                    );
                                } else {
                                    eprintln!(
                                        "ASTRO DEBUG: Renewed MatrixRTC compatibility membership in {room_id}"
                                    );
                                }
                            }

                            let modern_active = modern_renewals.lock().map(|items| items.clone()).unwrap_or_default();
                            for (room_id, content) in modern_active {
                                let Some(room) = joined_rooms.iter().find(|room| room.room_id().as_str() == room_id) else {
                                    if let Ok(mut items) = modern_renewals.lock() { items.remove(&room_id); }
                                    continue;
                                };
                                if let Err(error) = room.send_raw("m.rtc.member", content)
                                    .with_sticky_duration(Duration::from_secs(60 * 60)).await {
                                    eprintln!("ASTRO RTC: modern membership renewal failed in {room_id}: {error}");
                                }
                            }
                            tokio::select! {
                                _ = &mut cancel_rx => return,
                                _ = tokio::time::sleep(Duration::from_secs(30 * 60)) => {}
                            }
                            continue;
                        }

                        let sticky_enabled = client.supports_sticky_events().await.unwrap_or(false);
                        if !sticky_enabled {
                            eprintln!("ASTRO RTC: MSC4354 unavailable; continuing native Sliding Sync for legacy call membership");
                        }

                        let builder = match client.sliding_sync("astro-rtc-compat") {
                            Ok(builder) => builder,
                            Err(error) => {
                                eprintln!(
                                    "ASTRO DEBUG: Could not create MatrixRTC compatibility Sliding Sync: {error}"
                                );
                                tokio::select! {
                                    _ = &mut cancel_rx => return,
                                    _ = tokio::time::sleep(Duration::from_secs(retry_delay_secs)) => {}
                                }
                                retry_delay_secs = (retry_delay_secs * 2).min(30);
                                continue;
                            }
                        };

                        let builder = if sticky_enabled {
                            builder.with_sticky_events_extension({
                                let mut sticky_events =
                                    matrix_sdk::ruma::api::client::sync::sync_events::msc4186::request::StickyEvents::default();
                                sticky_events.enabled = Some(true);
                                sticky_events
                            })
                        } else {
                            builder
                        };

                        let sliding_sync = match builder
                            .version(sliding_sync_version.unwrap_or(Version::None))
                            .build()
                            .await
                        {
                            Ok(sync) => sync,
                            Err(error) => {
                                eprintln!(
                                    "ASTRO DEBUG: Could not build MatrixRTC compatibility Sliding Sync: {error}"
                                );
                                tokio::select! {
                                    _ = &mut cancel_rx => return,
                                    _ = tokio::time::sleep(Duration::from_secs(retry_delay_secs)) => {}
                                }
                                retry_delay_secs = (retry_delay_secs * 2).min(30);
                                continue;
                            }
                        };

                        let joined_rooms = client.joined_rooms();
                        let joined_room_ids: Vec<_> = joined_rooms
                            .iter()
                            .map(|room| room.room_id())
                            .collect();

                        sliding_sync.set_room_subscriptions(
                            &joined_room_ids,
                            Some({
                                let mut settings =
                                    matrix_sdk::ruma::api::client::sync::sync_events::msc4186::request::RoomSubscription::default();
                                settings.required_state = vec![
                                    (matrix_sdk::ruma::events::StateEventType::from("org.matrix.msc3401.call.member"), "*".to_owned()),
                                    (matrix_sdk::ruma::events::StateEventType::from("m.rtc.slot"), "m.call#room".to_owned()),
                                ];
                                settings
                            }),
                            false,
                        );

                        eprintln!(
                            "ASTRO DEBUG: MatrixRTC compatibility Sliding Sync subscribed to {} joined rooms",
                            joined_room_ids.len()
                        );

                        let mut stream = Box::pin(sliding_sync.sync());
                        let mut renewal_interval =
                            tokio::time::interval(Duration::from_secs(30 * 60));
                        renewal_interval.tick().await;

                        let mut restart = false;

                        while !restart {
                            tokio::select! {
                                _ = &mut cancel_rx => {
                                    eprintln!("ASTRO DEBUG: MatrixRTC compatibility task cancelled");
                                    return;
                                }

                                _ = renewal_interval.tick() => {
                                    let active = renewals.lock()
                                        .map(|items| items.clone())
                                        .unwrap_or_default();

                                    let joined_rooms = client.joined_rooms();

                                    for (room_id, state_key) in active {
                                        let Some(room) = joined_rooms.iter().find(|room| {
                                            room.room_id().as_str() == room_id
                                        }) else {
                                            if let Ok(mut items) = renewals.lock() {
                                                items.remove(&room_id);
                                            }
                                            continue;
                                        };

                                        let event = room.get_state_event(
                                            matrix_sdk::ruma::events::StateEventType::from(
                                                "org.matrix.msc3401.call.member"
                                            ),
                                            &state_key,
                                        ).await;

                                        let content = match event {
                                            Ok(Some(matrix_sdk::deserialized_responses::RawAnySyncOrStrippedState::Sync(raw))) => {
                                                serde_json::from_str::<serde_json::Value>(
                                                    raw.json().get()
                                                ).ok().and_then(|value| value.get("content").cloned())
                                            }
                                            Ok(Some(matrix_sdk::deserialized_responses::RawAnySyncOrStrippedState::Stripped(raw))) => {
                                                serde_json::from_str::<serde_json::Value>(
                                                    raw.json().get()
                                                ).ok().and_then(|value| value.get("content").cloned())
                                            }
                                            _ => None,
                                        };

                                        let Some(content) = content.filter(|value| {
                                            value.is_object() && !value.as_object().unwrap().is_empty()
                                        }) else {
                                            continue;
                                        };

                                        match room.send_state_event_raw(
                                            "org.matrix.msc3401.call.member",
                                            &state_key,
                                            content,
                                        ).await {
                                            Ok(_) => eprintln!(
                                                "ASTRO DEBUG: Renewed MatrixRTC compatibility membership in {room_id}"
                                            ),
                                            Err(error) => eprintln!(
                                                "ASTRO DEBUG: MatrixRTC compatibility renewal failed in {room_id}: {error}"
                                            ),
                                        }
                                    }

                                    let modern_active = modern_renewals.lock()
                                        .map(|items| items.clone())
                                        .unwrap_or_default();
                                    for (room_id, content) in modern_active {
                                        let Some(room) = joined_rooms.iter().find(|room| {
                                            room.room_id().as_str() == room_id
                                        }) else {
                                            if let Ok(mut items) = modern_renewals.lock() {
                                                items.remove(&room_id);
                                            }
                                            continue;
                                        };

                                        if let Err(error) = room.send_raw("m.rtc.member", content)
                                            .with_sticky_duration(Duration::from_secs(60 * 60))
                                            .await {
                                            eprintln!(
                                                "ASTRO RTC: modern membership renewal failed in {room_id}: {error}"
                                            );
                                        } else {
                                            eprintln!(
                                                "ASTRO RTC: renewed modern MatrixRTC membership in {room_id}"
                                            );
                                        }
                                    }
                                }

                                room_update = room_info_updates.recv() => {
                                    match room_update {
                                        Ok(update) => {
                                            let is_joined = client.joined_rooms()
                                                .iter()
                                                .any(|room| room.room_id().as_str()
                                                    == update.room_id.as_str());

                                            if is_joined {
                                                sliding_sync.add_room_subscriptions(
                                                    &[&update.room_id],
                                                    Some({
                                                        let mut settings =
                                                            matrix_sdk::ruma::api::client::sync::sync_events::msc4186::request::RoomSubscription::default();
                                                        settings.required_state = vec![
                                                            (matrix_sdk::ruma::events::StateEventType::from("org.matrix.msc3401.call.member"), "*".to_owned()),
                                                            (matrix_sdk::ruma::events::StateEventType::from("m.rtc.slot"), "m.call#room".to_owned()),
                                                        ];
                                                        settings
                                                    }),
                                                    true,
                                                );
                                            } else {
                                                sliding_sync.remove_room_subscriptions(
                                                    &[&update.room_id],
                                                    true,
                                                );
                                            }
                                        }
                                        Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => {
                                            let joined_rooms = client.joined_rooms();
                                            let joined_room_ids: Vec<_> = joined_rooms
                                                .iter()
                                                .map(|room| room.room_id())
                                                .collect();

                                            sliding_sync.set_room_subscriptions(
                                                &joined_room_ids,
                                                Some({
                                                    let mut settings =
                                                        matrix_sdk::ruma::api::client::sync::sync_events::msc4186::request::RoomSubscription::default();
                                                    settings.required_state = vec![
                                                        (matrix_sdk::ruma::events::StateEventType::from("org.matrix.msc3401.call.member"), "*".to_owned()),
                                                        (matrix_sdk::ruma::events::StateEventType::from("m.rtc.slot"), "m.call#room".to_owned()),
                                                    ];
                                                    settings
                                                }),
                                                true,
                                            );
                                        }
                                        Err(tokio::sync::broadcast::error::RecvError::Closed) => {
                                            eprintln!(
                                                "ASTRO DEBUG: MatrixRTC room-update listener closed"
                                            );
                                            return;
                                        }
                                    }
                                }

                                update = stream.next() => {
                                    match update {
                                        Some(Ok(_)) => {
                                            retry_delay_secs = 2;
                                        }
                                        Some(Err(error)) => {
                                            eprintln!(
                                                "ASTRO DEBUG: MatrixRTC compatibility Sliding Sync failed: {error}"
                                            );
                                            restart = true;
                                        }
                                        None => {
                                            eprintln!(
                                                "ASTRO DEBUG: MatrixRTC compatibility Sliding Sync ended"
                                            );
                                            restart = true;
                                        }
                                    }
                                }
                            }
                        }

                        tokio::select! {
                            _ = &mut cancel_rx => return,
                            _ = tokio::time::sleep(Duration::from_secs(retry_delay_secs)) => {}
                        }

                        retry_delay_secs = (retry_delay_secs * 2).min(30);
                    }
                });
            })
            .map_err(|error| {
                format!("Could not start MatrixRTC compatibility thread: {error}")
            })?;

        self.rtc_sticky_task = Some(RtcStickyTask {
            cancel: cancel_tx,
            thread,
        });

        Ok(())
    }

    /// Perform an initial sync, return joined rooms and Space relationships,
    /// and start continuous syncing if it is not already running.

    pub fn rooms_json(&mut self) -> Result<String, String> {
        // Keep metadata enrichment gentle on mobile CPUs and the shared SQLite store.
        const ROOM_SNAPSHOT_CONCURRENCY: usize = 2;
        if self.client.is_none() {
            return Err("No active Matrix session".to_string());
        }

        // Start network syncing before preparing the cached room snapshot.
        // The sync thread configures its filter and talks to the homeserver
        // independently, while this thread reads the locally persisted rooms.
        self.start_sync_task()?;

        let client = self
            .client
            .as_ref()
            .cloned()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        let rooms_json = self.runtime.block_on(async {
            // Build the Matrix Space graph from the locally available room state.
            let space_service = SpaceService::new(client.clone()).await;

            let joined_rooms = client.joined_rooms();

            // Resolve Space ancestry concurrently. These lookups only read the
            // local Space graph, so a slow room no longer delays every room after it.
            let activity_updates =
                futures_util::stream::iter(joined_rooms.iter().map(|joined_room| async {
                    let timestamp: u64 = joined_room
                        .latest_event_timestamp()
                        .map(|value| value.get().into())
                        .unwrap_or(0);

                    if timestamp == 0 {
                        return None;
                    }

                    let ancestors = space_service
                        .top_level_ancestors_of(joined_room.room_id())
                        .await;

                    Some((timestamp, ancestors))
                }))
                .buffer_unordered(ROOM_SNAPSHOT_CONCURRENCY)
                .collect::<Vec<_>>()
                .await;

            let mut top_level_space_activity: HashMap<String, u64> = HashMap::new();
            for update in activity_updates.into_iter().flatten() {
                let (timestamp, ancestors) = update;
                for space_id in ancestors {
                    let entry = top_level_space_activity
                        .entry(space_id.to_string())
                        .or_insert(0);
                    *entry = (*entry).max(timestamp);
                }
            }

            // Resolve direct Space parents in a separate bounded pass. This
            // keeps SpaceService out of the room-building closure and avoids
            // moving the service into every async task.
            let space_service_ref = &space_service;
            let parent_updates =
                futures_util::stream::iter(joined_rooms.iter().enumerate().map(|(index, room)| {
                    let space_service = space_service_ref;
                    async move {
                        let parents = space_service
                            .joined_parent_ids_of_child(room.room_id())
                            .await
                            .into_iter()
                            .map(|parent_id| parent_id.to_string())
                            .collect::<Vec<_>>();
                        (index, parents)
                    }
                }))
                .buffer_unordered(ROOM_SNAPSHOT_CONCURRENCY)
                .collect::<Vec<_>>()
                .await;

            let mut parents_by_index = vec![Vec::new(); joined_rooms.len()];
            for (index, parents) in parent_updates {
                parents_by_index[index] = parents;
            }

            // Share the computed activity map between room tasks without moving
            // the map into the first closure invocation.
            let top_level_space_activity = std::sync::Arc::new(top_level_space_activity);

            // Build room metadata in parallel, with a small concurrency limit
            // to avoid overwhelming the local SQLite store on large accounts.
            let current_user_id = client.user_id().map(|user_id| user_id.to_owned());
            let avatar_sync_client = client.clone();
            let mut room_entries = futures_util::stream::iter(
                joined_rooms.into_iter().enumerate().map(|(index, room)| {
                    let current_user_id = current_user_id.clone();
                    let avatar_sync_client = avatar_sync_client.clone();
                    let top_level_space_activity = top_level_space_activity.clone();
                    let parents = std::mem::take(&mut parents_by_index[index]);
                    async move {
                        let info = room.clone_info();
                        let room_id = room.room_id().to_string();

                        let is_space = info.room_type() == Some(&RoomType::Space);
                        let is_dm = !is_space && room.is_dm();

                        // Resolve encryption state as before, but do it within
                        // the bounded concurrent room task rather than serially.
                        let is_encrypted = room
                            .latest_encryption_state()
                            .await
                            .map(|state| state.is_encrypted())
                            .unwrap_or(false);

                        let kind = if is_space {
                            "space"
                        } else if is_dm {
                            "dm"
                        } else {
                            "room"
                        };

                        let (name, avatar_url, human_member_count, direct_user_ids) = if is_dm {
                            let members = room
                                .members_no_sync(RoomMemberships::JOIN)
                                .await
                                .unwrap_or_default();

                            let other_member = members.iter().find(|member| {
                                Some(member.user_id()) != current_user_id.as_deref()
                            });

                            let mut other_member_names: Vec<String> = members
                                .iter()
                                .filter(|member| {
                                    Some(member.user_id()) != current_user_id.as_deref()
                                })
                                .map(|member| {
                                    let display_name = member
                                        .display_name()
                                        .map(str::trim)
                                        .filter(|name| !name.is_empty())
                                        .map(str::to_owned)
                                        .unwrap_or_else(|| member.user_id().to_string());

                                    display_name.chars().take(3).collect::<String>()
                                })
                                .collect();
                            other_member_names.sort_by_key(|name| name.to_lowercase());

                            // Reuse the member list already loaded above.
                            // Exclude Matrix service members without issuing a
                            // second member-list request for the same DM.
                            let human_member_count = members
                                .iter()
                                .filter(|member| !member.is_service_member())
                                .count();
                            // Keep every other joined member in the index. A
                            // conversation is a one-to-one DM only when this list
                            // contains exactly the profile user and nobody else.
                            let direct_user_ids: Vec<String> = members
                                .iter()
                                .filter(|member| {
                                    Some(member.user_id()) != current_user_id.as_deref()
                                })
                                .map(|member| member.user_id().to_string())
                                .collect();

                            let name = if other_member_names.len() > 1 {
                                format!(
                                    "{} ({})",
                                    other_member_names
                                        .iter()
                                        .take(2)
                                        .cloned()
                                        .collect::<Vec<_>>()
                                        .join("+"),
                                    human_member_count
                                )
                            } else {
                                other_member
                                    .and_then(|member| member.display_name().map(str::to_owned))
                                    .or_else(|| info.name().map(str::to_owned))
                                    .unwrap_or_else(|| room_id.clone())
                            };

                            let avatar_url = other_member
                                .and_then(|member| member.avatar_url().map(ToString::to_string))
                                .or_else(|| info.avatar_url().map(ToString::to_string));

                            (name, avatar_url, human_member_count, direct_user_ids)
                        } else {
                            let name = info
                                .name()
                                .map(str::to_owned)
                                .unwrap_or_else(|| room_id.clone());

                            let avatar_url = info.avatar_url().map(ToString::to_string);

                            (
                                name,
                                avatar_url,
                                info.joined_members_count() as usize,
                                Vec::new(),
                            )
                        };

                        if !is_dm && !is_space {
                            let room_avatar = info.avatar_url().map(ToString::to_string);
                            let avatar_client = avatar_sync_client.clone();
                            let avatar_room_id = room_id.clone();
                            tokio::spawn(async move {
                                sync_room_avatar_to_push_gateway(
                                    &avatar_client,
                                    &avatar_room_id,
                                    room_avatar.as_deref(),
                                )
                                .await;
                            });
                        }

                        let unread = room.unread_notification_counts();
                        let last_activity = room
                            .latest_event_timestamp()
                            .map(|timestamp| timestamp.get());

                        let entry = serde_json::json!({
                            "room_id": room_id,
                            "kind": kind,
                            "is_encrypted": is_encrypted,
                            "name": name,
                            "topic": info.topic(),
                            "avatar_url": avatar_url,
                            "member_count": info.joined_members_count(),
                            "human_member_count": human_member_count,
                            "direct_user_ids": direct_user_ids,
                            "unread_count": unread.notification_count,
                            "mention_count": unread.highlight_count,
                            "last_activity": last_activity,
                            "space_last_activity": top_level_space_activity
                                .get(&room_id)
                                .copied()
                                .unwrap_or(0),
                            "parent_space_ids": parents
                        });

                        (index, entry)
                    }
                }),
            )
            .buffer_unordered(ROOM_SNAPSHOT_CONCURRENCY)
            .collect::<Vec<_>>()
            .await;

            // buffer_unordered improves throughput; restore the original room
            // ordering so the UI sees a stable snapshot.
            room_entries.sort_by_key(|(index, _)| *index);
            let room_entries: Vec<serde_json::Value> =
                room_entries.into_iter().map(|(_, entry)| entry).collect();

            Ok::<String, String>(
                serde_json::json!({
                    "rooms": room_entries
                })
                .to_string(),
            )
        })?;

        // MatrixRTC sticky events are optional; never block normal chat syncing.
        if let Err(error) = self.start_rtc_sticky_task() {
            eprintln!("ASTRO DEBUG: Could not start MatrixRTC sticky-event syncing: {error}");
        }

        Ok(rooms_json)
    }

    /// Return the currently cached joined members without waiting for a
    /// homeserver member-list request. This is the fast first phase shown by
    /// the room information page.
    pub fn room_members_json(&mut self, room_id: &str) -> Result<String, String> {
        self.room_members_json_with_sync(room_id, false)
    }

    /// Synchronize the full member list, then return the updated local snapshot.
    /// The UI can merge this second phase into the already visible cached list.
    pub fn sync_room_members_json(&mut self, room_id: &str) -> Result<String, String> {
        self.room_members_json_with_sync(room_id, true)
    }

    fn room_members_json_with_sync(
        &mut self,
        room_id: &str,
        synchronize: bool,
    ) -> Result<String, String> {
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?
            .clone();
        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
            .map_err(|error| format!("Invalid Matrix room ID: {error}"))?;
        let room = client
            .get_room(&parsed_room_id)
            .ok_or_else(|| format!("Matrix room not found: {room_id}"))?;
        self.runtime.block_on(async move {
            if synchronize {
                room.sync_members()
                    .await
                    .map_err(|error| format!("Could not synchronize room members: {error}"))?;
            }

            let members = room
                .members_no_sync(RoomMemberships::JOIN)
                .await
                .map_err(|error| format!("Could not retrieve room members: {error}"))?;
            let mut entries = members
                .into_iter()
                .map(|member| {
                    let user_id = member.user_id().to_string();
                    let display_name = member
                        .display_name()
                        .map(str::trim)
                        .filter(|name| !name.is_empty())
                        .map(str::to_owned)
                        .unwrap_or_else(|| user_id.clone());
                    serde_json::json!({
                        "user_id": user_id,
                        "display_name": display_name,
                        "avatar_url": member.avatar_url().map(ToString::to_string),
                        "is_service_member": member.is_service_member()
                    })
                })
                .collect::<Vec<_>>();
            entries.sort_by(|a, b| {
                a["display_name"]
                    .as_str()
                    .unwrap_or_default()
                    .to_lowercase()
                    .cmp(
                        &b["display_name"]
                            .as_str()
                            .unwrap_or_default()
                            .to_lowercase(),
                    )
            });
            Ok(serde_json::json!({
                "room_id": room_id,
                "members": entries,
                "is_final": synchronize
            })
            .to_string())
        })
    }

    /// Check one user's membership without materialising the room's full member list.
    pub fn room_has_joined_member(&mut self, room_id: &str, user_id: &str) -> Result<bool, String> {
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?
            .clone();
        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
            .map_err(|error| format!("Invalid Matrix room ID: {error}"))?;
        let parsed_user_id = matrix_sdk::ruma::UserId::parse(user_id)
            .map_err(|error| format!("Invalid Matrix user ID: {error}"))?;
        self.runtime.block_on(async move {
            // Query this user's m.room.member state event directly. The
            // /state/{type}/{stateKey} endpoint avoids fetching the room's
            // entire member list, including in lazy-loaded large rooms.
            let request = matrix_sdk::ruma::api::client::state::get_state_event_for_key::v3::Request::new(
                parsed_room_id,
                matrix_sdk::ruma::events::StateEventType::RoomMember,
                parsed_user_id.to_string(),
            );
            let response = match client.send(request).await {
                Ok(response) => response,
                Err(error) if error.client_api_error_kind()
                    == Some(&matrix_sdk::ruma::api::error::ErrorKind::NotFound) => {
                    return Ok(false);
                }
                Err(error) => return Err(format!("Could not retrieve room member: {error}")),
            };
            let content = response.into_content()
                .deserialize_as_unchecked::<matrix_sdk::ruma::events::room::member::RoomMemberEventContent>()
                .map_err(|error| format!("Could not parse room member state: {error}"))?;
            Ok(matches!(
                content.membership,
                matrix_sdk::ruma::events::room::member::MembershipState::Join
            ))
        })
    }


    /// Check membership across multiple rooms concurrently without fetching
    /// complete member lists. A small concurrency limit avoids overwhelming
    /// the homeserver while preventing slow rooms from serialising the scan.
    pub fn shared_room_memberships(
        &mut self,
        room_ids: Vec<String>,
        user_id: String,
    ) -> Result<String, String> {
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?
            .clone();

        self.runtime.block_on(async move {
            let results = stream::iter(room_ids.into_iter().map(|room_id| {
                let client = client.clone();
                let user_id = user_id.clone();
                async move {
                    let result = async {
                        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id.as_str())
                            .map_err(|error| format!("Invalid Matrix room ID: {error}"))?;
                        let parsed_user_id = matrix_sdk::ruma::UserId::parse(user_id.as_str())
                            .map_err(|error| format!("Invalid Matrix user ID: {error}"))?;
                        let request = matrix_sdk::ruma::api::client::state::get_state_event_for_key::v3::Request::new(
                            parsed_room_id,
                            matrix_sdk::ruma::events::StateEventType::RoomMember,
                            parsed_user_id.to_string(),
                        );
                        let response = match client.send(request).await {
                            Ok(response) => response,
                            Err(error) if error.client_api_error_kind()
                                == Some(&matrix_sdk::ruma::api::error::ErrorKind::NotFound) => {
                                return Ok(false);
                            }
                            Err(error) => return Err(format!("Could not retrieve room member: {error}")),
                        };
                        let content = response.into_content()
                            .deserialize_as_unchecked::<matrix_sdk::ruma::events::room::member::RoomMemberEventContent>()
                            .map_err(|error| format!("Could not parse room member state: {error}"))?;
                        Ok(matches!(
                            content.membership,
                            matrix_sdk::ruma::events::room::member::MembershipState::Join
                        ))
                    }.await;
                    (room_id, result)
                }
            }))
            .buffer_unordered(8)
            .collect::<Vec<_>>()
            .await;

            let entries: Vec<serde_json::Value> = results
                .into_iter()
                .map(|(room_id, result)| match result {
                    Ok(is_member) => serde_json::json!({
                        "room_id": room_id,
                        "is_member": is_member
                    }),
                    Err(error) => serde_json::json!({
                        "room_id": room_id,
                        "error": error
                    }),
                })
                .collect();

            Ok(serde_json::Value::Array(entries).to_string())
        })
    }

    /// Resume Matrix syncing after the application returns to the foreground.
    ///
    /// Restart continuous syncing directly. Its saved sync position allows
    /// Matrix to deliver missed events without blocking the StorageWorker
    /// on a separate foreground catch-up request.

    pub fn resume_sync(&mut self) -> Result<(), String> {
        if self.client.is_none() {
            return Err("No active Matrix session".to_string());
        }

        if let Some(task) = self.rtc_sticky_task.take() {
            task.stop();
        }

        if let Some(task) = self.sync_task.take() {
            task.stop();
        }

        // Start continuous syncing without a synchronous sync_once().
        // This keeps the StorageWorker available for RTC operations.
        let start_result = self.start_sync_task();

        // Restart optional MatrixRTC sticky-event syncing independently.
        if let Err(error) = self.start_rtc_sticky_task() {
            eprintln!("ASTRO DEBUG: Could not restart MatrixRTC sticky-event syncing: {error}");
        }

        start_result?;

        // Rebuild the active room's timeline after syncing resumes.
        let active_room = self
            .active_timeline_room
            .lock()
            .map_err(|_| "Could not read active Matrix timeline room".to_string())?
            .clone();

        if let Some(room_id) = active_room {
            let mut queue = self
                .pending_timeline_recovery
                .lock()
                .map_err(|_| "Could not queue Matrix timeline recovery".to_string())?;

            if !queue.contains(&room_id) {
                queue.push(room_id);
            }
        }

        Ok(())
    }

    /// Build and store a room timeline, then return its initial message snapshot.

    pub fn room_timeline_json(&mut self, room_id: &str) -> Result<String, String> {
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        let own_user_id = client.user_id().map(ToString::to_string);

        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
            .map_err(|error| format!("Invalid Matrix room ID: {error}"))?;

        let room = client
            .get_room(&parsed_room_id)
            .ok_or_else(|| format!("Matrix room not found: {room_id}"))?;

        let receipt_profiles = self.runtime.block_on(room_receipt_member_profiles(&room));
        self.timeline_member_profiles
            .insert(room_id.to_owned(), receipt_profiles.clone());

        // Reuse an existing SDK Timeline when this room has already
        // been opened. Building another Timeline for the same room
        // can register duplicate room-cache state.
        if let Some(timeline) = self.timelines.get(room_id) {
            let runtime = std::sync::Arc::clone(&self.runtime);
            let reached_start = self
                .timeline_reached_start
                .lock()
                .ok()
                .and_then(|state| state.get(room_id).copied())
                .unwrap_or(false);

            let (json, update_stream) = runtime.block_on(async {
                // A room can be reopened after a previous member/profile fetch
                // failed or while membership state was still lazy-loaded.
                // Refresh member state before serialising this snapshot so
                // sender_profile() can provide avatar MXC URIs.
                timeline.fetch_members().await;

                // Take a fresh snapshot and subscription together.
                let (items, updates) = timeline.subscribe().await;

                let messages: Vec<serde_json::Value> = items
                    .iter()
                    .filter_map(|item| {
                        timeline_item_to_json(
                            item.as_ref(),
                            own_user_id.as_deref(),
                            &receipt_profiles,
                        )
                    })
                    .collect();

                let members: Vec<serde_json::Value> = receipt_profiles
                    .iter()
                    .map(|(user_id, (display_name, _))| {
                        serde_json::json!({
                            "user_id": user_id,
                            "display_name": display_name
                                .as_deref()
                                .filter(|name| !name.trim().is_empty())
                                .unwrap_or(user_id)
                        })
                    })
                    .collect();

                let json = serde_json::json!({
                    "room_id": room_id,
                    "messages": messages,
                    "members": members,
                    "reached_start": reached_start
                })
                .to_string();

                Ok::<_, String>((json, Box::pin(updates) as TimelineUpdateStream))
            })?;

            // Replace Astro's previous subscription with the fresh one.
            // Keep the original SDK Timeline alive.
            self.timeline_update_streams
                .insert(room_id.to_owned(), update_stream);

            if let Ok(mut active_room) = self.active_timeline_room.lock() {
                *active_room = Some(room_id.to_owned());
            } else {
                eprintln!("ASTRO DEBUG: Could not update active timeline room state");
            }

            eprintln!("ASTRO DEBUG: Reused existing room timeline: {room_id}");

            return Ok(json);
        }

        let (timeline, json, update_stream, reached_start) = self.runtime.block_on(async {
            let timeline = TimelineBuilder::new(&room)
                .with_unable_to_decrypt_hook(Arc::clone(&self.utd_hook))
                .track_read_marker_and_receipts(TimelineReadReceiptTracking::MessageLikeEvents)
                .build()
                .await
                .map_err(|error| format!("Could not build room timeline: {error}"))?;

            // The SDK pagination limit counts raw timeline items, not only
            // events Astro can render. State events and other unsupported item
            // types are filtered by timeline_item_to_json(), so one page of 60
            // SDK items can produce a much smaller visible timeline. Continue
            // paging until we have 60 renderable rows or have reached the room's
            // beginning.
            let mut pagination_pages = 0usize;
            let reached_start = loop {
                pagination_pages += 1;
                let (before_items, _before_updates) = timeline.subscribe().await;
                let before_item_count = before_items.len();
                let before_oldest_event_id = before_items.iter().find_map(|item| {
                    item.as_event()
                        .and_then(|event| event.event_id().map(ToString::to_string))
                });

                let mut sdk_reached_start = timeline
                    .paginate_backwards(60)
                    .await
                    .map_err(|error| format!("Could not load room history: {error}"))?;

                let (mut items, _updates) = timeline.subscribe().await;
                let mut after_item_count = items.len();
                let mut after_oldest_event_id = items.iter().find_map(|item| {
                    item.as_event()
                        .and_then(|event| event.event_id().map(ToString::to_string))
                });
                let mut made_progress = after_item_count > before_item_count
                    || after_oldest_event_id != before_oldest_event_id;

                // In live mode the SDK may first satisfy its lazy-pagination
                // bookkeeping from the in-memory timeline and return false
                // without reaching the event cache. Its documented contract
                // requires a subsequent call to perform actual back-pagination.
                if !sdk_reached_start && !made_progress {
                    tokio::task::yield_now().await;
                    sdk_reached_start = timeline
                        .paginate_backwards(60)
                        .await
                        .map_err(|error| format!("Could not continue loading room history: {error}"))?;
                    let (retry_items, _retry_updates) = timeline.subscribe().await;
                    items = retry_items;
                    after_item_count = items.len();
                    after_oldest_event_id = items.iter().find_map(|item| {
                        item.as_event()
                            .and_then(|event| event.event_id().map(ToString::to_string))
                    });
                    made_progress = after_item_count > before_item_count
                        || after_oldest_event_id != before_oldest_event_id;
                }

                let renderable_count = items
                    .iter()
                    .filter_map(|item| {
                        timeline_item_to_json(
                            item.as_ref(),
                            own_user_id.as_deref(),
                            &receipt_profiles,
                        )
                    })
                    .count();

                if renderable_count >= 60 || sdk_reached_start {
                    break sdk_reached_start;
                }

                if !made_progress {
                    // A single stalled request is not proof that the room has
                    // reached its beginning. Keep pagination available so a
                    // later explicit request can retry across transient gaps.
                    eprintln!(
                        "ASTRO: Initial room pagination stalled after {after_item_count} SDK items; leaving older history available"
                    );
                    break false;
                }

                // Keep room opening bounded even when history contains a very
                // large run of events that Astro cannot render. Remaining
                // history can be loaded later through explicit user scrolling.
                if pagination_pages >= 10 {
                    eprintln!(
                        "ASTRO: Initial room pagination reached its 10-page limit; leaving older history available"
                    );
                    break false;
                }
            };

            // Timeline sender profiles are not guaranteed to be available
            // until the room member list has been synchronised. Without this,
            // sender_profile() commonly remains Unavailable and Astro serialises
            // messages without sender_avatar, so QML has no MXC URI to fetch.
            // Fetch members after pagination so the SDK can also update the
            // profiles of the events already loaded into this timeline.
            timeline.fetch_members().await;

            // Retain this stream so ongoing Matrix sync changes can be observed.
            let (items, updates) = timeline.subscribe().await;

            let messages: Vec<serde_json::Value> = items
                .iter()
                .filter_map(|item| timeline_item_to_json(item.as_ref(), own_user_id.as_deref(), &receipt_profiles))
                .collect();

            let members: Vec<serde_json::Value> = receipt_profiles
                .iter()
                .map(|(user_id, (display_name, _))| {
                    serde_json::json!({
                        "user_id": user_id,
                        "display_name": display_name
                            .as_deref()
                            .filter(|name| !name.trim().is_empty())
                            .unwrap_or(user_id)
                    })
                })
                .collect();

            let json = serde_json::json!({
                "room_id": room_id,
                "messages": messages,
                "members": members,
                "reached_start": reached_start
            })
            .to_string();

            Ok::<_, String>((timeline, json, Box::pin(updates) as TimelineUpdateStream, reached_start))
        })?;

        // Keep the timeline for pagination and its stream for live updates.
        self.timelines.insert(room_id.to_owned(), timeline);
        self.timeline_reached_start
            .lock()
            .map_err(|_| "Could not update room pagination state".to_string())?
            .insert(room_id.to_owned(), reached_start);
        self.timeline_update_streams
            .insert(room_id.to_owned(), update_stream);

        if let Ok(mut active_room) = self.active_timeline_room.lock() {
            *active_room = Some(room_id.to_owned());
        } else {
            eprintln!("ASTRO DEBUG: Could not update active timeline room state");
        }

        Ok(json)
    }

    /// Release an inactive room's in-memory timeline and update subscription.
    /// Matrix history remains in the persistent SDK store and is reloaded on demand.
    pub fn deactivate_room_timeline(&mut self, room_id: &str) -> Result<(), String> {
        if room_id.trim().is_empty() {
            return Err("Room ID is empty".to_string());
        }

        self.timeline_update_streams.remove(room_id);
        self.timelines.remove(room_id);
        self.timeline_member_profiles.remove(room_id);
        if let Ok(mut state) = self.timeline_reached_start.lock() {
            state.remove(room_id);
        }

        let mut active_room = self
            .active_timeline_room
            .lock()
            .map_err(|_| "Could not update active Matrix timeline room".to_string())?;
        if active_room.as_deref() == Some(room_id) {
            *active_room = None;
        }
        drop(active_room);

        let mut pending = self
            .pending_timeline_recovery
            .lock()
            .map_err(|_| "Could not update pending Matrix timeline recovery".to_string())?;
        pending.retain(|pending_room| pending_room.as_str() != room_id);

        eprintln!("ASTRO: Released inactive room timeline: {room_id}");
        Ok(())
    }

    /// Purge one room's SDK event cache and reload its existing timeline.
    ///
    /// Ordinary room navigation must use room_timeline_json() instead.

    pub fn refresh_room_timeline_json(&mut self, room_id: &str) -> Result<String, String> {
        eprintln!("ASTRO REFRESH TRACE: Starting refresh for {room_id}");

        let client = self
            .client
            .as_ref()
            .cloned()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        let parsed_room_id = matrix_sdk::ruma::RoomId::parse(room_id)
            .map_err(|error| format!("Invalid Matrix room ID: {error}"))?;

        let own_user_id = client.user_id().map(ToString::to_string);

        // Keep the existing SDK Timeline alive. It owns the room event-cache
        // handle and observer that must survive forget_room().
        let receipt_profiles = self.runtime.block_on(async {
            let room = client
                .get_room(&parsed_room_id)
                .ok_or_else(|| format!("Matrix room not found: {room_id}"))?;
            Ok::<_, String>(room_receipt_member_profiles(&room).await)
        })?;
        self.timeline_member_profiles
            .insert(room_id.to_owned(), receipt_profiles.clone());

        let timeline = self
            .timelines
            .get(room_id)
            .ok_or_else(|| format!("No existing timeline to refresh for room: {room_id}"))?;

        // Temporarily detach this room from reconnect recovery.
        if let Ok(mut active_room) = self.active_timeline_room.lock() {
            if active_room.as_deref() == Some(room_id) {
                *active_room = None;
            }
        } else {
            eprintln!("ASTRO DEBUG: Could not detach active room before cache refresh");
        }

        if let Ok(mut pending) = self.pending_timeline_recovery.lock() {
            pending.retain(|pending_room| pending_room != room_id);
        } else {
            eprintln!("ASTRO DEBUG: Could not clear pending room recovery before cache refresh");
        }

        // Purge this room's SDK event cache while retaining the existing
        // Timeline and its observer. The SDK resets the existing room state
        // and notifies live observers; building another Timeline here would
        // attempt to register a duplicate room cache state.
        let (json, update_stream, reached_start) = self.runtime.block_on(async {
            client
                .event_cache()
                .ok_or_else(|| "Matrix event cache is unavailable".to_string())?
                .forget_room(&parsed_room_id)
                .await
                .map_err(|error| format!("Could not clear cached room events: {error}"))?;

            eprintln!("ASTRO DEBUG: Purged Matrix SDK event cache for room: {room_id}");

            // Reload enough raw SDK items to obtain 20 renderable messages.
            // Unsupported event-code/state items are filtered during
            // serialization and must not consume the visible refresh target.
            let mut pagination_pages = 0usize;
            let reached_start = loop {
                pagination_pages += 1;
                let (before_items, _before_updates) = timeline.subscribe().await;
                let before_item_count = before_items.len();
                let before_oldest_event_id = before_items.iter().find_map(|item| {
                    item.as_event()
                        .and_then(|event| event.event_id().map(ToString::to_string))
                });

                let sdk_reached_start = timeline
                    .paginate_backwards(20)
                    .await
                    .map_err(|error| format!("Could not reload room history: {error}"))?;

                let (items, _updates) = timeline.subscribe().await;
                let after_item_count = items.len();
                let after_oldest_event_id = items.iter().find_map(|item| {
                    item.as_event()
                        .and_then(|event| event.event_id().map(ToString::to_string))
                });
                let made_progress = after_item_count > before_item_count
                    || after_oldest_event_id != before_oldest_event_id;

                let renderable_count = items
                    .iter()
                    .filter_map(|item| {
                        timeline_item_to_json(
                            item.as_ref(),
                            own_user_id.as_deref(),
                            &receipt_profiles,
                        )
                    })
                    .count();

                if renderable_count >= 20 || sdk_reached_start {
                    break sdk_reached_start;
                }

                if !made_progress {
                    eprintln!(
                        "ASTRO: Room refresh pagination stalled after {after_item_count} SDK items; stopping safely"
                    );
                    break true;
                }

                if pagination_pages >= 5 {
                    eprintln!(
                        "ASTRO: Room refresh pagination reached its 5-page limit; leaving older history available"
                    );
                    break false;
                }
            };

            eprintln!(
                "ASTRO REFRESH TRACE: Pagination completed; reached_start={reached_start}"
            );

            // Cache refresh can leave member/profile details unavailable too.
            // Re-sync room members before serialising the refreshed snapshot.
            timeline.fetch_members().await;

            // Take a fresh snapshot after pagination and establish a new
            // Astro-side subscription for subsequent timeline updates.
            let (items, updates) = timeline.subscribe().await;

            eprintln!(
                "ASTRO REFRESH TRACE: SDK timeline snapshot contains {} items",
                items.len()
            );

            let messages: Vec<serde_json::Value> = items
                .iter()
                .filter_map(|item| {
                    timeline_item_to_json(item.as_ref(), own_user_id.as_deref(), &receipt_profiles)
                })
                .collect();

            eprintln!("ASTRO REFRESH TRACE: Serialized {} messages", messages.len());

            let json = serde_json::json!({
                "room_id": room_id,
                "messages": messages,
                "reached_start": reached_start
            })
            .to_string();

            Ok::<_, String>((json, Box::pin(updates) as TimelineUpdateStream, reached_start))
        })?;

        self.timeline_reached_start
            .lock()
            .map_err(|_| "Could not update room pagination state".to_string())?
            .insert(room_id.to_owned(), reached_start);

        // Replace only Astro's subscription. The SDK Timeline itself remains
        // in self.timelines and continues owning the existing cache state.
        self.timeline_update_streams
            .insert(room_id.to_owned(), update_stream);

        if let Ok(mut active_room) = self.active_timeline_room.lock() {
            *active_room = Some(room_id.to_owned());
        } else {
            eprintln!("ASTRO DEBUG: Could not restore active room after cache refresh");
        }

        eprintln!("ASTRO DEBUG: Refreshed existing room timeline after cache purge: {room_id}");

        Ok(json)
    }

    /// Load another batch of older messages from an existing room timeline.

    pub fn paginate_room_timeline_json(&self, room_id: &str) -> Result<String, String> {
        let own_user_id = self
            .client
            .as_ref()
            .and_then(|client| client.user_id())
            .map(ToString::to_string);

        let receipt_profiles = self
            .timeline_member_profiles
            .get(room_id)
            .cloned()
            .unwrap_or_default();

        let timeline = self
            .timelines
            .get(room_id)
            .ok_or_else(|| format!("No active timeline for room: {room_id}"))?;

        let already_reached_start = self
            .timeline_reached_start
            .lock()
            .map_err(|_| "Could not read room pagination state".to_string())?
            .get(room_id)
            .copied()
            .unwrap_or(false);

        if already_reached_start {
            return Ok(serde_json::json!({
                "room_id": room_id,
                "messages": [],
                "reached_start": true,
                "is_delta": true,
                "pagination_stalled": false
            })
            .to_string());
        }

        let (json, reached_start) = self.runtime.block_on(async {
            // Capture the oldest event and raw item count before pagination.
            // A page may contain only non-renderable Matrix events, so progress
            // is measured against the SDK timeline rather than visible rows.
            let (before_items, _before_updates) = timeline.subscribe().await;
            let before_item_count = before_items.len();
            let old_boundary_event_id = before_items.iter().find_map(|item| {
                item.as_event()
                    .and_then(|event| event.event_id().map(ToString::to_string))
            });

            // Keep UI-facing history pages deliberately small. Each page is
            // converted to JSON and materialised by QML, so large SDK pages
            // create noticeable main-thread work even though pagination itself
            // runs on the storage worker.
            let mut sdk_reached_start = timeline
                .paginate_backwards(8)
                .await
                .map_err(|error| format!("Could not load older room history: {error}"))?;

            let (mut items, _updates) = timeline.subscribe().await;
            let mut after_item_count = items.len();
            let mut after_oldest_event_id = items.iter().find_map(|item| {
                item.as_event()
                    .and_then(|event| event.event_id().map(ToString::to_string))
            });
            let mut made_progress = after_item_count > before_item_count
                || after_oldest_event_id != old_boundary_event_id;

            // The first live-timeline call can only advance lazy-pagination
            // bookkeeping and deliberately return false. The SDK expects the
            // next call to reach the shared event-cache paginator. Retry once
            // here so a single user gesture (and a search scan page) can cross
            // that internal boundary without requiring another scroll gesture.
            if !sdk_reached_start && !made_progress {
                tokio::task::yield_now().await;
                sdk_reached_start = timeline
                    .paginate_backwards(8)
                    .await
                    .map_err(|error| format!("Could not continue loading older room history: {error}"))?;
                let (retry_items, _retry_updates) = timeline.subscribe().await;
                items = retry_items;
                after_item_count = items.len();
                after_oldest_event_id = items.iter().find_map(|item| {
                    item.as_event()
                        .and_then(|event| event.event_id().map(ToString::to_string))
                });
                made_progress = after_item_count > before_item_count
                    || after_oldest_event_id != old_boundary_event_id;
            }
            // Keep a no-progress response distinct from the SDK's
            // definitive end-of-history signal. Pagination can be retried
            // later; only the SDK may mark this timeline exhausted.
            let pagination_stalled = !sdk_reached_start && !made_progress;
            let reached_start = sdk_reached_start;

            let boundary_index = old_boundary_event_id.as_ref().and_then(|boundary| {
                items.iter().position(|item| {
                    item.as_event()
                        .and_then(|event| event.event_id().map(ToString::to_string))
                        .as_deref() == Some(boundary.as_str())
                })
            });
            let is_delta = boundary_index.is_some();
            let new_item_count = boundary_index.unwrap_or(items.len());
            let messages: Vec<serde_json::Value> = items
                .iter()
                .take(new_item_count)
                .filter_map(|item| timeline_item_to_json(item.as_ref(), own_user_id.as_deref(), &receipt_profiles))
                .collect();

            if pagination_stalled {
                eprintln!(
                    "ASTRO: Older room pagination made no progress after {after_item_count} SDK items; keeping history available for retry"
                );
            }

            let json = serde_json::json!({
                "room_id": room_id,
                "messages": messages,
                "reached_start": reached_start,
                "is_delta": is_delta,
                "pagination_stalled": pagination_stalled
            })
            .to_string();

            Ok::<_, String>((json, reached_start))
        })?;

        self.timeline_reached_start
            .lock()
            .map_err(|_| "Could not update room pagination state".to_string())?
            .insert(room_id.to_owned(), reached_start);
        Ok(json)
    }

    /// Send a read receipt for the latest event in a room timeline.

    pub fn mark_room_as_read(
        &self,
        room_id: &str,
        send_public_receipt: bool,
    ) -> Result<bool, String> {
        let timeline = self
            .timelines
            .get(room_id)
            .ok_or_else(|| format!("No active timeline for room: {room_id}"))?;

        let receipt_type = if send_public_receipt {
            ReceiptType::Read
        } else {
            ReceiptType::ReadPrivate
        };
        self.runtime.block_on(async {
            timeline
                .mark_as_read(receipt_type)
                .await
                .map_err(|error| format!("Could not send read receipt: {error}"))
        })
    }

    /// Retry decryption for already-open room timelines after this device
    /// completes self-verification.
    ///
    /// A backup recovery key may arrive as an m.secret.send event after the
    /// SAS flow completes. Wait for the SDK to enable that existing backup,
    /// then fetch the backup keys for the timelines Astro already has loaded.
    /// Importing those keys causes the SDK event cache to re-decrypt matching
    /// events and publish the resulting timeline updates.
    ///
    /// This deliberately does not create a backup or change trust settings.

    pub(super) fn retry_loaded_room_decryption_after_self_verification(&self) {
        let Some(client) = self.client.as_ref().cloned() else {
            return;
        };

        let room_ids: Vec<String> = self.timelines.keys().cloned().collect();
        if room_ids.is_empty() {
            eprintln!(
                "ASTRO E2EE: Self-verification completed; no loaded room timelines need a backup-key retry"
            );
            return;
        }

        self.runtime.spawn(async move {
            let backups = client.encryption().backups();

            // The verified device may receive its recovery key shortly after
            // SAS completes. Subscribe to state changes instead of assuming
            // the secret-send event has already been processed.
            let backup_enabled = if backups.are_enabled().await {
                true
            } else {
                let mut states = backups.state_stream();

                // Close the small race where the recovery key is processed
                // between the initial are_enabled() check and subscription.
                if backups.are_enabled().await {
                    true
                } else {
                    tokio::time::timeout(Duration::from_secs(60), async {
                    while let Some(update) = states.next().await {
                        match update {
                            Ok(matrix_sdk::encryption::backups::BackupState::Enabled) => {
                                return true;
                            }
                            Ok(state) => {
                                eprintln!(
                                    "ASTRO E2EE: Waiting for recovery backup after self-verification; state={state:?}"
                                );
                            }
                            Err(error) => {
                                eprintln!(
                                    "ASTRO E2EE: Backup state stream reported an error while waiting for recovery: {error}"
                                );
                            }
                        }
                    }
                    false
                    })
                    .await
                    .unwrap_or(false)
                }
            };

            if !backup_enabled || !backups.are_enabled().await {
                eprintln!(
                    "ASTRO E2EE: No usable recovery backup became available within 60 seconds; leaving existing timeline events unchanged"
                );
                return;
            }

            eprintln!(
                "ASTRO E2EE: Recovery backup is enabled; retrying room-key downloads for {} loaded timeline(s)",
                room_ids.len()
            );

            for room_id in room_ids {
                let parsed_room_id = match matrix_sdk::ruma::RoomId::parse(&room_id) {
                    Ok(room_id) => room_id,
                    Err(error) => {
                        eprintln!(
                            "ASTRO E2EE: Skipping backup-key retry for invalid room ID {room_id}: {error}"
                        );
                        continue;
                    }
                };

                match backups.download_room_keys_for_room(&parsed_room_id).await {
                    Ok(()) => eprintln!(
                        "ASTRO E2EE: Requested backup room keys for {room_id}"
                    ),
                    Err(error) => eprintln!(
                        "ASTRO E2EE: Could not download backup room keys for {room_id}: {error}"
                    ),
                }
            }
        });
    }

    /// Drain timeline changes and report changed unread counts.

    pub fn poll_room_timeline_updates_json(&mut self) -> String {
        // A decline ends an outgoing one-to-one call for the caller. In a
        // group room it only rejects that invite; other participants remain.
        let declines: Vec<(String, String, String)> =
            self.notification_queue.drain_incoming_call_declines();
        if !declines.is_empty() {
            let client = self.client.as_ref().cloned();
            for (room_id, notification_event_id, sender) in declines {
                let Some((expected_event_id, recipients)) =
                    self.rtc_outgoing_call_notifications.get(&room_id).cloned()
                else {
                    continue;
                };
                if expected_event_id != notification_event_id
                    || !recipients.iter().any(|recipient| recipient == &sender)
                {
                    continue;
                }

                let Some(client) = client.as_ref() else {
                    continue;
                };
                let parsed_room_id = match matrix_sdk::ruma::RoomId::parse(&room_id) {
                    Ok(id) => id,
                    Err(_) => continue,
                };
                let is_one_to_one = self.runtime.block_on(async {
                    let Some(room) = client.get_room(&parsed_room_id) else {
                        return false;
                    };
                    let is_direct = room.is_direct().await.unwrap_or(false);
                    let has_two_members = room
                        .human_member_ids(RoomMemberships::JOIN)
                        .await
                        .map(|members| members.len() == 2)
                        .unwrap_or(false);
                    is_direct && has_two_members
                });

                if !is_one_to_one {
                    eprintln!(
                        "ASTRO RTC CALL: decline from {sender} in {room_id}; leaving group call active"
                    );
                    continue;
                }

                eprintln!(
                    "ASTRO RTC CALL: one-to-one call declined by {sender}; ending local call in {room_id}"
                );
                if let Err(error) = self.stop_rtc_audio(&room_id) {
                    eprintln!("ASTRO RTC CALL: could not close LiveKit after decline: {error}");
                }
                if let Err(error) = self.leave_rtc_room(&room_id) {
                    eprintln!(
                        "ASTRO RTC CALL: could not withdraw membership after decline: {error}"
                    );
                }
                self.rtc_outgoing_call_notifications.remove(&room_id);
            }
        }

        let own_user_id = self
            .client
            .as_ref()
            .and_then(|client| client.user_id())
            .map(ToString::to_string);

        let runtime = std::sync::Arc::clone(&self.runtime);
        let mut updates = Vec::new();

        // Reconcile the active room after reconnecting. Take a fresh
        // subscription and snapshot from the existing timeline, rather
        // than building a temporary timeline or paginating backwards.
        let pending_recoveries = self
            .pending_timeline_recovery
            .lock()
            .map(|mut queue| std::mem::take(&mut *queue))
            .unwrap_or_default();

        for room_id in pending_recoveries {
            let Some(timeline) = self.timelines.get(&room_id) else {
                eprintln!(
                    "ASTRO DEBUG: Cannot recover room timeline; no active timeline exists: {room_id}"
                );
                continue;
            };

            let receipt_profiles = self
                .timeline_member_profiles
                .get(&room_id)
                .cloned()
                .unwrap_or_default();

            let (items, update_stream) = runtime.block_on(timeline.subscribe());

            // Replace the old subscription with the fresh one. The
            // snapshot and stream now belong to the same subscription.
            self.timeline_update_streams.insert(
                room_id.clone(),
                Box::pin(update_stream) as TimelineUpdateStream,
            );

            let mut recovered_updates = 0usize;

            for item in items.iter() {
                if let Some(mut update) = timeline_item_update_to_json(
                    item.as_ref(),
                    own_user_id.as_deref(),
                    &receipt_profiles,
                ) {
                    update["room_id"] = serde_json::json!(room_id);
                    updates.push(update);
                    recovered_updates += 1;
                }
            }

            eprintln!(
                "ASTRO DEBUG: Room timeline snapshot recovery queued {recovered_updates} updates: {room_id}"
            );
        }

        let _runtime_guard = runtime.enter();

        // Drain several ready batches per room so a temporary backlog
        // does not accumulate faster than the 100 ms polling interval.
        const MAX_BATCHES_PER_ROOM: usize = 32;

        for (room_id, stream) in self.timeline_update_streams.iter_mut() {
            let receipt_profiles = self
                .timeline_member_profiles
                .get(room_id)
                .cloned()
                .unwrap_or_default();

            for _ in 0..MAX_BATCHES_PER_ROOM {
                let batch = match stream.next().now_or_never() {
                    Some(Some(batch)) => batch,
                    // No batch is ready, or this stream has ended.
                    _ => break,
                };

                for diff in batch {
                    match diff {
                        VectorDiff::PushBack { value }
                        | VectorDiff::PushFront { value }
                        | VectorDiff::Insert { value, .. }
                        | VectorDiff::Set { value, .. } => {
                            if let Some(mut update) = timeline_item_update_to_json(
                                value.as_ref(),
                                own_user_id.as_deref(),
                                &receipt_profiles,
                            ) {
                                update["room_id"] = serde_json::json!(room_id);
                                updates.push(update);
                            }
                        }

                        VectorDiff::Append { values } | VectorDiff::Reset { values } => {
                            // Reset contains the current vector snapshot.
                            // Apply its event updates and explicit redaction
                            // tombstones without treating absent rows as deleted:
                            // QML may also contain older paginated history.
                            for value in values.iter() {
                                if let Some(mut update) = timeline_item_update_to_json(
                                    value.as_ref(),
                                    own_user_id.as_deref(),
                                    &receipt_profiles,
                                ) {
                                    update["room_id"] = serde_json::json!(room_id);
                                    updates.push(update);
                                }
                            }
                        }

                        // Remove/Pop/Truncate/Clear describe changes to the
                        // SDK's bounded live window, not deletion of Matrix events.
                        // A real redaction arrives as Set and is handled above.
                        _ => {}
                    }
                }
            }
        }

        // Unread counts do not need to be scanned at the timeline's
        // 100 ms polling frequency. Check them once per second instead.
        let now = Instant::now();
        let should_check_unread = self.last_unread_check.map_or(true, |last| {
            now.duration_since(last) >= Duration::from_secs(1)
        });

        let mut unread_counts = Vec::new();
        let mut verification_events = Vec::new();
        let notification_events = self.notification_queue.drain_json();
        let incoming_call_events = self.notification_queue.drain_incoming_calls_json();

        // Move newly received requests into the manager so their SDK
        // handles remain available for later accept/cancel operations.
        let queued_requests = self
            .verification_requests
            .lock()
            .map(|mut queue| std::mem::take(&mut *queue))
            .unwrap_or_default();

        for pending in queued_requests {
            let key = format!("{}|{}", pending.user_id, pending.flow_id);

            if self.active_verification_requests.contains_key(&key) {
                continue;
            }

            verification_events.push(serde_json::json!({
                "user_id": pending.user_id,
                "flow_id": pending.flow_id,
                "room_id": pending.room_id,
                "is_outgoing": pending.is_outgoing,
                "is_self_verification": pending.request.is_self_verification()
            }));

            self.active_verification_requests.insert(key, pending);
        }

        // Collect SAS handles created by the asynchronous request watcher.
        let queued_sas = self
            .verification_sas_queue
            .lock()
            .map(|mut queue| std::mem::take(&mut *queue))
            .unwrap_or_default();

        for (key, sas) in queued_sas {
            self.active_verifications.insert(key, sas);
        }

        // Report only changed SAS states, avoiding repeated UI updates
        // at the 100 ms polling frequency.
        let active_sas: Vec<(String, SasVerification)> = self
            .active_verifications
            .iter()
            .map(|(key, sas)| (key.clone(), sas.clone()))
            .collect();

        let mut finished_verifications = Vec::new();
        let mut self_verification_completed = false;

        for (key, sas) in active_sas {
            let state = sas.state();

            let (state_name, is_finished) = match state {
                SasState::Created { .. } => ("created", false),
                SasState::Started { .. } => ("started", false),
                SasState::Accepted { .. } => ("accepted", false),
                SasState::KeysExchanged { .. } => ("keys_exchanged", false),
                SasState::Confirmed => ("confirmed", false),
                SasState::Done { .. } => ("done", true),
                SasState::Cancelled(_) => ("cancelled", true),
            };

            let emojis = sas.emoji().map(|items| {
                items
                    .iter()
                    .map(|emoji| {
                        serde_json::json!({
                            "symbol": emoji.symbol,
                            "description": emoji.description
                        })
                    })
                    .collect::<Vec<_>>()
            });

            let (user_id, flow_id) = key.split_once('|').unwrap_or(("", ""));

            let event = serde_json::json!({
                "type": "verification_state",
                "user_id": user_id,
                "flow_id": flow_id,
                "state": state_name,
                "emojis": emojis
            });

            let signature = event.to_string();

            if self.last_verification_states.get(&key) != Some(&signature) {
                self.last_verification_states.insert(key.clone(), signature);

                verification_events.push(event);
            }

            if is_finished {
                // Only a completed self-verification can make this device
                // eligible to receive the account's recovery key.
                if state_name == "done"
                    && self
                        .active_verification_requests
                        .get(&key)
                        .is_some_and(|pending| pending.request.is_self_verification())
                {
                    self_verification_completed = true;
                }

                finished_verifications.push(key);
            }
        }

        for key in finished_verifications {
            self.active_verifications.remove(&key);
            self.active_verification_requests.remove(&key);
            self.last_verification_states.remove(&key);
        }

        if self_verification_completed {
            self.retry_loaded_room_decryption_after_self_verification();
        }

        if should_check_unread {
            self.last_unread_check = Some(now);

            if let Some(client) = self.client.as_ref() {
                for room in client.joined_rooms() {
                    let room_id = room.room_id().to_string();
                    let server_counts = room.unread_notification_counts();
                    let unread = server_counts.notification_count;
                    let mentions = server_counts.highlight_count;
                    let counts = (unread, mentions);
                    if self.last_unread_counts.get(&room_id) != Some(&counts) {
                        self.last_unread_counts.insert(room_id.clone(), counts);

                        unread_counts.push(serde_json::json!({
                            "room_id": room_id,
                            "unread_count": unread,
                            "mention_count": mentions
                        }));
                    }
                }
            }
        }

        if updates.is_empty()
            && unread_counts.is_empty()
            && verification_events.is_empty()
            && notification_events.is_empty()
            && incoming_call_events.is_empty()
        {
            return serde_json::json!({
                "updates": []
            })
            .to_string();
        }

        serde_json::json!({
            "updates": updates,
            "unread_counts": unread_counts,
            "verification_requests": verification_events,
            "notifications": notification_events,
            "incoming_calls": incoming_call_events
        })
        .to_string()
    }
}
