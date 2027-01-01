use super::*;

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_get_account_profile_json(
    handle: *mut MatrixClientManager,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_account_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = unsafe { &*handle };
        manager.account_profile_json()
    }));

    match result {
        Ok(Ok(json)) => match CString::new(json) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_account_error(
                    error_out,
                    "Account profile contained an invalid null character",
                );
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_account_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_account_error(
                error_out,
                "Unexpected Rust panic while retrieving Matrix account profile",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_get_user_profile_json(
    handle: *mut MatrixClientManager,
    user_id: *const c_char,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() { *error_out = ptr::null_mut(); }
    if handle.is_null() {
        set_account_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let user_id = read_input(user_id, "Matrix user ID")?;
        let manager = unsafe { &*handle };
        manager.user_profile_json(user_id)
    }));
    match result {
        Ok(Ok(json)) => match CString::new(json) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_account_error(error_out, "User profile contained an invalid null character");
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => { set_account_error(error_out, &message); ptr::null_mut() }
        Err(_) => {
            set_account_error(error_out, "Unexpected Rust panic while retrieving Matrix user profile");
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_set_account_time_zone(
    handle: *mut MatrixClientManager,
    time_zone: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() { *error_out = ptr::null_mut(); }
    if handle.is_null() {
        set_account_error(error_out, "Matrix client handle must not be null");
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let time_zone = read_input(time_zone, "Time zone")?;
        let manager = unsafe { &*handle };
        manager.set_account_time_zone(time_zone)
    }));
    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => { set_account_error(error_out, &message); -1 }
        Err(_) => {
            set_account_error(error_out, "Unexpected Rust panic while updating Matrix time zone");
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_set_account_description(
    handle: *mut MatrixClientManager,
    description: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() { *error_out = ptr::null_mut(); }
    if handle.is_null() {
        set_account_error(error_out, "Matrix client handle must not be null");
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let description = read_input(description, "Description")?;
        let manager = unsafe { &*handle };
        manager.set_account_description(description)
    }));
    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => { set_account_error(error_out, &message); -1 }
        Err(_) => {
            set_account_error(error_out, "Unexpected Rust panic while updating Matrix description");
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_set_account_pronouns(
    handle: *mut MatrixClientManager,
    pronouns: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() { *error_out = ptr::null_mut(); }
    if handle.is_null() {
        set_account_error(error_out, "Matrix client handle must not be null");
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let pronouns = read_input(pronouns, "Pronouns")?;
        let manager = unsafe { &*handle };
        manager.set_account_pronouns(pronouns)
    }));
    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => { set_account_error(error_out, &message); -1 }
        Err(_) => {
            set_account_error(error_out, "Unexpected Rust panic while updating Matrix pronouns");
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_set_account_display_name(
    handle: *mut MatrixClientManager,
    display_name: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_account_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let display_name = read_input(display_name, "Display name")?;
        let manager = unsafe { &*handle };
        manager.set_account_display_name(display_name)
    }));

    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_account_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_account_error(
                error_out,
                "Unexpected Rust panic while updating Matrix display name",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_upload_account_avatar(
    handle: *mut MatrixClientManager,
    file_path: *const c_char,
    content_type: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_account_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let file_path = read_input(file_path, "Profile picture path")?;
        let content_type = read_input(content_type, "Profile picture MIME type")?;
        let manager = unsafe { &*handle };
        manager.upload_account_avatar(file_path, content_type)
    }));

    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_account_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_account_error(
                error_out,
                "Unexpected Rust panic while uploading Matrix profile picture",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_remove_account_avatar(
    handle: *mut MatrixClientManager,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_account_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = unsafe { &*handle };
        manager.remove_account_avatar()
    }));

    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_account_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_account_error(
                error_out,
                "Unexpected Rust panic while removing Matrix profile picture",
            );
            -1
        }
    }
}


#[no_mangle]
pub unsafe extern "C" fn astro_matrix_get_account_emails_json(
    handle: *mut MatrixClientManager,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() { *error_out = ptr::null_mut(); }
    if handle.is_null() {
        set_account_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = unsafe { &*handle };
        manager.account_emails_json()
    }));
    match result {
        Ok(Ok(json)) => match CString::new(json) {
            Ok(value) => value.into_raw(),
            Err(_) => { set_account_error(error_out, "Contact information contained an invalid null character"); ptr::null_mut() }
        },
        Ok(Err(message)) => { set_account_error(error_out, &message); ptr::null_mut() }
        Err(_) => { set_account_error(error_out, "Unexpected Rust panic while retrieving Matrix contact information"); ptr::null_mut() }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_request_account_email_token(
    handle: *mut MatrixClientManager,
    email: *const c_char,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() { *error_out = ptr::null_mut(); }
    if handle.is_null() {
        set_account_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let email = read_input(email, "Email address")?;
        let manager = unsafe { &*handle };
        manager.request_account_email_token(&email)
    }));
    match result {
        Ok(Ok(json)) => match CString::new(json) {
            Ok(value) => value.into_raw(),
            Err(_) => { set_account_error(error_out, "Email verification response contained an invalid null character"); ptr::null_mut() }
        },
        Ok(Err(message)) => { set_account_error(error_out, &message); ptr::null_mut() }
        Err(_) => { set_account_error(error_out, "Unexpected Rust panic while requesting Matrix email verification"); ptr::null_mut() }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_complete_account_email(
    handle: *mut MatrixClientManager,
    client_secret: *const c_char,
    sid: *const c_char,
    password: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() { *error_out = ptr::null_mut(); }
    if handle.is_null() {
        set_account_error(error_out, "Matrix client handle must not be null");
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let client_secret = read_input(client_secret, "Email verification secret")?;
        let sid = read_input(sid, "Email verification session")?;
        let password = read_input(password, "Matrix password")?;
        let manager = unsafe { &*handle };
        manager.complete_account_email(&client_secret, &sid, &password)
    }));
    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => { set_account_error(error_out, &message); -1 }
        Err(_) => { set_account_error(error_out, "Unexpected Rust panic while completing Matrix email verification"); -1 }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_remove_account_email(
    handle: *mut MatrixClientManager,
    email: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() { *error_out = ptr::null_mut(); }
    if handle.is_null() {
        set_account_error(error_out, "Matrix client handle must not be null");
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let email = read_input(email, "Email address")?;
        let manager = unsafe { &*handle };
        manager.remove_account_email(&email)
    }));
    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => { set_account_error(error_out, &message); -1 }
        Err(_) => { set_account_error(error_out, "Unexpected Rust panic while removing Matrix email address"); -1 }
    }
}
