use super::*;

impl MatrixClientManager {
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

            eprintln!(
                "ASTRO_MATRIX_DEVICE: querying device list user_id={} current_device_id={}",
                user_id,
                current_device_id.as_deref().unwrap_or("<none>")
            );

            let response = client
                .devices()
                .await
                .map_err(|error| format!("Could not retrieve Matrix devices: {error}"))?;

            eprintln!(
                "ASTRO_MATRIX_DEVICE: homeserver returned {} devices for user_id={}",
                response.devices.len(),
                user_id
            );

            let mut devices = Vec::with_capacity(response.devices.len());

            for session in response.devices {
                let device_id = session.device_id.to_string();
                eprintln!(
                    "ASTRO_MATRIX_DEVICE: listed device user_id={} device_id={} is_current={}",
                    user_id,
                    device_id,
                    current_device_id.as_deref() == Some(device_id.as_str())
                );

                // Device-list retrieval must not depend on every device having
                // a locally available encryption identity. A single lookup error
                // should never hide the other registered sessions (including this
                // Astro session) from the settings page.
                let (is_verified, verification_error) = match client
                    .encryption()
                    .get_device(user_id, &session.device_id)
                    .await
                {
                    Ok(Some(device)) => (Some(device.is_verified()), None),
                    Ok(None) => (None, None),
                    Err(error) => {
                        eprintln!(
                            "ASTRO_MATRIX_DEVICE: encryption status lookup failed user_id={} device_id={} is_current={} error={}",
                            user_id,
                            device_id,
                            current_device_id.as_deref() == Some(device_id.as_str()),
                            error
                        );
                        (None, Some(error.to_string()))
                    }
                };

                devices.push(serde_json::json!({
                    "device_id": device_id,
                    "display_name": session.display_name,
                    "is_current": current_device_id.as_deref() == Some(device_id.as_str()),
                    "is_verified": is_verified,
                    "verification_error": verification_error,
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

    pub fn device_management_url(&self, device_id: &str) -> Result<Option<String>, String> {
        use matrix_sdk::ruma::api::client::discovery::get_authorization_server_metadata::v1::{
            AccountManagementAction, AccountManagementActionData, DeviceDeleteData, Request,
        };

        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        if device_id.trim().is_empty() {
            return Err("Device ID is empty".to_string());
        }

        if client.device_id().map(|id| id.as_str()) == Some(device_id) {
            return Err("Astro cannot sign out the current device".to_string());
        }

        let device_id: matrix_sdk::ruma::OwnedDeviceId = device_id.into();

        // Matrix.org provides a hosted account/device-management interface.
        // Use it as a safe manual fallback for Matrix.org accounts when discovery
        // is unavailable; never guess a management URL for another homeserver.
        let matrix_org_fallback = client
            .user_id()
            .filter(|user_id| user_id.server_name().as_str() == "matrix.org")
            .map(|_| "https://account.matrix.org/".to_owned());

        self.runtime.block_on(async move {
            let response = match client.send(Request::new()).await {
                Ok(response) => response,
                Err(error) => {
                    let endpoint_unsupported = error
                        .as_client_api_error()
                        .is_some_and(|api_error| api_error.is_endpoint_not_implemented());

                    if let Some(url) = matrix_org_fallback.as_ref() {
                        eprintln!(
                            "ASTRO_MATRIX_DEVICE: account-management discovery unavailable for Matrix.org; using hosted management page: {error}"
                        );
                        return Ok(Some(url.clone()));
                    }

                    // An unsupported endpoint on another homeserver means this
                    // is a legacy server: retain the native UIAA deletion flow.
                    if endpoint_unsupported {
                        return Ok(None);
                    }

                    return Err(format!(
                        "Could not discover homeserver account-management support: {error}"
                    ));
                }
            };

            let metadata = match response.metadata.deserialize() {
                Ok(metadata) => metadata,
                Err(error) => {
                    if let Some(url) = matrix_org_fallback.as_ref() {
                        eprintln!(
                            "ASTRO_MATRIX_DEVICE: could not parse Matrix.org account-management metadata; using hosted management page: {error}"
                        );
                        return Ok(Some(url.clone()));
                    }
                    return Err(format!(
                        "Could not read homeserver authorization metadata: {error}"
                    ));
                }
            };

            // Only use the web-management route when device deletion is
            // explicitly advertised (stable or its recognised unstable alias).
            if !metadata
                .is_account_management_action_supported(&AccountManagementAction::DeviceDelete)
            {
                return Ok(matrix_org_fallback);
            }

            let action =
                AccountManagementActionData::DeviceDelete(DeviceDeleteData::new(&device_id));

            let url = match metadata.account_management_url_with_action(action) {
                Some(url) => url,
                None => {
                    if let Some(url) = matrix_org_fallback {
                        return Ok(Some(url));
                    }
                    return Err(
                        "Homeserver advertises device deletion but has no account-management URL."
                            .to_string(),
                    );
                }
            };

            Ok(Some(url.to_string()))
        })
    }

    /// Sign out every device and session belonging to this Matrix account.
    /// The homeserver invalidates all access tokens, including Astro's current one.
    /// Treat this as a hard logout: the next login must use a fresh device and crypto store.
    pub fn logout_all_devices(&mut self) -> Result<(), String> {
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;

        self.runtime.block_on(async {
            client
                .send(logout_all::v3::Request::new())
                .await
                .map(|_| ())
                .map_err(|error| format!("Could not sign out all Matrix devices: {error}"))
        })?;

        self.session_auth_state.store(2, Ordering::Release);
        if let Some(task) = self.sync_task.take() {
            task.stop();
        }
        Ok(())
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
}
