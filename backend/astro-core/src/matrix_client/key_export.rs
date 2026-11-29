use super::*;
use std::path::PathBuf;

impl MatrixClientManager {
    pub fn export_room_keys(&self, path: PathBuf, passphrase: &str) -> Result<(), String> {
        if passphrase.is_empty() {
            return Err("The export password cannot be empty".into());
        }
        let client = self.client.as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?;
        self.runtime.block_on(async {
            client.encryption()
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
        let client = self.client.as_ref()
            .ok_or_else(|| "No active Matrix session".to_string())?
            .clone();

        // Stop continuous sync while mutating the crypto store.
        self.pause_sync(false)?;
        let result = self.runtime.block_on(async {
            client.encryption()
                .import_room_keys(path, passphrase)
                .await
                .map(|result| (result.imported_count as u64, result.total_count as u64))
                .map_err(|error| format!("Could not import Matrix room keys: {error}"))
        });

        let resume = self.start_sync_task();
        match (result, resume) {
            (Ok(counts), Ok(())) => Ok(counts),
            (Err(error), Ok(())) => Err(error),
            (Ok(_), Err(error)) => Err(format!("Keys were imported, but Matrix syncing could not restart: {error}")),
            (Err(import_error), Err(resume_error)) => Err(format!("{import_error}; additionally, Matrix syncing could not restart: {resume_error}")),
        }
    }
}
