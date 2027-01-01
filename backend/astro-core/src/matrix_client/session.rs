use super::*;

/// Build a useful, privacy-conscious Matrix device label. Device names are
/// visible to a user's other sessions, so never include hostnames, usernames,
/// serial numbers, or other per-installation identifiers.
fn matrix_device_display_name() -> String {
    let device_tree_model = std::fs::read_to_string("/sys/firmware/devicetree/base/model")
        .ok()
        .map(|value| value.trim_matches(char::from(0)).trim().to_owned())
        .filter(|value| !value.is_empty());

    let os_name = std::fs::read_to_string("/etc/os-release")
        .ok()
        .and_then(|contents| {
            contents.lines().find_map(|line| {
                line.strip_prefix("PRETTY_NAME=")
                    .map(|value| value.trim_matches('"').to_owned())
            })
        })
        .filter(|value| !value.is_empty())
        .unwrap_or_else(|| format!("{} {}", std::env::consts::OS, std::env::consts::ARCH));

    match device_tree_model {
        Some(model) => {
            let platform = if std::path::Path::new("/etc/device-info").exists() {
                "Ubuntu Touch"
            } else {
                "Linux"
            };
            format!("Astro on {platform} ({model})")
        }
        None => format!("Astro on {os_name} (PC)"),
    }
}

impl MatrixClientManager {
    pub(super) fn create(
        database_path: &Path,
        passphrase: &str,
        homeserver: &str,
        session_path: PathBuf,
        only_send_to_verified_users: bool,
    ) -> Result<Self, String> {
        validate_homeserver_url(homeserver)?;

        eprintln!("ASTRO DEBUG: Creating Tokio runtime");

        let runtime = Builder::new_multi_thread()
            .enable_all()
            .build()
            .map_err(|e| format!("Could not create Tokio runtime: {e}"))?;

        eprintln!("ASTRO DEBUG: Tokio runtime created");

        let config =
            SqliteStoreConfig::with_low_memory_config(database_path).passphrase(Some(passphrase));

        eprintln!("ASTRO DEBUG: Starting Matrix client build");

        let client = runtime.block_on(async {
            Client::builder()
                .homeserver_url(homeserver)
                .handle_refresh_tokens()
                // Outgoing room-key sharing follows the user's privacy preference.
                // OnlyTrustedDevices is intentionally stricter than identity-based
                // sharing and requires interactive trust for other users.
                .with_room_key_recipient_strategy(if only_send_to_verified_users {
                    CollectStrategy::OnlyTrustedDevices
                } else {
                    CollectStrategy::IdentityBasedStrategy
                })
                .with_decryption_settings(DecryptionSettings {
                    sender_device_trust_requirement: TrustRequirement::Untrusted,
                })
                // Establish a cross-signing identity when the Matrix SDK can
                // do so after login. This lets Astro's device-verification
                // policy use the account's cryptographic identity instead of
                // leaving new accounts permanently without one.
                //
                // Keep automatic backup creation disabled: recovery and
                // Secret Storage setup must remain an explicit user-controlled
                // step, rather than silently creating recovery material.
                .with_encryption_settings(EncryptionSettings {
                    auto_enable_cross_signing: true,
                    backup_download_strategy: BackupDownloadStrategy::AfterDecryptionFailure,
                    auto_enable_backups: false,
                })
                .sqlite_store_with_config_and_cache_path(config, Some(database_path))
                .build()
                .await
                .map_err(|e| format!("Could not create Matrix client: {e}"))
        })?;

        eprintln!("ASTRO DEBUG: Matrix client build completed");

        let utd_hook = runtime.block_on(async {
            let mut hook =
                UtdHookManager::new(Arc::new(AstroUnableToDecryptLogger), client.clone())
                    .with_max_delay(Duration::from_secs(15));

            if let Err(error) = hook.reload_from_store().await {
                eprintln!("ASTRO E2EE UTD: could not restore diagnostic history: {error}");
            }

            Arc::new(hook)
        });

        // Incoming verification requests are collected here and delivered
        // to the UI through Astro's existing polling path.
        let verification_requests = Arc::new(Mutex::new(Vec::<PendingVerificationRequest>::new()));

        let to_device_queue = Arc::clone(&verification_requests);

        client.add_event_handler(
            move |event: ToDeviceKeyVerificationRequestEvent, client: Client| {
                let queue = Arc::clone(&to_device_queue);

                async move {
                    if let Some(request) = client
                        .encryption()
                        .get_verification_request(&event.sender, &event.content.transaction_id)
                        .await
                    {
                        let pending = PendingVerificationRequest {
                            user_id: event.sender.to_string(),
                            flow_id: event.content.transaction_id.to_string(),
                            room_id: None,
                            is_outgoing: false,
                            request,
                        };

                        if let Ok(mut queue) = queue.lock() {
                            queue.push(pending);
                        }
                    }
                }
            },
        );

        let room_queue = Arc::clone(&verification_requests);

        client.add_event_handler(
            move |event: OriginalSyncRoomMessageEvent, room: Room, client: Client| {
                let queue = Arc::clone(&room_queue);

                async move {
                    if !matches!(&event.content.msgtype, MessageType::VerificationRequest(_)) {
                        return;
                    }

                    if let Some(request) = client
                        .encryption()
                        .get_verification_request(&event.sender, &event.event_id)
                        .await
                    {
                        let pending = PendingVerificationRequest {
                            user_id: event.sender.to_string(),
                            flow_id: event.event_id.to_string(),
                            room_id: Some(room.room_id().to_string()),
                            is_outgoing: false,
                            request,
                        };

                        if let Ok(mut queue) = queue.lock() {
                            queue.push(pending);
                        }
                    }
                }
            },
        );

        // Watch the SDK's structured authentication events. Do not infer session
        // expiry from arbitrary HTTP 401s: only UnknownToken after refresh failure
        // moves this account into a re-authentication state.
        let session_auth_state = Arc::new(AtomicU8::new(0));
        let mut session_changes = client.subscribe_to_session_changes();
        let session_auth_state_for_task = Arc::clone(&session_auth_state);
        let session_change_task = runtime.spawn(async move {
            loop {
                match session_changes.recv().await {
                    Ok(SessionChange::UnknownToken(unknown_token)) => {
                        let state = if unknown_token.soft_logout { 1 } else { 2 };
                        session_auth_state_for_task.store(state, Ordering::Release);
                        eprintln!(
                            "ASTRO_SESSION: homeserver rejected session token; soft_logout={}",
                            unknown_token.soft_logout
                        );
                    }
                    Ok(SessionChange::TokensRefreshed) => {
                        session_auth_state_for_task.store(0, Ordering::Release);
                        eprintln!("ASTRO_SESSION: access token refreshed successfully");
                    }
                    Err(tokio::sync::broadcast::error::RecvError::Lagged(skipped)) => {
                        eprintln!("ASTRO_SESSION: auth event watcher lagged; skipped {skipped} events");
                    }
                    Err(tokio::sync::broadcast::error::RecvError::Closed) => break,
                }
            }
        });

        let notification_queue = NotificationQueue::default();
        register_notification_handler(&client, notification_queue.clone());
        register_incoming_call_handler(&client, notification_queue.clone());

        Ok(Self {
            timelines: HashMap::new(),
            timeline_update_streams: HashMap::new(),
            timeline_member_profiles: HashMap::new(),
            timeline_reached_start: Arc::new(Mutex::new(HashMap::new())),
            last_unread_counts: HashMap::new(),
            last_unread_check: None,
            verification_requests,
            notification_queue,
            active_verification_requests: HashMap::new(),
            verification_sas_queue: Arc::new(Mutex::new(Vec::new())),
            active_verifications: HashMap::new(),
            last_verification_states: HashMap::new(),
            typing_tasks: HashMap::new(),
            typing_users: Arc::new(Mutex::new(HashMap::new())),
            client: Some(client),
            utd_hook,
            rtc_livekit_audio_sessions: HashMap::new(),
            rtc_pending_screenshare_stops: HashMap::new(),
            rtc_remote_video_frames: Arc::new(Mutex::new(VecDeque::new())),
            rtc_remote_video_tasks: HashMap::new(),
            rtc_remote_audio_frames: Arc::new(Mutex::new(VecDeque::new())),
            rtc_remote_audio_tasks: HashMap::new(),
            rtc_participant_profiles: HashMap::new(),
            rtc_last_snapshots: HashMap::new(),
            rtc_local_memberships: HashMap::new(),
            rtc_outgoing_call_notifications: HashMap::new(),
            rtc_modern_memberships: HashMap::new(),
            rtc_e2ee_sessions: HashMap::new(),
            rtc_livekit_services: HashMap::new(),
            rtc_modern_renewals: Arc::new(Mutex::new(HashMap::new())),
            rtc_renewals: Arc::new(Mutex::new(HashMap::new())),
            runtime: std::sync::Arc::new(runtime),
            session_auth_state,
            session_change_task: Some(session_change_task),
            restore_task: None,
            session_path,
            sync_task: None,
            initial_sync_complete: Arc::new(AtomicBool::new(false)),
            rtc_sticky_task: None,
            active_timeline_room: Arc::new(Mutex::new(None)),
            pending_timeline_recovery: Arc::new(Mutex::new(Vec::new())),
        })
    }

    pub(super) fn configure_session_callbacks(
        &self,
        passphrase: &str,
        homeserver: &str,
        store_id: Option<String>,
    ) -> Result<(), String> {
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        let reload_path = self.session_path.clone();
        let reload_passphrase = passphrase.to_owned();

        let save_path = self.session_path.clone();
        let save_passphrase = passphrase.to_owned();
        let homeserver = homeserver.to_owned();

        client
            .set_session_callbacks(
                Box::new(move |_client: Client| {
                    eprintln!("ASTRO_SESSION: refresh callback requested saved tokens");
                    let saved = match load_session(&reload_path, &reload_passphrase) {
                        Ok(Some(saved)) => saved,
                        Ok(None) => {
                            eprintln!("ASTRO_SESSION: refresh callback found no saved session");
                            return Err(Box::new(std::io::Error::new(
                                std::io::ErrorKind::NotFound,
                                "No saved Matrix session is available",
                            )));
                        }
                        Err(error) => {
                            eprintln!("ASTRO_SESSION: refresh callback could not load session: {error}");
                            return Err(Box::new(std::io::Error::other(error)));
                        }
                    };
                    eprintln!(
                        "ASTRO_SESSION: refresh callback loaded user_id={} device_id={} has_refresh_token={}",
                        saved.session.meta.user_id,
                        saved.session.meta.device_id,
                        saved.session.tokens.refresh_token.is_some()
                    );
                    Ok(saved.session.tokens)
                }),
                Box::new(move |client: Client| {
                    let session = client.matrix_auth().session().ok_or_else(|| {
                        eprintln!("ASTRO_SESSION: refresh callback has no active session to persist");
                        std::io::Error::other("No active Matrix session to persist")
                    })?;
                    eprintln!(
                        "ASTRO_SESSION: persisting refreshed session user_id={} device_id={} has_refresh_token={}",
                        session.meta.user_id,
                        session.meta.device_id,
                        session.tokens.refresh_token.is_some()
                    );

                    if let Err(error) = save_session(
                        &save_path,
                        &save_passphrase,
                        &homeserver,
                        store_id.as_deref(),
                        &session,
                    ) {
                        eprintln!("ASTRO_SESSION: failed to persist refreshed session: {error}");
                        return Err(Box::new(std::io::Error::other(error)));
                    }

                    eprintln!("ASTRO_SESSION: refreshed session persisted successfully");
                    Ok(())
                }),
            )
            .map_err(|error| format!("Could not configure Matrix session callbacks: {error}"))
    }

    pub fn login(
        database_path: &Path,
        passphrase: &str,
        homeserver: &str,
        username: &str,
        password: &str,
        only_send_to_verified_users: bool,
    ) -> Result<Self, String> {
        validate_homeserver_url(homeserver)?;

        eprintln!("ASTRO DEBUG: Starting Matrix login");

        // Every new login gets a separate SDK store and device identity.
        let (store_id, store_path) = create_new_store(database_path)?;

        eprintln!("ASTRO DEBUG: Created a new Matrix store");

        let session_path = database_path.join("astro-session.bin");

        let manager = Self::create(
            &store_path,
            passphrase,
            homeserver,
            session_path,
            only_send_to_verified_users,
        )?;

        manager.configure_session_callbacks(passphrase, homeserver, Some(store_id.clone()))?;

        eprintln!("ASTRO DEBUG: Matrix client created for login");

        let client = manager.client.as_ref().unwrap();

        let login_result = manager.runtime.block_on(async {
            eprintln!("ASTRO DEBUG: Sending Matrix login request");

            client
                .matrix_auth()
                .login_username(username, password)
                .initial_device_display_name(&matrix_device_display_name())
                .request_refresh_token()
                .send()
                .await
        });

        match login_result {
            Ok(response) => {
                eprintln!("ASTRO DEBUG: Matrix login request completed");

                // Do not log the response: it may contain session credentials.
                drop(response);
            }
            Err(error) => {
                eprintln!("ASTRO DEBUG: Matrix login request returned an error: {error}");
                return Err(format!("Matrix login failed: {error}"));
            }
        }

        let session = client
            .matrix_auth()
            .session()
            .ok_or_else(|| "Matrix login returned no session".to_string())?;

        // Device IDs are not credentials, and are essential when diagnosing
        // a session that authenticates successfully but is absent from /devices.
        eprintln!(
            "ASTRO_MATRIX_DEVICE: login session user_id={} device_id={}",
            session.meta.user_id,
            session.meta.device_id
        );

        eprintln!("ASTRO DEBUG: Matrix session obtained");

        manager.runtime.block_on(async {
            save_session(
                &manager.session_path,
                passphrase,
                homeserver,
                Some(&store_id),
                &session,
            )
        })?;

        eprintln!("ASTRO DEBUG: Matrix session saved");

        eprintln!("ASTRO DEBUG: Matrix login completed successfully");

        Ok(manager)
    }

    /// Re-authenticate an account after the SDK reports an invalid session token.
    /// Soft logout reuses the existing device ID and crypto store. Hard logout
    /// creates a new device and a fresh store; the old store is deliberately retained
    /// as an inert recovery copy and is never attached to the new device.
    pub fn reauthenticate(
        &self,
        database_path: &Path,
        passphrase: &str,
        password: &str,
        only_send_to_verified_users: bool,
    ) -> Result<(Self, Option<PathBuf>), String> {
        let auth_state = self.session_auth_state();
        if auth_state == 0 {
            return Err("This Matrix account does not currently require re-authentication".into());
        }

        let session_path = database_path.join("astro-session.bin");
        let saved = load_session(&session_path, passphrase)?
            .ok_or_else(|| "No saved Matrix session is available for re-authentication".to_string())?;
        let soft_logout = auth_state == 1;
        let invalidated_store_path = if soft_logout {
            None
        } else {
            saved.store_id.as_deref().map(|id| database_path.join("matrix-stores").join(id))
        };
        let username = saved.session.meta.user_id.to_string();
        let homeserver = saved.homeserver.clone();

        let (store_id, store_path, device_id) = if soft_logout {
            let path = match saved.store_id.as_deref() {
                Some(id) => database_path.join("matrix-stores").join(id),
                None => database_path.to_path_buf(),
            };
            if !path.is_dir() {
                return Err("The existing Matrix encryption store is missing; refusing to reuse this device ID".into());
            }
            (saved.store_id.clone(), path, Some(saved.session.meta.device_id.to_string()))
        } else {
            let (id, path) = create_new_store(database_path)?;
            (Some(id), path, None)
        };

        let manager = Self::create(
            &store_path,
            passphrase,
            &homeserver,
            session_path,
            only_send_to_verified_users,
        )?;
        manager.configure_session_callbacks(passphrase, &homeserver, store_id.clone())?;

        let client = manager.client.as_ref().ok_or_else(|| "Matrix client is unavailable".to_string())?;
        let login_result = manager.runtime.block_on(async {
            let mut login = client
                .matrix_auth()
                .login_username(&username, password)
                .initial_device_display_name(&matrix_device_display_name())
                .request_refresh_token();
            if let Some(device_id) = device_id.as_deref() {
                login = login.device_id(device_id);
            }
            login.send().await
        });

        if let Err(error) = login_result {
            return Err(format!("Matrix re-login failed: {error}"));
        }

        let session = client.matrix_auth().session()
            .ok_or_else(|| "Matrix re-login returned no session".to_string())?;
        if session.meta.user_id.to_string() != username {
            return Err("The credentials authenticated a different Matrix account; the saved account was not replaced".into());
        }
        if soft_logout && session.meta.device_id.to_string() != saved.session.meta.device_id.to_string() {
            return Err("The homeserver did not restore the existing device ID; refusing to attach the old encryption store to a different device".into());
        }
        if !soft_logout && session.meta.device_id.to_string() == saved.session.meta.device_id.to_string() {
            return Err("The homeserver reused the invalidated device ID; refusing to attach a fresh encryption store to it".into());
        }

        save_session(
            &manager.session_path,
            passphrase,
            &homeserver,
            store_id.as_deref(),
            &session,
        )?;

        eprintln!(
            "ASTRO_SESSION: re-authenticated account user_id={} device_id={} soft_logout={}",
            session.meta.user_id, session.meta.device_id, soft_logout
        );
        Ok((manager, invalidated_store_path))
    }

    pub fn restore(
        database_path: &Path,
        passphrase: &str,
        only_send_to_verified_users: bool,
    ) -> Result<Option<Self>, String> {
        eprintln!("ASTRO DEBUG: Checking for saved Matrix session");

        let session_path = database_path.join("astro-session.bin");

        let saved = load_session(&session_path, passphrase)?;

        let Some(saved) = saved else {
            eprintln!("ASTRO DEBUG: No saved Matrix session found");
            return Ok(None);
        };

        eprintln!("ASTRO DEBUG: Saved Matrix session found");
        eprintln!(
            "ASTRO_SESSION: restoring saved session user_id={} device_id={} has_refresh_token={}",
            saved.session.meta.user_id,
            saved.session.meta.device_id,
            saved.session.tokens.refresh_token.is_some()
        );

        // Version 2 sessions use the original database path.
        // Version 3 sessions use their own isolated store directory.
        let store_path = match saved.store_id.as_deref() {
            Some(store_id) => {
                let path = database_path.join("matrix-stores").join(store_id);

                if !path.is_dir() {
                    return Err("The Matrix store associated with this session is missing".into());
                }

                path
            }
            None => database_path.to_path_buf(),
        };

        let saved_store_id = saved.store_id.clone();
        let saved_homeserver = saved.homeserver.clone();

        let mut manager = Self::create(
            &store_path,
            passphrase,
            &saved.homeserver,
            session_path,
            only_send_to_verified_users,
        )?;

        manager.configure_session_callbacks(
            passphrase,
            &saved_homeserver,
            saved_store_id.clone(),
        )?;

        eprintln!("ASTRO DEBUG: Scheduling asynchronous Matrix session restore");

        let client = manager.client.as_ref().unwrap().clone();
        let runtime = std::sync::Arc::clone(&manager.runtime);
        manager.restore_task = Some(runtime.spawn(async move {
            client
                .matrix_auth()
                .restore_session(saved.session, RoomLoadSettings::default())
                .await
                .map_err(|error| format!("Could not restore Matrix session: {error}"))
        }));

        Ok(Some(manager))
    }

    pub fn poll_restore(&mut self) -> Result<bool, String> {
        let Some(task) = self.restore_task.as_ref() else {
            return Ok(true);
        };

        if !task.is_finished() {
            return Ok(false);
        }

        let task = self.restore_task.take().unwrap();
        match self.runtime.block_on(task) {
            Ok(Ok(())) => {
                eprintln!("ASTRO DEBUG: Matrix session restore completed");
                Ok(true)
            }
            Ok(Err(error)) => Err(error),
            Err(error) => Err(format!("Matrix session restore task failed: {error}")),
        }
    }

    pub fn logout(&mut self) -> Result<(), String> {
        eprintln!("ASTRO DEBUG: Starting Matrix logout");
        for (_, task) in self.typing_tasks.drain() {
            task.abort();
        }
        if let Ok(mut users) = self.typing_users.lock() {
            users.clear();
        }

        // Stop MatrixRTC sticky-event syncing before logging out.
        if let Some(task) = self.rtc_sticky_task.take() {
            task.stop();
        }

        // Stop continuous syncing before logging out.

        if let Some(task) = self.sync_task.take() {
            task.stop();
        }

        let active_rtc_rooms: Vec<String> =
            self.rtc_livekit_audio_sessions.keys().cloned().collect();
        for room_id in active_rtc_rooms {
            if let Err(error) = self.stop_rtc_audio(&room_id) {
                eprintln!(
                    "ASTRO DEBUG: Could not close LiveKit room {room_id} during logout: {error}"
                );
            }
        }

        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        self.runtime.block_on(async {
            client
                .logout()
                .await
                .map_err(|e| format!("Matrix logout failed: {e}"))
        })?;

        eprintln!("ASTRO DEBUG: Server logout completed");

        // Remove the saved login, but retain the encrypted SDK store.
        delete_session(&self.session_path)?;

        eprintln!("ASTRO DEBUG: Saved Matrix session deleted");

        // Destroy the client while its Tokio runtime is active.
        let _runtime_guard = self.runtime.enter();

        self.timeline_update_streams.clear();
        self.timelines.clear();

        if let Ok(mut active_room) = self.active_timeline_room.lock() {
            *active_room = None;
        }

        if let Ok(mut pending) = self.pending_timeline_recovery.lock() {
            pending.clear();
        }
        self.rtc_participant_profiles.clear();
        self.rtc_last_snapshots.clear();
        self.rtc_local_memberships.clear();
        self.rtc_modern_memberships.clear();
        self.rtc_e2ee_sessions.clear();
        self.rtc_livekit_services.clear();
        if let Ok(mut renewals) = self.rtc_renewals.lock() {
            renewals.clear();
        }

        drop(self.client.take());

        eprintln!("ASTRO DEBUG: Matrix client destroyed");

        Ok(())
    }

    pub fn client(&self) -> &Client {
        self.client.as_ref().unwrap()
    }
}
