use super::*;

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_register_push_token(
    handle: *mut MatrixClientManager,
    push_token: *const c_char,
    privacy_level: *const c_char,
    show_caller_name: i32,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_push_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let push_token = unsafe { read_input(push_token, "Ubuntu push token")? };
        let privacy_level = unsafe { read_input(privacy_level, "notification privacy level")? };

        if push_token.is_empty() {
            return Err("Ubuntu push token must not be empty".to_string());
        }

        let manager = unsafe { &*handle };
        manager.register_push_token(push_token, privacy_level, show_caller_name != 0)
    }));

    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_push_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_push_error(error_out, "Unexpected Rust panic during push registration");
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_unregister_push_token(
    handle: *mut MatrixClientManager,
    push_token: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_push_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let push_token = unsafe { read_input(push_token, "Ubuntu push token")? };

        if push_token.is_empty() {
            return Err("Ubuntu push token must not be empty".to_string());
        }

        let manager = unsafe { &*handle };
        manager.unregister_push_token(push_token)
    }));

    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            set_push_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_push_error(
                error_out,
                "Unexpected Rust panic during push unregistration",
            );
            -1
        }
    }
}
