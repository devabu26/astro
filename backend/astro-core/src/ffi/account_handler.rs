use super::*;
use crate::matrix_client::AccountHandler;
use std::path::Path;

fn account_handler_json(handler: &AccountHandler) -> serde_json::Value {
    serde_json::json!({
        "account_ids": handler.indexed_account_ids(),
        "loaded_account_ids": handler.account_ids(),
        "active_account_id": handler.active_account_id(),
        "authentication_states": handler.authentication_states(),
    })
}

#[no_mangle]
pub unsafe extern "C" fn astro_account_handler_open(
    accounts_root: *const c_char,
    error_out: *mut *mut c_char,
) -> *mut AccountHandler {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let root = read_input(accounts_root, "Accounts storage path")?;
        if root.is_empty() {
            return Err("Accounts storage path must not be empty".to_string());
        }
        AccountHandler::open(Path::new(root))
    }));

    match result {
        Ok(Ok(handler)) => Box::into_raw(Box::new(handler)),
        Ok(Err(message)) => {
            set_account_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_error_with_code(
                error_out,
                "account.open_failed",
                Some("Unexpected Rust panic while opening account registry"),
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_account_handler_close(handle: *mut AccountHandler) {
    if !handle.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| drop(Box::from_raw(handle))));
    }
}

/// Returns a JSON snapshot of indexed IDs, loaded IDs and the active ID.
/// The returned string must be released with astro_string_free().
#[no_mangle]
pub unsafe extern "C" fn astro_account_handler_list(
    handle: *const AccountHandler,
    json_out: *mut *mut c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if json_out.is_null() {
        set_account_error(error_out, "Account list output pointer must not be null");
        return -1;
    }
    *json_out = ptr::null_mut();
    if handle.is_null() {
        set_account_error(error_out, "Account handler must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let handler = &*handle;
        let json = account_handler_json(handler).to_string();
        CString::new(json).map_err(|_| "Could not encode account list".to_string())
    }));

    match result {
        Ok(Ok(value)) => {
            *json_out = value.into_raw();
            0
        }
        Ok(Err(message)) => {
            set_account_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_error_with_code(error_out, "account.list_failed", Some("Unexpected Rust panic"));
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_account_handler_set_active(
    handle: *mut AccountHandler,
    account_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_account_error(error_out, "Account handler must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let id = read_input(account_id, "Account ID")?;
        (&mut *handle).set_active(id)
    }));
    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_account_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_error_with_code(error_out, "account.select_failed", Some("Unexpected Rust panic"));
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_account_handler_login(
    handle: *mut AccountHandler,
    accounts_root: *const c_char,
    account_id: *const c_char,
    passphrase: *const c_char,
    homeserver: *const c_char,
    username: *const c_char,
    password: *const c_char,
    only_send_to_verified_users: i32,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_account_error(error_out, "Account handler must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let root = read_input(accounts_root, "Accounts storage path")?;
        let id = read_input(account_id, "Account ID")?;
        let pass = read_input(passphrase, "Passphrase")?;
        let server = read_input(homeserver, "Homeserver")?;
        let user = read_input(username, "Username")?;
        let secret = read_input(password, "Password")?;
        if root.is_empty() || pass.is_empty() || server.is_empty() || user.is_empty() || secret.is_empty() {
            return Err("Login fields must not be empty".to_string());
        }
        (&mut *handle).login_account(
            Path::new(root), id.to_owned(), pass, server, user, secret,
            only_send_to_verified_users != 0,
        )
    }));

    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_auth_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_error_with_code(error_out, "auth.login_failed", Some("Unexpected Rust panic during account login"));
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_account_handler_restore(
    handle: *mut AccountHandler,
    accounts_root: *const c_char,
    account_id: *const c_char,
    passphrase: *const c_char,
    only_send_to_verified_users: i32,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_account_error(error_out, "Account handler must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let root = read_input(accounts_root, "Accounts storage path")?;
        let id = read_input(account_id, "Account ID")?;
        let pass = read_input(passphrase, "Passphrase")?;
        if root.is_empty() || pass.is_empty() {
            return Err("Storage path and passphrase must not be empty".to_string());
        }
        (&mut *handle).restore_account(
            Path::new(root), id.to_owned(), pass, only_send_to_verified_users != 0,
        )
    }));

    match result {
        Ok(Ok(true)) => 1,
        Ok(Ok(false)) => 0,
        Ok(Err(message)) => {
            set_session_restore_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_error_with_code(error_out, "session.restore_failed", Some("Unexpected Rust panic during account restore"));
            -1
        }
    }
}

/// Poll an account's asynchronous Matrix session restore: 1=ready, 0=pending, -1=error.
#[no_mangle]
pub unsafe extern "C" fn astro_account_handler_restore_poll(
    handle: *mut AccountHandler,
    account_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_account_error(error_out, "Account handler must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let id = read_input(account_id, "Account ID")?;
        let manager = (&mut *handle)
            .get_mut(id)
            .ok_or_else(|| format!("Account not found: {id}"))?;
        manager.poll_restore()
    }));
    match result {
        Ok(Ok(true)) => 1,
        Ok(Ok(false)) => 0,
        Ok(Err(message)) => {
            set_session_restore_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_error_with_code(error_out, "session.restore_failed", Some("Unexpected Rust panic while polling account restore"));
            -1
        }
    }
}

/// Re-authenticate a loaded account. Soft logout preserves the existing
/// device ID and crypto store; hard logout creates a new device/store.
#[no_mangle]
pub unsafe extern "C" fn astro_account_handler_reauthenticate(
    handle: *mut AccountHandler,
    accounts_root: *const c_char,
    account_id: *const c_char,
    passphrase: *const c_char,
    password: *const c_char,
    only_send_to_verified_users: i32,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_account_error(error_out, "Account handler must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let root = read_input(accounts_root, "Accounts storage path")?;
        let id = read_input(account_id, "Account ID")?;
        let pass = read_input(passphrase, "Storage passphrase")?;
        let secret = read_input(password, "Matrix password")?;
        if root.is_empty() || pass.is_empty() || secret.is_empty() {
            return Err("Re-authentication credentials must not be empty".to_string());
        }
        (&mut *handle).reauthenticate_account(
            Path::new(root),
            id,
            pass,
            secret,
            only_send_to_verified_users != 0,
        )
    }));

    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_auth_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_error_with_code(error_out, "auth.reauthentication_failed", Some("Unexpected Rust panic during account re-authentication"));
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_account_handler_remove(
    handle: *mut AccountHandler,
    account_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_account_error(error_out, "Account handler must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let id = read_input(account_id, "Account ID")?;
        (&mut *handle).remove_persisted(id)
    }));
    match result {
        Ok(Ok(Some(manager))) => {
            drop(manager);
            1
        }
        Ok(Ok(None)) => 0,
        Ok(Err(message)) => {
            set_account_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_error_with_code(error_out, "account.remove_failed", Some("Unexpected Rust panic while removing account"));
            -1
        }
    }
}

/// Borrow a loaded Matrix client from the registry. The pointer is owned by
/// the handler and becomes invalid when that account is removed or the handler
/// is closed. C++ must never pass this borrowed pointer to astro_matrix_close().
#[no_mangle]
pub unsafe extern "C" fn astro_account_handler_get_client(
    handle: *mut AccountHandler,
    account_id: *const c_char,
    error_out: *mut *mut c_char,
) -> *mut MatrixClientManager {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_account_error(error_out, "Account handler must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let id = read_input(account_id, "Account ID")?;
        (&mut *handle)
            .get_mut(id)
            .map(|manager| manager as *mut MatrixClientManager)
            .ok_or_else(|| format!("Account not loaded: {id}"))
    }));
    match result {
        Ok(Ok(manager)) => manager,
        Ok(Err(message)) => {
            set_account_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_error_with_code(error_out, "account.lookup_failed", Some("Unexpected Rust panic"));
            ptr::null_mut()
        }
    }
}

/// Borrow the currently active Matrix client. The returned pointer is owned
/// by the handler and must not be passed to astro_matrix_close().
#[no_mangle]
pub unsafe extern "C" fn astro_account_handler_get_active_client(
    handle: *mut AccountHandler,
    error_out: *mut *mut c_char,
) -> *mut MatrixClientManager {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_account_error(error_out, "Account handler must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        (&mut *handle)
            .active_mut()
            .map(|manager| manager as *mut MatrixClientManager)
            .ok_or_else(|| "No active Matrix account is loaded".to_string())
    }));
    match result {
        Ok(Ok(manager)) => manager,
        Ok(Err(message)) => {
            set_account_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_error_with_code(error_out, "account.lookup_failed", Some("Unexpected Rust panic"));
            ptr::null_mut()
        }
    }
}
