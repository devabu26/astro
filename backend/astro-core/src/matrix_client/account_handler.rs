//! Registry for independent Matrix account sessions.
//!
//! Each account owns a separate MatrixClientManager, SDK store, Tokio runtime,
//! sync task, encryption state, timelines, and MatrixRTC state. This registry
//! deliberately does not merge account data or implicitly switch sessions.

use super::{AccountIndex, MatrixClientManager};
use std::collections::HashMap;
use std::path::{Path, PathBuf};

/// Owns the Matrix client managers loaded by Astro and tracks the selected one.
#[derive(Default)]
pub struct AccountHandler {
    accounts: HashMap<String, MatrixClientManager>,
    active_account_id: Option<String>,
    accounts_root: Option<PathBuf>,
    index: AccountIndex,
}

impl AccountHandler {
    /// Create an empty in-memory account registry.
    pub fn new() -> Self {
        Self::default()
    }

    /// Open the registry and load its persistent, non-secret account index.
    pub fn open(accounts_root: impl AsRef<Path>) -> Result<Self, String> {
        let accounts_root = accounts_root.as_ref().to_path_buf();
        let index = AccountIndex::load(&accounts_root)?;
        Ok(Self {
            accounts: HashMap::new(),
            active_account_id: index.active_account_id().map(str::to_owned),
            accounts_root: Some(accounts_root),
            index,
        })
    }

    /// Return IDs discovered from the persistent index. These accounts still
    /// need to be restored with their respective passphrases.
    pub fn indexed_account_ids(&self) -> &[String] {
        self.index.account_ids()
    }

    /// Load the index on first use and prevent a registry from spanning roots.
    fn ensure_index_root(&mut self, accounts_root: &Path) -> Result<(), String> {
        match self.accounts_root.as_deref() {
            Some(root) if root != accounts_root => {
                Err("Account registry is already associated with a different storage root".into())
            }
            Some(_) => Ok(()),
            None => {
                self.index = AccountIndex::load(accounts_root)?;
                self.active_account_id = self.index.active_account_id().map(str::to_owned);
                self.accounts_root = Some(accounts_root.to_path_buf());
                Ok(())
            }
        }
    }

    fn save_index(&self) -> Result<(), String> {
        if let Some(root) = self.accounts_root.as_deref() {
            self.index.save(root)?;
        }
        Ok(())
    }

    /// Log in and register a new account in its own storage directory.
    pub fn login_account(
        &mut self,
        accounts_root: &std::path::Path,
        account_id: String,
        passphrase: &str,
        homeserver: &str,
        username: &str,
        password: &str,
        only_send_to_verified_users: bool,
    ) -> Result<(), String> {
        Self::validate_account_id(&account_id)?;
        self.ensure_index_root(accounts_root)?;
        if self.accounts.contains_key(&account_id)
            || self.index.account_ids().iter().any(|id| id == &account_id)
        {
            return Err(format!("Account already exists: {account_id}"));
        }

        let account_path = accounts_root.join(&account_id);
        std::fs::create_dir_all(&account_path)
            .map_err(|error| format!("Could not create account storage directory: {error}"))?;

        let manager = MatrixClientManager::login(
            &account_path,
            passphrase,
            homeserver,
            username,
            password,
            only_send_to_verified_users,
        )?;

        let previous_index = self.index.clone();
        let previous_active = self.active_account_id.clone();
        self.insert(account_id.clone(), manager)?;
        self.index.register(account_id.clone())?;
        if let Err(error) = self.save_index() {
            self.accounts.remove(&account_id);
            self.index = previous_index;
            self.active_account_id = previous_active;
            return Err(error);
        }
        Ok(())
    }

    /// Re-authenticate a loaded account without disturbing any other account.
    pub fn reauthenticate_account(
        &mut self,
        accounts_root: &Path,
        account_id: &str,
        passphrase: &str,
        password: &str,
        only_send_to_verified_users: bool,
    ) -> Result<(), String> {
        Self::validate_account_id(account_id)?;
        self.ensure_index_root(accounts_root)?;
        let account_path = accounts_root.join(account_id);
        let current = self.accounts.remove(account_id)
            .ok_or_else(|| format!("Account not loaded: {account_id}"))?;
        let result = current.reauthenticate(
            &account_path,
            passphrase,
            password,
            only_send_to_verified_users,
        );

        match result {
            Ok((replacement, invalidated_store_path)) => {
                // Close the old SDK client before deleting any store it owned.
                drop(current);
                self.accounts.insert(account_id.to_owned(), replacement);

                if let Some(path) = invalidated_store_path {
                    if let Err(error) = std::fs::remove_dir_all(&path) {
                        if error.kind() != std::io::ErrorKind::NotFound {
                            eprintln!(
                                "ASTRO_SESSION: could not discard invalidated crypto store {}: {error}",
                                path.display()
                            );
                        }
                    }
                }
                Ok(())
            }
            Err(error) => {
                // A failed password attempt leaves the original manager and
                // saved session available for another attempt.
                self.accounts.insert(account_id.to_owned(), current);
                Err(error)
            }
        }
    }

    /// Authentication state for every loaded account: 0=healthy, 1=soft logout,
    /// 2=hard logout. Unloaded accounts are intentionally omitted.
    pub fn authentication_states(&self) -> HashMap<String, u8> {
        self.accounts.iter()
            .map(|(id, manager)| (id.clone(), manager.session_auth_state()))
            .collect()
    }

    /// Restore and register a saved account from its isolated storage directory.
    pub fn restore_account(
        &mut self,
        accounts_root: &std::path::Path,
        account_id: String,
        passphrase: &str,
        only_send_to_verified_users: bool,
    ) -> Result<bool, String> {
        Self::validate_account_id(&account_id)?;
        self.ensure_index_root(accounts_root)?;
        if self.accounts.contains_key(&account_id) {
            return Err(format!("Account already exists: {account_id}"));
        }

        let account_path = accounts_root.join(&account_id);
        let Some(manager) = MatrixClientManager::restore(
            &account_path,
            passphrase,
            only_send_to_verified_users,
        )? else {
            return Ok(false);
        };

        let previous_index = self.index.clone();
        let previous_active = self.active_account_id.clone();
        self.insert(account_id.clone(), manager)?;
        if !self.index.account_ids().iter().any(|id| id == &account_id) {
            self.index.register(account_id.clone())?;
        }
        if let Err(error) = self.save_index() {
            self.accounts.remove(&account_id);
            self.index = previous_index;
            self.active_account_id = previous_active;
            return Err(error);
        }
        Ok(true)
    }

    /// Restrict IDs to safe directory-name characters before using them in paths.
    fn validate_account_id(account_id: &str) -> Result<(), String> {
        if account_id.is_empty()
            || account_id.len() > 128
            || !account_id
                .bytes()
                .all(|byte| byte.is_ascii_alphanumeric() || byte == b'-' || byte == b'_')
        {
            return Err("Account ID must contain only letters, numbers, hyphens or underscores (max 128 characters)".into());
        }
        Ok(())
    }

    /// Insert an independently-created account manager.
    ///
    /// Account IDs are stable Astro-local identifiers, not Matrix user IDs.
    /// The first inserted account becomes active unless one is already active.
    pub fn insert(
        &mut self,
        account_id: String,
        manager: MatrixClientManager,
    ) -> Result<(), String> {
        Self::validate_account_id(&account_id)?;
        if self.accounts.contains_key(&account_id) {
            return Err(format!("Account already exists: {account_id}"));
        }

        self.accounts.insert(account_id.clone(), manager);
        if self.active_account_id.is_none() {
            self.active_account_id = Some(account_id);
        }
        Ok(())
    }

    /// Select an account without logging out or destroying any other session.
    pub fn set_active(&mut self, account_id: &str) -> Result<(), String> {
        if !self.accounts.contains_key(account_id) {
            return Err(format!("Account not found: {account_id}"));
        }
        if self.index.account_ids().iter().any(|id| id == account_id) {
            let previous_active = self.active_account_id.clone();
            self.index.set_active(account_id)?;
            self.active_account_id = Some(account_id.to_owned());
            if let Err(error) = self.save_index() {
                self.active_account_id = previous_active.clone();
                if let Some(previous) = previous_active.as_deref() {
                    let _ = self.index.set_active(previous);
                }
                return Err(error);
            }
        } else {
            self.active_account_id = Some(account_id.to_owned());
        }
        Ok(())
    }

    /// Return the currently selected account ID, if one is selected.
    pub fn active_account_id(&self) -> Option<&str> {
        self.active_account_id.as_deref()
    }

    /// Borrow an account manager by its stable Astro-local ID.
    pub fn get(&self, account_id: &str) -> Option<&MatrixClientManager> {
        self.accounts.get(account_id)
    }

    /// Mutably borrow an account manager by its stable Astro-local ID.
    pub fn get_mut(&mut self, account_id: &str) -> Option<&mut MatrixClientManager> {
        self.accounts.get_mut(account_id)
    }

    /// Borrow the currently selected account manager.
    pub fn active(&self) -> Option<&MatrixClientManager> {
        self.active_account_id
            .as_deref()
            .and_then(|account_id| self.accounts.get(account_id))
    }

    /// Mutably borrow the currently selected account manager.
    pub fn active_mut(&mut self) -> Option<&mut MatrixClientManager> {
        let account_id = self.active_account_id.clone()?;
        self.accounts.get_mut(&account_id)
    }

    /// Remove an account and return its manager to the caller for orderly cleanup.
    /// If it was active, the registry selects another remaining account.
    pub fn remove(&mut self, account_id: &str) -> Option<MatrixClientManager> {
        let removed = self.accounts.remove(account_id)?;
        if self.active_account_id.as_deref() == Some(account_id) {
            self.active_account_id = self.accounts.keys().next().cloned();
        }
        Some(removed)
    }

    /// Remove an account from the registry and persist that change.
    ///
    /// The caller must complete remote Matrix logout before calling this method.\n    /// This does not delete its on-disk session or encrypted Matrix store.
    pub fn remove_persisted(
        &mut self,
        account_id: &str,
    ) -> Result<Option<MatrixClientManager>, String> {
        let manager = self.accounts.remove(account_id);
        if manager.is_none() && !self.index.account_ids().iter().any(|id| id == account_id) {
            return Ok(None);
        }
        let previous_index = self.index.clone();
        self.index.remove(account_id);
        if self.active_account_id.as_deref() == Some(account_id) {
            self.active_account_id = self.index.active_account_id().map(str::to_owned);
        }
        if let Err(error) = self.save_index() {
            if let Some(manager) = manager {
                self.accounts.insert(account_id.to_owned(), manager);
            }
            self.index = previous_index;
            self.active_account_id = self.index.active_account_id().map(str::to_owned);
            return Err(error);
        }
        Ok(manager)
    }

    /// Return the stable IDs of all registered accounts.
    pub fn account_ids(&self) -> Vec<String> {
        let mut ids: Vec<String> = self.accounts.keys().cloned().collect();
        ids.sort();
        ids
    }

    pub fn len(&self) -> usize {
        self.accounts.len()
    }

    pub fn is_empty(&self) -> bool {
        self.accounts.is_empty()
    }
}
