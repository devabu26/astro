use super::*;

use matrix_sdk::ruma::api::client::room::{
    create_room::v3::{CreationContent, Request as CreateRoomRequest, RoomPreset},
    Visibility,
};

async fn fetch_profile_fields(client: &Client, user_id: &str) -> Result<(Option<String>, Option<String>, Option<String>), String> {
    let mut url = client.homeserver();
    {
        let mut segments = url.path_segments_mut()
            .map_err(|_| "Matrix homeserver URL cannot be used for profile requests".to_string())?;
        segments.pop_if_empty();
        segments.extend(["_matrix", "client", "v3", "profile", user_id]);
    }

    let response = client.http_client().raw().get(url).send().await
        .map_err(|error| format!("Could not retrieve Matrix user profile: {error}"))?;
    if response.status().as_u16() == 403 || response.status().as_u16() == 404 {
        return Ok((None, None, None));
    }
    if !response.status().is_success() {
        return Err(format!("Matrix profile request failed with HTTP {}", response.status()));
    }

    let body = response.bytes().await
        .map_err(|error| format!("Could not read Matrix user profile: {error}"))?;
    let profile: serde_json::Value = serde_json::from_slice(&body)
        .map_err(|error| format!("Could not parse Matrix user profile: {error}"))?;
    let field = |key: &str| profile.get(key)
        .and_then(serde_json::Value::as_str)
        .map(str::trim)
        .filter(|value| !value.is_empty())
        .map(str::to_owned);
    Ok((
        field("madabu.astro.pronouns").or_else(|| field("m.pronouns")),
        field("madabu.astro.description"),
        field("m.tz")
    ))
}

impl MatrixClientManager {
    /// Create an empty Matrix Space, optionally nesting it under an existing Space
    /// and uploading a local avatar image.
    pub fn create_space(
        &self,
        name: &str,
        topic: &str,
        parent_space_id: &str,
        is_public: bool,
        avatar_path: &str,
    ) -> Result<String, String> {
        let name = name.trim();
        if name.is_empty() {
            return Err("Space name must not be empty".into());
        }
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;
        let parent_id = if parent_space_id.trim().is_empty() {
            None
        } else {
            Some(
                matrix_sdk::ruma::OwnedRoomId::try_from(parent_space_id.trim())
                    .map_err(|error| format!("Invalid parent Space ID: {error}"))?,
            )
        };

        let mut request = CreateRoomRequest::new();
        request.name = Some(name.to_owned());
        let topic = topic.trim();
        if !topic.is_empty() {
            request.topic = Some(topic.to_owned());
        }
        request.visibility = if is_public {
            Visibility::Public
        } else {
            Visibility::Private
        };
        request.preset = Some(if is_public {
            RoomPreset::PublicChat
        } else {
            RoomPreset::PrivateChat
        });
        request.creation_content = Some(
            serde_json::from_str::<matrix_sdk::ruma::serde::Raw<CreationContent>>(
                r#"{"type":"m.space"}"#,
            )
            .map_err(|error| format!("Could not prepare Space creation: {error}"))?,
        );

        let room = self.runtime.block_on(async {
            client
                .create_room(request)
                .await
                .map_err(|error| format!("Could not create Matrix Space: {error}"))
        })?;
        let room_id = room.room_id().to_string();

        if let Some(parent_id) = parent_id {
            let service = self
                .runtime
                .block_on(matrix_sdk_ui::spaces::SpaceService::new(client.clone()));
            if let Err(error) = self.runtime.block_on(async {
                service
                    .add_child_to_space(room.room_id().to_owned(), parent_id)
                    .await
            }) {
                tracing::warn!(room_id = %room_id, error = %error, "Space created but parent relationship could not be established");
                return Err(format!("Space was created ({room_id}), but it could not be added to the selected parent Space: {error}"));
            }
        }

        if !avatar_path.trim().is_empty() {
            let path = Path::new(avatar_path.trim());
            let metadata = fs::metadata(path).map_err(|error| {
                format!(
                    "Space was created ({room_id}), but its avatar could not be inspected: {error}"
                )
            })?;
            if !metadata.is_file() || metadata.len() == 0 || metadata.len() > 10 * 1024 * 1024 {
                return Err(format!("Space was created ({room_id}), but its avatar must be a non-empty image no larger than 10 MiB"));
            }
            let extension = path
                .extension()
                .and_then(|value| value.to_str())
                .unwrap_or("")
                .to_ascii_lowercase();
            let mime_value = match extension.as_str() {
                "jpg" | "jpeg" => "image/jpeg", "png" => "image/png",
                "gif" => "image/gif", "webp" => "image/webp", "avif" => "image/avif",
                _ => return Err(format!("Space was created ({room_id}), but the avatar must be JPEG, PNG, GIF, WebP or AVIF")),
            };
            let content_type: mime::Mime = mime_value.parse().expect("static image MIME type");
            let data = fs::read(path).map_err(|error| {
                format!("Space was created ({room_id}), but its avatar could not be read: {error}")
            })?;
            if let Err(error) = self
                .runtime
                .block_on(async { room.upload_avatar(&content_type, data, None).await })
            {
                tracing::warn!(room_id = %room_id, error = %error, "Space created but avatar upload failed");
                return Err(format!(
                    "Space was created ({room_id}), but its avatar could not be uploaded: {error}"
                ));
            }
        }
        Ok(room_id)
    }

    /// Create a standard Matrix room, optionally nesting it under an existing Space
    /// and uploading a local avatar image.
    pub fn create_room(
        &self,
        name: &str,
        topic: &str,
        parent_space_id: &str,
        is_public: bool,
        avatar_path: &str,
    ) -> Result<String, String> {
        let name = name.trim();
        if name.is_empty() {
            return Err("Room name must not be empty".into());
        }
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;
        let parent_id = if parent_space_id.trim().is_empty() {
            None
        } else {
            Some(
                matrix_sdk::ruma::OwnedRoomId::try_from(parent_space_id.trim())
                    .map_err(|error| format!("Invalid parent Space ID: {error}"))?,
            )
        };

        let mut request = CreateRoomRequest::new();
        request.name = Some(name.to_owned());
        let topic = topic.trim();
        if !topic.is_empty() {
            request.topic = Some(topic.to_owned());
        }
        request.visibility = if is_public {
            Visibility::Public
        } else {
            Visibility::Private
        };
        request.preset = Some(if is_public {
            RoomPreset::PublicChat
        } else {
            RoomPreset::PrivateChat
        });

        let room = self.runtime.block_on(async {
            client
                .create_room(request)
                .await
                .map_err(|error| format!("Could not create Matrix room: {error}"))
        })?;
        let room_id = room.room_id().to_string();

        if let Some(parent_id) = parent_id {
            let service = self
                .runtime
                .block_on(matrix_sdk_ui::spaces::SpaceService::new(client.clone()));
            if let Err(error) = self.runtime.block_on(async {
                service
                    .add_child_to_space(room.room_id().to_owned(), parent_id)
                    .await
            }) {
                tracing::warn!(room_id = %room_id, error = %error, "Room created but parent Space relationship could not be established");
                return Err(format!("Room was created ({room_id}), but it could not be added to the selected parent Space: {error}"));
            }
        }

        if !avatar_path.trim().is_empty() {
            let path = Path::new(avatar_path.trim());
            let metadata = fs::metadata(path).map_err(|error| {
                format!(
                    "Room was created ({room_id}), but its avatar could not be inspected: {error}"
                )
            })?;
            if !metadata.is_file() || metadata.len() == 0 || metadata.len() > 10 * 1024 * 1024 {
                return Err(format!("Room was created ({room_id}), but its avatar must be a non-empty image no larger than 10 MiB"));
            }
            let extension = path
                .extension()
                .and_then(|value| value.to_str())
                .unwrap_or("")
                .to_ascii_lowercase();
            let mime_value = match extension.as_str() {
                "jpg" | "jpeg" => "image/jpeg", "png" => "image/png",
                "gif" => "image/gif", "webp" => "image/webp", "avif" => "image/avif",
                _ => return Err(format!("Room was created ({room_id}), but the avatar must be JPEG, PNG, GIF, WebP or AVIF")),
            };
            let content_type: mime::Mime = mime_value.parse().expect("static image MIME type");
            let data = fs::read(path).map_err(|error| {
                format!("Room was created ({room_id}), but its avatar could not be read: {error}")
            })?;
            if let Err(error) = self
                .runtime
                .block_on(async { room.upload_avatar(&content_type, data, None).await })
            {
                tracing::warn!(room_id = %room_id, error = %error, "Room created but avatar upload failed");
                return Err(format!(
                    "Room was created ({room_id}), but its avatar could not be uploaded: {error}"
                ));
            }
        }
        Ok(room_id)
    }

    pub fn cached_rooms_json(&self) -> Result<String, String> {
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        // This is the first room snapshot shown at launch. Keep it strictly
        // local and cheap: do not build the Space graph, request encryption
        // state, or load room members here. rooms_json() supplies the enriched
        // snapshot after continuous syncing has started.
        let joined_rooms = client.joined_rooms();
        let room_entries: Vec<serde_json::Value> = joined_rooms
            .into_iter()
            .map(|room| {
                let info = room.clone_info();
                let room_id = room.room_id().to_string();
                let is_space = info.room_type() == Some(&RoomType::Space);
                let is_dm = !is_space && room.is_dm();

                let kind = if is_space {
                    "space"
                } else if is_dm {
                    "dm"
                } else {
                    "room"
                };

                let unread = room.unread_notification_counts();
                let member_count = info.joined_members_count() as usize;
                let is_encrypted = room.encryption_state().is_encrypted();

                serde_json::json!({
                    "room_id": room_id,
                    "kind": kind,
                    "is_encrypted": is_encrypted,
                    "name": info.name().unwrap_or(room.room_id().as_str()),
                    "topic": info.topic(),
                    "avatar_url": info.avatar_url().map(ToString::to_string),
                    "member_count": member_count,
                    "human_member_count": member_count,
                    "unread_count": unread.notification_count,
                    "mention_count": unread.highlight_count,
                    "last_activity": room.latest_event_timestamp().map(|timestamp| timestamp.get()),
                    "space_last_activity": 0,
                    "parent_space_ids": Vec::<String>::new()
                })
            })
            .collect();

        Ok(serde_json::json!({
            "rooms": room_entries
        })
        .to_string())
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
            let (pronouns, description, time_zone) = fetch_profile_fields(client, &user_id).await?;

            Ok(serde_json::json!({
                "user_id": user_id,
                "display_name": display_name,
                "avatar_url": avatar_url.map(|url| url.to_string()),
                "pronouns": pronouns.unwrap_or_default(),
                "description": description.unwrap_or_default(),
                "time_zone": time_zone.unwrap_or_default()
            })
            .to_string())
        })
    }


    /// Return email addresses registered as Matrix third-party identifiers.
    pub fn account_emails_json(&self) -> Result<String, String> {
        let client = self.client.as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;
        self.runtime.block_on(async {
            let response = client.account().get_3pids().await
                .map_err(|error| format!("Could not retrieve linked Matrix contact information: {error}"))?;
            let emails: Vec<String> = response.threepids.into_iter()
                .filter(|item| item.medium.to_string() == "email")
                .map(|item| item.address)
                .collect();
            Ok(serde_json::json!({ "emails": emails }).to_string())
        })
    }

    /// Begin Matrix's native email 3PID verification flow.
    /// The generated client secret is returned only to the local worker for
    /// temporary storage; it must never be exposed to QML or persisted.
    pub fn request_account_email_token(&self, email: &str) -> Result<String, String> {
        let email = email.trim();
        if email.is_empty() || !email.contains('@') || email.len() > 254 {
            return Err("Enter a valid email address".into());
        }
        let client = self.client.as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;
        let mut secret_bytes = [0u8; 32];
        getrandom::getrandom(&mut secret_bytes)
            .map_err(|error| format!("Could not generate a secure email verification secret: {error}"))?;
        let secret_string: String = secret_bytes.iter().map(|byte| format!("{byte:02x}")).collect();
        secret_bytes.fill(0);
        let secret = matrix_sdk::ruma::ClientSecret::parse(secret_string.as_str())
            .map_err(|error| format!("Could not prepare email verification: {error}"))?;
        self.runtime.block_on(async {
            let response = client.account()
                .request_3pid_email_token(&secret, email, matrix_sdk::ruma::uint!(0))
                .await
                .map_err(|error| format!("Could not send the Matrix email verification: {error}"))?;
            Ok(serde_json::json!({
                "client_secret": secret_string,
                "sid": response.sid.to_string(),
                "email": email,
                "submit_url": response.submit_url.map(|url| url.to_string())
            }).to_string())
        })
    }

    /// Complete the pending email link verification, handling homeserver UIAA
    /// with the account password when required.
    pub fn complete_account_email(
        &self, client_secret: &str, sid: &str, password: &str
    ) -> Result<(), String> {
        let secret = matrix_sdk::ruma::ClientSecret::parse(client_secret)
            .map_err(|error| format!("Invalid email verification session: {error}"))?;
        let session_id = matrix_sdk::ruma::SessionId::parse(sid)
            .map_err(|error| format!("Invalid email verification session: {error}"))?;
        let client = self.client.as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;
        let user_id = client.user_id()
            .ok_or_else(|| "Matrix user ID is unavailable".to_string())?
            .to_owned();
        self.runtime.block_on(async {
            let account = client.account();
            match account.add_3pid(&secret, &session_id, None).await {
                Ok(_) => Ok(()),
                Err(error) => {
                    if error.to_string().contains("M_THREEPID_AUTH_FAILED") ||
                       error.to_string().contains("threepid_auth_failed") {
                        return Err("Email address has not been verified yet. Open the verification link sent to your email, then try again.".into());
                    }
                    let uiaa = error.as_uiaa_response()
                        .ok_or_else(|| format!("Could not link email address: {error}"))?;
                    let session = uiaa.session.clone()
                        .ok_or_else(|| "The homeserver requested authentication but did not provide a session".to_string())?;
                    if password.is_empty() {
                        return Err("This homeserver requires your Matrix password to finish linking the email address.".into());
                    }
                    let mut password_auth = matrix_sdk::ruma::api::client::uiaa::Password::new(
                        user_id.into(), password.to_owned()
                    );
                    password_auth.session = Some(session);
                    let auth = matrix_sdk::ruma::api::client::uiaa::AuthData::Password(password_auth);
                    account.add_3pid(&secret, &session_id, Some(auth)).await
                        .map(|_| ())
                        .map_err(|error| {
                            let detail = error.to_string();
                            if detail.contains("M_THREEPID_AUTH_FAILED") ||
                               detail.contains("threepid_auth_failed") {
                                "Email address has not been verified yet. Open the verification link sent to your email, then try again.".into()
                            } else {
                                format!("Could not complete email verification: {error}")
                            }
                        })
                }
            }
        })
    }

    /// Remove a linked email address from the Matrix account.
    pub fn remove_account_email(&self, email: &str) -> Result<(), String> {
        let email = email.trim();
        if email.is_empty() {
            return Err("Email address is empty".into());
        }
        let client = self.client.as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;
        self.runtime.block_on(async {
            client.account()
                .delete_3pid(email, matrix_sdk::ruma::thirdparty::Medium::Email, None)
                .await
                .map(|_| ())
                .map_err(|error| format!("Could not remove linked email address: {error}"))
        })
    }


    /// Retrieve the public pronouns field for any Matrix user.
    pub fn user_profile_json(&self, user_id: &str) -> Result<String, String> {
        let user_id = matrix_sdk::ruma::OwnedUserId::try_from(user_id.trim())
            .map_err(|error| format!("Invalid Matrix user ID: {error}"))?;
        let client = self.client.as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;
        let user_id_string = user_id.to_string();

        self.runtime.block_on(async {
            let (pronouns, description, time_zone) = fetch_profile_fields(client, &user_id_string).await?;
            Ok(serde_json::json!({
                "user_id": user_id_string,
                "pronouns": pronouns.unwrap_or_default(),
                "description": description.unwrap_or_default(),
                "time_zone": time_zone.unwrap_or_default()
            }).to_string())
        })
    }

    /// Set or clear the current Matrix account's standard time-zone profile field.
    pub fn set_account_time_zone(&self, time_zone: &str) -> Result<(), String> {
        let time_zone = time_zone.trim();
        if time_zone.len() > 255 {
            return Err("Time zone identifier is too long".into());
        }
        let client = self.client.as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;
        let user_id = client.user_id()
            .ok_or_else(|| "Matrix user ID is unavailable".to_string())?
            .to_string();
        let token = client.access_token()
            .ok_or_else(|| "Matrix access token is unavailable".to_string())?;
        self.runtime.block_on(async {
            let mut url = client.homeserver();
            {
                let mut segments = url.path_segments_mut()
                    .map_err(|_| "Matrix homeserver URL cannot be used for profile updates".to_string())?;
                segments.pop_if_empty();
                segments.extend(["_matrix", "client", "v3", "profile", user_id.as_str(), "m.tz"]);
            }
            let request = if time_zone.is_empty() {
                client.http_client().raw().delete(url).bearer_auth(token)
            } else {
                let body = serde_json::to_vec(&serde_json::json!({ "m.tz": time_zone }))
                    .map_err(|error| format!("Could not encode Matrix time zone: {error}"))?;
                client.http_client().raw().put(url).bearer_auth(token)
                    .header("content-type", "application/json").body(body)
            };
            let response = request.send().await
                .map_err(|error| format!("Could not update Matrix time zone: {error}"))?;
            if response.status().is_success() || (time_zone.is_empty() && response.status().as_u16() == 404) {
                Ok(())
            } else {
                let status = response.status();
                let body = response.text().await.unwrap_or_default();
                Err(format!("Matrix homeserver rejected the time-zone update (HTTP {status}): {body}"))
            }
        })
    }

    /// Set or clear the current account's Matrix extended profile description field.
    pub fn set_account_description(&self, description: &str) -> Result<(), String> {
        let description = description.trim();
        if description.len() > 2000 {
            return Err("Description must be 2000 characters or fewer".into());
        }
        let client = self.client.as_ref().ok_or_else(|| "No active Matrix session".to_string())?;
        let user_id = client.user_id().ok_or_else(|| "Matrix user ID is unavailable".to_string())?.to_string();
        let token = client.access_token().ok_or_else(|| "Matrix access token is unavailable".to_string())?;
        self.runtime.block_on(async {
            let mut url = client.homeserver();
            {
                let mut segments = url.path_segments_mut()
                    .map_err(|_| "Matrix homeserver URL cannot be used for profile updates".to_string())?;
                segments.pop_if_empty();
                segments.extend(["_matrix", "client", "v3", "profile", user_id.as_str(), "madabu.astro.description"]);
            }
            let request = if description.is_empty() {
                client.http_client().raw().delete(url).bearer_auth(token)
            } else {
                let body = serde_json::to_vec(&serde_json::json!({ "madabu.astro.description": description }))
                    .map_err(|error| format!("Could not encode Matrix description: {error}"))?;
                client.http_client().raw().put(url).bearer_auth(token)
                    .header("content-type", "application/json").body(body)
            };
            let response = request.send().await
                .map_err(|error| format!("Could not update Matrix description: {error}"))?;
            if response.status().is_success() || (description.is_empty() && response.status().as_u16() == 404) {
                Ok(())
            } else {
                let status = response.status();
                let body = response.text().await.unwrap_or_default();
                Err(format!("Matrix homeserver rejected the description update (HTTP {status}): {body}"))
            }
        })
    }

    /// Set or clear the current account's Matrix extended profile pronouns field.
    pub fn set_account_pronouns(&self, pronouns: &str) -> Result<(), String> {
        let pronouns = pronouns.trim();
        if pronouns.len() > 255 {
            return Err("Pronouns must be 255 characters or fewer".into());
        }

        let client = self.client.as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;
        let user_id = client.user_id()
            .ok_or_else(|| "Matrix user ID is unavailable".to_string())?
            .to_string();
        let token = client.access_token()
            .ok_or_else(|| "Matrix access token is unavailable".to_string())?;

        self.runtime.block_on(async {
            let mut url = client.homeserver();
            {
                let mut segments = url.path_segments_mut()
                    .map_err(|_| "Matrix homeserver URL cannot be used for profile updates".to_string())?;
                segments.pop_if_empty();
                segments.extend(["_matrix", "client", "v3", "profile", user_id.as_str(), "madabu.astro.pronouns"]);
            }

            let request = if pronouns.is_empty() {
                client.http_client().raw().delete(url).bearer_auth(token)
            } else {
                let body = serde_json::to_vec(
                    &serde_json::json!({ "madabu.astro.pronouns": pronouns })
                ).map_err(|error| format!("Could not encode Matrix pronouns: {error}"))?;
                client.http_client().raw().put(url)
                    .bearer_auth(token)
                    .header("content-type", "application/json")
                    .body(body)
            };
            let response = request.send().await
                .map_err(|error| format!("Could not update Matrix pronouns: {error}"))?;
            if response.status().is_success() || (pronouns.is_empty() && response.status().as_u16() == 404) {
                Ok(())
            } else {
                let status = response.status();
                let body = response.text().await.unwrap_or_default();
                Err(format!("Matrix homeserver rejected the pronouns update (HTTP {status}): {body}"))
            }
        })
    }

    /// Update the current Matrix account's display name.

    pub fn set_account_display_name(&self, display_name: &str) -> Result<(), String> {
        let display_name = display_name.trim();
        if display_name.is_empty() {
            return Err("Display name must not be empty".into());
        }

        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        self.runtime.block_on(async {
            client
                .account()
                .set_display_name(Some(display_name))
                .await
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

        let content_type: mime::Mime = content_type
            .parse()
            .map_err(|error| format!("Invalid profile picture MIME type: {error}"))?;
        if content_type.type_().as_str() != "image" {
            return Err("Please select an image for your profile picture".into());
        }

        let data = fs::read(path)
            .map_err(|error| format!("Could not read selected profile picture: {error}"))?;
        if data.is_empty() {
            return Err("Selected profile picture is empty".into());
        }

        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        self.runtime.block_on(async {
            client
                .account()
                .upload_avatar(&content_type, data)
                .await
                .map(|_| ())
                .map_err(|error| format!("Could not upload Matrix profile picture: {error}"))
        })
    }

    /// Remove the current Matrix account's avatar.

    pub fn remove_account_avatar(&self) -> Result<(), String> {
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        self.runtime.block_on(async {
            client
                .account()
                .set_avatar_url(None)
                .await
                .map_err(|error| format!("Could not remove Matrix profile picture: {error}"))
        })
    }
}
