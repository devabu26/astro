use super::*;

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_login(
    path: *const c_char,
    passphrase: *const c_char,
    homeserver: *const c_char,
    username: *const c_char,
    password: *const c_char,
    only_send_to_verified_users: i32,
    error_out: *mut *mut c_char,
) -> *mut MatrixClientManager {
    crate::init_tracing();

    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let path = read_input(path, "Storage path")?;
        let passphrase = read_input(passphrase, "Passphrase")?;
        let homeserver = read_input(homeserver, "Homeserver")?;
        let username = read_input(username, "Username")?;
        let password = read_input(password, "Password")?;
        let only_send_to_verified_users = only_send_to_verified_users != 0;

        if path.is_empty()
            || passphrase.is_empty()
            || homeserver.is_empty()
            || username.is_empty()
            || password.is_empty()
        {
            return Err("Login fields must not be empty".to_string());
        }

        MatrixClientManager::login(
            Path::new(path),
            passphrase,
            homeserver,
            username,
            password,
            only_send_to_verified_users,
        )
    }));

    match result {
        Ok(Ok(manager)) => Box::into_raw(Box::new(manager)),
        Ok(Err(message)) => {
            set_auth_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_error_with_code(
                error_out,
                "auth.login_failed",
                Some("Unexpected Rust panic during Matrix login"),
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_restore(
    path: *const c_char,
    passphrase: *const c_char,
    only_send_to_verified_users: i32,
    client_out: *mut *mut MatrixClientManager,
    error_out: *mut *mut c_char,
) -> i32 {
    crate::init_tracing();

    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if client_out.is_null() {
        set_session_error(error_out, "Client output pointer must not be null");
        return -1;
    }

    *client_out = ptr::null_mut();

    let result = catch_unwind(AssertUnwindSafe(|| {
        let path = read_input(path, "Storage path")?;
        let passphrase = read_input(passphrase, "Passphrase")?;
        let only_send_to_verified_users = only_send_to_verified_users != 0;

        if path.is_empty() || passphrase.is_empty() {
            return Err("Storage path and passphrase must not be empty".to_string());
        }

        MatrixClientManager::restore(Path::new(path), passphrase, only_send_to_verified_users)
    }));

    match result {
        Ok(Ok(Some(manager))) => {
            *client_out = Box::into_raw(Box::new(manager));
            1
        }
        Ok(Ok(None)) => 0,
        Ok(Err(message)) => {
            set_session_restore_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_error_with_code(
                error_out,
                "session.restore_failed",
                Some("Unexpected Rust panic while restoring Matrix session"),
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_restore_poll(
    handle: *mut MatrixClientManager,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_session_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = unsafe { &mut *handle };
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
            set_error_with_code(
                error_out,
                "session.restore_failed",
                Some("Unexpected Rust panic while polling Matrix session restore"),
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_logout(
    handle: *mut MatrixClientManager,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_session_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = unsafe { &mut *handle };
        manager.logout()
    }));

    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_session_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_session_error(error_out, "Unexpected Rust panic during Matrix logout");
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_close(handle: *mut MatrixClientManager) {
    if !handle.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| {
            drop(Box::from_raw(handle));
        }));
    }
}
