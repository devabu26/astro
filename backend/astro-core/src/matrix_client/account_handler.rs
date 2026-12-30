//! Registry for independent Matrix account sessions.
//!
//! Each account owns a separate MatrixClientManager, SDK store, Tokio runtime,
//! sync task, encryption state, timelines, and MatrixRTC state. This registry
//! deliberately does not merge account data or implicitly switch sessions.

use super::MatrixClientManager;
use std::collections::HashMap;

/// Owns the Matrix client managers loaded by Astro and tracks the selected one.
#[derive(Default)]
pub struct AccountHandler {
    accounts: HashMap<String, MatrixClientManager>,
    active_account_id: Option<String>,
}

impl AccountHandler {
    /// Create an empty account registry.
    pub fn new() -> Self {
        Self::default()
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
        if self.accounts.contains_key(&account_id) {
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
        self.insert(account_id, manager)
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

        self.insert(account_id, manager)?;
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
        if account_id.trim().is_empty() {
            return Err("Account ID must not be empty".into());
        }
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
        self.active_account_id = Some(account_id.to_owned());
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
