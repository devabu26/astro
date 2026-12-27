use super::*;
use std::path::PathBuf;

impl MatrixClientManager {
    pub fn export_room_keys(&self, path: PathBuf, passphrase: &str) -> Result<(), String> {
        if passphrase.is_empty() {
            return Err("The export password cannot be empty".into());
        }
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;
        self.runtime.block_on(async {
            client
                .encryption()
                .export_room_keys(path, passphrase, |_| true)
                .await
                .map_err(|error| format!("Could not export Matrix room keys: {error}"))
        })
    }

    pub fn import_room_keys(
        &mut self,
        path: PathBuf,
        passphrase: &str,
    ) -> Result<(u64, u64), String> {
        if passphrase.is_empty() {
            return Err("The import password cannot be empty".into());
        }
        let client = self
            .client
            .as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?
            .clone();

        // Preserve the caller's sync policy. An import must not resume
        // networking if Astro had already paused sync for background or
        // mobile-data restrictions.
        let should_resume_sync = self.sync_task.is_some();
        self.pause_sync()?;
        let result = self.runtime.block_on(async {
            let import = client
                .encryption()
                .import_room_keys(path, passphrase)
                .await
                .map_err(|error| format!("Could not import Matrix room keys: {error}"))?;

            // Ask already-open timelines to retry events which were waiting
            // for any of the imported Megolm sessions.
            for (room_id, sessions_by_user) in &import.keys {
                if let Some(timeline) = self.timelines.get(room_id.as_str()) {
                    let session_ids = sessions_by_user
                        .values()
                        .flat_map(|sessions| sessions.iter().cloned())
                        .collect::<Vec<_>>();
                    timeline.retry_decryption(session_ids).await;
                }
            }

            Ok((import.imported_count as u64, import.total_count as u64))
        });

        let resume = if should_resume_sync {
            self.start_sync_task()
        } else {
            Ok(())
        };
        match (result, resume) {
            (Ok(counts), Ok(())) => Ok(counts),
            (Err(error), Ok(())) => Err(error),
            (Ok(_), Err(error)) => Err(format!(
                "Keys were imported, but Matrix syncing could not restart: {error}"
            )),
            (Err(import_error), Err(resume_error)) => Err(format!(
                "{import_error}; additionally, Matrix syncing could not restart: {resume_error}"
            )),
        }
    }
}
