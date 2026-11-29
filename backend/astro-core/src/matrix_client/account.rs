use super::*;

impl MatrixClientManager {
    pub fn cached_rooms_json(&self) -> Result<String, String> {
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        self.runtime.block_on(async {
            // Build the Matrix Space graph from the synchronised room state.
            let space_service = SpaceService::new(client.clone()).await;
            let _top_level_spaces = space_service.top_level_joined_spaces().await;

            let joined_rooms = client.joined_rooms();
            let mut room_entries = Vec::with_capacity(joined_rooms.len());

            // Compute authoritative top-level Space activity from every
            // joined descendant room. A Space room itself often has no
            // message timestamp, so sorting its own latest-event value is
            // insufficient.
            let mut top_level_space_activity: HashMap<String, u64> = HashMap::new();
            for joined_room in &joined_rooms {
                let timestamp: u64 = joined_room
                    .latest_event_timestamp()
                    .map(|value| value.get().into())
                    .unwrap_or(0);

                if timestamp == 0 {
                    continue;
                }

                let ancestors = space_service
                    .top_level_ancestors_of(joined_room.room_id())
                    .await;

                for space_id in ancestors {
                    let entry = top_level_space_activity
                        .entry(space_id.to_string())
                        .or_insert(0);
                    *entry = (*entry).max(timestamp);
                }
            }

            for room in joined_rooms {
                let info = room.clone_info();
                let room_id = room.room_id().to_string();

                let is_space = info.room_type() == Some(&RoomType::Space);
                let is_dm = !is_space && room.is_dm();
                // Use the room's current Matrix encryption state for the chat
                // header indicator. If state cannot be read, fail closed.
                let is_encrypted = room.latest_encryption_state().await
                    .map(|state| state.is_encrypted())
                    .unwrap_or(false);

                let kind = if is_space {
                    "space"
                } else if is_dm {
                    "dm"
                } else {
                    "room"
                };

                let (name, avatar_url, human_member_count) = if is_dm {
                    let members = room
                        .members_no_sync(RoomMemberships::JOIN)
                        .await
                        .unwrap_or_default();

                    let other_member = members
                        .iter()
                        .find(|member| Some(member.user_id()) != client.user_id());

                    let mut other_member_names: Vec<String> = members
                        .iter()
                        .filter(|member| Some(member.user_id()) != client.user_id())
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

                    let human_member_count = room
                        .human_member_ids(RoomMemberships::JOIN)
                        .await
                        .map(|members| members.len())
                        .unwrap_or(members.len());

                    let name = if other_member_names.len() > 1 {
                        format!(
                            "{} ({})",
                            other_member_names.iter().take(2).cloned().collect::<Vec<_>>().join("+"),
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

                    (name, avatar_url, human_member_count)
                } else {
                    let name = info
                        .name()
                        .map(str::to_owned)
                        .unwrap_or_else(|| room_id.clone());

                    let avatar_url = info.avatar_url().map(ToString::to_string);

                    (name, avatar_url, info.joined_members_count() as usize)
                };

                let parent_ids = space_service
                    .joined_parent_ids_of_child(room.room_id())
                    .await;

                let parents: Vec<String> = parent_ids.iter().map(ToString::to_string).collect();

                room_entries.push(serde_json::json!({
                    "room_id": room_id,
                    "kind": kind,
                    "is_encrypted": is_encrypted,
                    "name": name,
                    "topic": info.topic(),
                    "avatar_url": avatar_url,
                    "member_count": info.joined_members_count(),
                    "human_member_count": human_member_count,
                    "unread_count": room.unread_notification_counts().notification_count,
                    "mention_count": room.unread_notification_counts().highlight_count,
                    "last_activity": room.latest_event_timestamp().map(|timestamp| timestamp.get()),
                    "space_last_activity": top_level_space_activity
                        .get(&room_id)
                        .copied()
                        .unwrap_or(0),
                    "parent_space_ids": parents
                }));
            }

            Ok(serde_json::json!({
                "rooms": room_entries
            })
            .to_string())
        })
    }

    /// Retrieve the current Matrix account's user ID, display name and avatar URI.

    pub fn account_profile_json(&self) -> Result<String, String> {
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        let user_id = client
            .user_id()
            .ok_or_else(|| "Matrix user ID is unavailable".to_string())?
            .to_string();

        self.runtime.block_on(async {
            let account = client.account();
            let display_name = account
                .get_display_name()
                .await
                .map_err(|error| format!("Could not retrieve Matrix display name: {error}"))?;
            let avatar_url = account
                .get_avatar_url()
                .await
                .map_err(|error| format!("Could not retrieve Matrix avatar: {error}"))?;

            Ok(serde_json::json!({
                "user_id": user_id,
                "display_name": display_name,
                "avatar_url": avatar_url.map(|url| url.to_string())
            }).to_string())
        })
    }

    /// Update the current Matrix account's display name.

    pub fn set_account_display_name(&self, display_name: &str) -> Result<(), String> {
        let display_name = display_name.trim();
        if display_name.is_empty() {
            return Err("Display name must not be empty".into());
        }

        let client = self.client.as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        self.runtime.block_on(async {
            client.account().set_display_name(Some(display_name)).await
                .map_err(|error| format!("Could not update Matrix display name: {error}"))
        })
    }

    /// Upload and set the current Matrix account's avatar from a local image.

    pub fn upload_account_avatar(&self, file_path: &str, content_type: &str) -> Result<(), String> {
        const MAX_AVATAR_SIZE: u64 = 10 * 1024 * 1024;

        let path = Path::new(file_path);
        let metadata = fs::metadata(path)
            .map_err(|error| format!("Could not inspect selected profile picture: {error}"))?;

        if !metadata.is_file() || metadata.len() == 0 {
            return Err("Selected profile picture is empty or is not a regular file".into());
        }
        if metadata.len() > MAX_AVATAR_SIZE {
            return Err("Profile picture exceeds the 10 MiB upload limit".into());
        }

        let content_type: mime::Mime = content_type.parse()
            .map_err(|error| format!("Invalid profile picture MIME type: {error}"))?;
        if content_type.type_().as_str() != "image" {
            return Err("Please select an image for your profile picture".into());
        }

        let data = fs::read(path)
            .map_err(|error| format!("Could not read selected profile picture: {error}"))?;
        if data.is_empty() {
            return Err("Selected profile picture is empty".into());
        }

        let client = self.client.as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        self.runtime.block_on(async {
            client.account().upload_avatar(&content_type, data).await
                .map(|_| ())
                .map_err(|error| format!("Could not upload Matrix profile picture: {error}"))
        })
    }

    /// Remove the current Matrix account's avatar.

    pub fn remove_account_avatar(&self) -> Result<(), String> {
        let client = self.client.as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        self.runtime.block_on(async {
            client.account().set_avatar_url(None).await
                .map_err(|error| format!("Could not remove Matrix profile picture: {error}"))
        })
    }

    /// Retrieve all registered Matrix sessions and their encryption trust status.

    pub fn devices_json(&self) -> Result<String, String> {
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        self.runtime.block_on(async {
            let user_id = client
                .user_id()
                .ok_or_else(|| "Matrix user ID is unavailable".to_string())?;

            let current_device_id = client.device_id().map(ToString::to_string);

            let response = client
                .devices()
                .await
                .map_err(|error| format!("Could not retrieve Matrix devices: {error}"))?;

            let mut devices = Vec::with_capacity(response.devices.len());

            for session in response.devices {
                let device_id = session.device_id.to_string();

                let is_verified = client
                    .encryption()
                    .get_device(user_id, &session.device_id)
                    .await
                    .map_err(|error| {
                        format!(
                            "Could not retrieve encryption status for device {device_id}: {error}"
                        )
                    })?
                    .map(|device| device.is_verified());

                devices.push(serde_json::json!({
                    "device_id": device_id,
                    "display_name": session.display_name,
                    "is_current": current_device_id.as_deref() == Some(device_id.as_str()),
                    "is_verified": is_verified,
                    "last_seen_ts": session.last_seen_ts
                }));
            }

            Ok(serde_json::json!({
                "devices": devices
            })
            .to_string())
        })
    }

    /// Start the continuous Matrix sync task if it is not already running.

    pub fn rename_device(&self, device_id: &str, display_name: &str) -> Result<(), String> {
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        if device_id.trim().is_empty() {
            return Err("Device ID is empty".to_string());
        }

        let display_name = display_name.trim().to_owned();

        if display_name.is_empty() {
            return Err("Device name cannot be empty".to_string());
        }

        let device_id: matrix_sdk::ruma::OwnedDeviceId = device_id.into();

        self.runtime.block_on(async move {
            client
                .rename_device(&device_id, &display_name)
                .await
                .map(|_| ())
                .map_err(|error| format!("Could not rename Matrix device: {error}"))
        })
    }


    /// Discover whether the homeserver advertises OAuth account management
    /// with support for deleting a specific device.
    ///
    /// Returns:
    /// - Ok(Some(url)): open this URL to manage the selected device.
    /// - Ok(None): use the legacy Matrix UIAA deletion flow.
    /// - Err(message): discovery failed; do not guess a fallback route.

    pub fn device_management_url(
        &self,
        device_id: &str,
    ) -> Result<Option<String>, String> {
        use matrix_sdk::ruma::api::client::discovery::get_authorization_server_metadata::v1::{
            AccountManagementAction,
            AccountManagementActionData,
            DeviceDeleteData,
            Request,
        };

        let client = self.client.as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        if device_id.trim().is_empty() {
            return Err("Device ID is empty".to_string());
        }

        if client.device_id().map(|id| id.as_str()) == Some(device_id) {
            return Err("Astro cannot sign out the current device".to_string());
        }

        let device_id: matrix_sdk::ruma::OwnedDeviceId = device_id.into();

        self.runtime.block_on(async move {
            let response = match client.send(Request::new()).await {
                Ok(response) => response,
                Err(error) => {
                    // An unsupported endpoint means this is a legacy server.
                    if error.as_client_api_error()
                        .is_some_and(|api_error| api_error.is_endpoint_not_implemented())
                    {
                        return Ok(None);
                    }

                    return Err(format!(
                        "Could not discover homeserver account-management support: {error}"
                    ));
                }
            };

            let metadata = response.metadata.deserialize()
                .map_err(|error| format!(
                    "Could not read homeserver authorization metadata: {error}"
                ))?;

            // Only use the web-management route when device deletion is
            // explicitly advertised (stable or its recognised unstable alias).
            if !metadata.is_account_management_action_supported(
                &AccountManagementAction::DeviceDelete
            ) {
                return Ok(None);
            }

            let action = AccountManagementActionData::DeviceDelete(
                DeviceDeleteData::new(&device_id)
            );

            let url = metadata.account_management_url_with_action(action)
                .ok_or_else(|| {
                    "Homeserver advertises device deletion but has no account-management URL."
                        .to_string()
                })?;

            Ok(Some(url.to_string()))
        })
    }


    /// Sign out another registered Matrix device using UIAA password authentication.

    pub fn revoke_device(&self, device_id: &str, password: &str) -> Result<(), String> {
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        if device_id.trim().is_empty() {
            return Err("Device ID is empty".to_string());
        }

        if password.is_empty() {
            return Err("Account password is required".to_string());
        }

        if client.device_id().map(|id| id.as_str()) == Some(device_id) {
            return Err("Astro cannot sign out the current device".to_string());
        }

        let user_id = client
            .user_id()
            .ok_or_else(|| "Matrix user ID is unavailable".to_string())?
            .to_string();

        let device_id: matrix_sdk::ruma::OwnedDeviceId = device_id.into();
        let password = password.to_owned();

        self.runtime.block_on(async move {
            // Use the single-device DELETE endpoint.
            let request = delete_device::v3::Request::new(device_id.clone());

            // First request obtains the homeserver's UIAA challenge.
            match client.send(request).await {
                Ok(_) => Ok(()),
                Err(error) => {
                    let info = error
                        .as_uiaa_response()
                        .ok_or_else(|| format!("Could not start device sign-out: {error}"))?;

                    // Check whether a flow can be completed using the
                    // password stage and any stages already completed.
                    let password_flow_available = info.flows.iter().any(|flow| {
                        flow.stages
                            .iter()
                            .any(|stage| stage == &uiaa::AuthType::Password)
                            && flow.stages.iter().all(|stage| {
                                stage == &uiaa::AuthType::Password
                                    || info.completed.iter().any(|completed| completed == stage)
                            })
                    });

                    if !password_flow_available {
                        return Err("This homeserver requires an authentication method \
                             that Astro does not currently support for device sign-out."
                            .to_string());
                    }

                    let session = info.session.clone().ok_or_else(|| {
                        "The homeserver did not provide a UIAA session.".to_string()
                    })?;

                    let mut auth = uiaa::Password::new(
                        uiaa::UserIdentifier::Matrix(uiaa::MatrixUserIdentifier::new(user_id)),
                        password,
                    );

                    auth.session = Some(session);

                    let mut request = delete_device::v3::Request::new(device_id);

                    request.auth = Some(uiaa::AuthData::Password(auth));

                    client
                        .send(request)
                        .await
                        .map(|_| ())
                        .map_err(|error| format!("Could not sign out device: {error}"))
                }
            }
        })
    }

    /// Start an outgoing SAS-only verification with a registered device.

    pub fn request_device_verification(&self, device_id: &str) -> Result<(), String> {
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        let user_id = client
            .user_id()
            .ok_or_else(|| "Matrix user ID is unavailable".to_string())?
            .to_owned();

        let device_id = device_id.to_owned();
        let request_queue = Arc::clone(&self.verification_requests);
        let sas_queue = Arc::clone(&self.verification_sas_queue);

        self.runtime.block_on(async move {
            let response = client
                .devices()
                .await
                .map_err(|error| format!("Could not retrieve Matrix devices: {error}"))?;

            let session = response
                .devices
                .into_iter()
                .find(|session| session.device_id.as_str() == device_id.as_str())
                .ok_or_else(|| "Registered Matrix device not found".to_string())?;

            let device = client
                .encryption()
                .get_device(&user_id, &session.device_id)
                .await
                .map_err(|error| format!("Could not retrieve device encryption data: {error}"))?
                .ok_or_else(|| {
                    "This device has no encryption identity and cannot be verified".to_string()
                })?;

            let request = device
                .request_verification_with_methods(vec![VerificationMethod::SasV1])
                .await
                .map_err(|error| format!("Could not start device verification: {error}"))?;

            let flow_id = request.flow_id().to_owned();
            let key = format!("{}|{}", user_id, flow_id);

            let pending = PendingVerificationRequest {
                user_id: user_id.to_string(),
                flow_id,
                room_id: None,
                is_outgoing: true,
                request: request.clone(),
            };

            request_queue
                .lock()
                .map_err(|_| "Verification request queue is unavailable".to_string())?
                .push(pending);

            // Follow the Matrix SDK verification sequence: both devices start
            // SAS after the request reaches Ready. The SDK resolves simultaneous
            // starts and determines which side must accept the resulting SAS flow.
            let mut changes = request.changes();
            tokio::spawn(async move {
                while let Some(state) = changes.next().await {
                    match state {
                        VerificationRequestState::Ready { .. } => {
                            if let Err(error) = request.start_sas().await {
                                eprintln!(
                                    "Astro: could not start outgoing SAS verification for {}: {}",
                                    key, error
                                );
                                break;
                            }
                        }
                        VerificationRequestState::Transitioned { verification } => {
                            if let Verification::SasV1(sas) = verification {
                                if let Err(error) = sas.accept().await {
                                    eprintln!(
                                        "Astro: could not accept outgoing SAS verification for {}: {}",
                                        key, error
                                    );
                                    break;
                                }

                                if let Ok(mut queue) = sas_queue.lock() {
                                    queue.push((key.clone(), sas));
                                }
                            }
                            break;
                        }
                        VerificationRequestState::Done
                        | VerificationRequestState::Cancelled(_) => break,
                        _ => {}
                    }
                }
            });

            Ok(())
        })
    }

    /// Accept an incoming verification request and negotiate SAS.

    pub fn accept_verification_request(&self, user_id: &str, flow_id: &str) -> Result<(), String> {
        let key = format!("{user_id}|{flow_id}");

        let request = self
            .active_verification_requests
            .get(&key)
            .map(|pending| pending.request.clone())
            .ok_or_else(|| "Verification request not found".to_string())?;

        let sas_queue = Arc::clone(&self.verification_sas_queue);

        self.runtime.block_on(async move {
            request
                .accept_with_methods(vec![VerificationMethod::SasV1])
                .await
                .map_err(|error| format!("Could not accept verification request: {error}"))?;

            // Wait for both devices to be ready before negotiating SAS.
            let mut changes = request.changes();

            tokio::spawn(async move {
                while let Some(state) = changes.next().await {
                    match state {
                        VerificationRequestState::Ready { .. } => {
                            if let Err(error) = request.start_sas().await {
                                eprintln!(
                                    "Astro: could not start incoming SAS verification for {}: {}",
                                    key, error
                                );
                                break;
                            }
                        }
                        VerificationRequestState::Transitioned { verification } => {
                            if let Verification::SasV1(sas) = verification {
                                if let Err(error) = sas.accept().await {
                                    eprintln!(
                                        "Astro: could not accept incoming SAS verification for {}: {}",
                                        key, error
                                    );
                                    break;
                                }

                                if let Ok(mut queue) = sas_queue.lock() {
                                    queue.push((key.clone(), sas));
                                }
                            }
                            break;
                        }
                        VerificationRequestState::Done
                        | VerificationRequestState::Cancelled(_) => break,
                        _ => {}
                    }
                }
            });

            Ok(())
        })
    }

    /// Cancel an incoming verification request or active SAS flow.

    pub fn cancel_verification_request(
        &mut self,
        user_id: &str,
        flow_id: &str,
    ) -> Result<(), String> {
        let key = format!("{user_id}|{flow_id}");

        if let Some(sas) = self.active_verifications.get(&key).cloned() {
            self.runtime.block_on(async {
                sas.cancel()
                    .await
                    .map_err(|error| format!("Could not cancel verification: {error}"))
            })?;
        } else if let Some(pending) = self.active_verification_requests.get(&key) {
            let request = pending.request.clone();

            self.runtime.block_on(async {
                request
                    .cancel()
                    .await
                    .map_err(|error| format!("Could not cancel verification request: {error}"))
            })?;
        } else {
            return Err("Verification request not found".into());
        }

        self.active_verifications.remove(&key);
        self.active_verification_requests.remove(&key);
        self.last_verification_states.remove(&key);

        Ok(())
    }

    /// Confirm that the displayed SAS emoji match the other device.

    pub fn confirm_verification(&self, user_id: &str, flow_id: &str) -> Result<(), String> {
        let key = format!("{user_id}|{flow_id}");

        let sas = self
            .active_verifications
            .get(&key)
            .cloned()
            .ok_or_else(|| "Active SAS verification not found".to_string())?;

        self.runtime.block_on(async {
            sas.confirm()
                .await
                .map_err(|error| format!("Could not confirm verification: {error}"))
        })
    }

    /// Reject the SAS exchange because the emoji do not match.

    pub fn mismatch_verification(&self, user_id: &str, flow_id: &str) -> Result<(), String> {
        let key = format!("{user_id}|{flow_id}");

        let sas = self
            .active_verifications
            .get(&key)
            .cloned()
            .ok_or_else(|| "Active SAS verification not found".to_string())?;

        self.runtime.block_on(async {
            sas.mismatch()
                .await
                .map_err(|error| format!("Could not reject verification: {error}"))
        })
    }

    /// Send a plain-text message to a Matrix room.
    ///
    /// The Matrix SDK handles encryption automatically for encrypted rooms.
}
