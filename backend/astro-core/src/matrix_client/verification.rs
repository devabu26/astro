use super::*;

impl MatrixClientManager {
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
                .map_err(|error| {
                    format!(
                        "Could not start device verification: {error} (diagnostic: {error:?})"
                    )
                })?;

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

}

