//! Persistent, non-secret index of Astro's locally registered Matrix accounts.
//!
//! Session credentials and encrypted Matrix stores remain in each account's
//! directory. This file contains only stable local account IDs and selection
//! state, so it can be read before an account passphrase is supplied.

use std::collections::HashSet;
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};

const INDEX_FILE: &str = "account-index.json";
const INDEX_VERSION: u64 = 1;

/// Persistent account discovery and active-account selection state.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct AccountIndex {
    account_ids: Vec<String>,
    active_account_id: Option<String>,
}

impl AccountIndex {
    /// Load the account index, returning an empty index when none exists.
    pub fn load(accounts_root: &Path) -> Result<Self, String> {
        let path = accounts_root.join(INDEX_FILE);
        let contents = match fs::read_to_string(&path) {
            Ok(contents) => contents,
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
                return Ok(Self::default());
            }
            Err(error) => return Err(format!("Could not read account index: {error}")),
        };

        let value: serde_json::Value = serde_json::from_str(&contents)
            .map_err(|error| format!("Account index is not valid JSON: {error}"))?;

        if value.get("version").and_then(serde_json::Value::as_u64) != Some(INDEX_VERSION) {
            return Err("Unsupported account index version".into());
        }

        let raw_ids = value
            .get("account_ids")
            .and_then(serde_json::Value::as_array)
            .ok_or_else(|| "Account index is missing its account ID list".to_string())?;

        let mut account_ids = Vec::with_capacity(raw_ids.len());
        let mut seen = HashSet::with_capacity(raw_ids.len());
        for value in raw_ids {
            let account_id = value
                .as_str()
                .ok_or_else(|| "Account index contains a non-string account ID".to_string())?;
            Self::validate_account_id(account_id)?;
            if !seen.insert(account_id.to_owned()) {
                return Err(format!("Account index contains duplicate ID: {account_id}"));
            }
            account_ids.push(account_id.to_owned());
        }
        account_ids.sort();

        let active_account_id = match value.get("active_account_id") {
            None | Some(serde_json::Value::Null) => None,
            Some(value) => {
                let id = value.as_str().ok_or_else(|| {
                    "Account index active account ID must be a string or null".to_string()
                })?;
                Self::validate_account_id(id)?;
                if !seen.contains(id) {
                    return Err("Active account is not present in the account index".into());
                }
                Some(id.to_owned())
            }
        };

        Ok(Self { account_ids, active_account_id })
    }

    /// Save the index atomically so an interrupted write cannot truncate it.
    pub fn save(&self, accounts_root: &Path) -> Result<(), String> {
        fs::create_dir_all(accounts_root)
            .map_err(|error| format!("Could not create accounts directory: {error}"))?;

        let value = serde_json::json!({
            "version": INDEX_VERSION,
            "account_ids": self.account_ids,
            "active_account_id": self.active_account_id,
        });
        let contents = serde_json::to_vec_pretty(&value)
            .map_err(|error| format!("Could not encode account index: {error}"))?;

        let path = accounts_root.join(INDEX_FILE);
        let temp_path = temporary_path(&path);
        let write_result = (|| -> std::io::Result<()> {
            let mut file = OpenOptions::new().write(true).create_new(true).open(&temp_path)?;
            file.write_all(&contents)?;
            file.sync_all()?;
            fs::rename(&temp_path, &path)?;
            Ok(())
        })();

        if let Err(error) = write_result {
            let _ = fs::remove_file(&temp_path);
            return Err(format!("Could not save account index: {error}"));
        }
        Ok(())
    }

    /// Add a registered account ID. The first account becomes active.
    pub fn register(&mut self, account_id: String) -> Result<(), String> {
        Self::validate_account_id(&account_id)?;
        if self.account_ids.iter().any(|id| id == &account_id) {
            return Err(format!("Account already exists in index: {account_id}"));
        }
        self.account_ids.push(account_id.clone());
        self.account_ids.sort();
        if self.active_account_id.is_none() {
            self.active_account_id = Some(account_id);
        }
        Ok(())
    }

    /// Select an account already present in the index.
    pub fn set_active(&mut self, account_id: &str) -> Result<(), String> {
        if !self.account_ids.iter().any(|id| id == account_id) {
            return Err(format!("Account not found in index: {account_id}"));
        }
        self.active_account_id = Some(account_id.to_owned());
        Ok(())
    }

    /// Remove an account ID and choose another active account if necessary.
    pub fn remove(&mut self, account_id: &str) -> bool {
        let Some(position) = self.account_ids.iter().position(|id| id == account_id) else {
            return false;
        };
        self.account_ids.remove(position);
        if self.active_account_id.as_deref() == Some(account_id) {
            self.active_account_id = self.account_ids.first().cloned();
        }
        true
    }

    pub fn account_ids(&self) -> &[String] {
        &self.account_ids
    }

    pub fn active_account_id(&self) -> Option<&str> {
        self.active_account_id.as_deref()
    }

    fn validate_account_id(account_id: &str) -> Result<(), String> {
        if account_id.is_empty()
            || account_id.len() > 128
            || !account_id.bytes().all(|byte| {
                byte.is_ascii_alphanumeric() || byte == b'-' || byte == b'_'
            })
        {
            return Err("Account ID must contain only letters, numbers, hyphens or underscores (max 128 characters)".into());
        }
        Ok(())
    }
}

fn temporary_path(path: &Path) -> PathBuf {
    let nonce = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos();
    let name = format!(".account-index.{}.{}.tmp", std::process::id(), nonce);
    path.with_file_name(name)
}

#[cfg(test)]
mod tests {
    use super::AccountIndex;
    use std::path::PathBuf;

    fn test_directory() -> PathBuf {
        std::env::temp_dir().join(format!(
            "astro-account-index-test-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ))
    }

    #[test]
    fn missing_index_is_empty_and_round_trips() {
        let root = test_directory();
        let mut index = AccountIndex::load(&root).unwrap();
        assert!(index.account_ids().is_empty());
        index.register("personal".into()).unwrap();
        index.register("work_2".into()).unwrap();
        index.set_active("work_2").unwrap();
        index.save(&root).unwrap();

        let loaded = AccountIndex::load(&root).unwrap();
        assert_eq!(
            loaded.account_ids(),
            &vec!["personal".to_owned(), "work_2".to_owned()]
        );
        assert_eq!(loaded.active_account_id(), Some("work_2"));
        let _ = std::fs::remove_dir_all(root);
    }

    #[test]
    fn removing_active_account_selects_another() {
        let mut index = AccountIndex::default();
        index.register("one".into()).unwrap();
        index.register("two".into()).unwrap();
        index.set_active("two").unwrap();
        assert!(index.remove("two"));
        assert_eq!(index.active_account_id(), Some("one"));
    }

    #[test]
    fn rejects_unsafe_account_ids() {
        let mut index = AccountIndex::default();
        assert!(index.register("../escape".into()).is_err());
    }
}
