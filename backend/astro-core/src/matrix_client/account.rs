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
}
