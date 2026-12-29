use super::*;

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_accept_verification_request(
    handle: *mut MatrixClientManager,
    user_id: *const c_char,
    flow_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_verification_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let user_id = read_input(user_id, "User ID")?;
        let flow_id = read_input(flow_id, "Flow ID")?;
        let manager = &*handle;
        manager.accept_verification_request(user_id, flow_id)
    }));

    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_verification_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_verification_error(
                error_out,
                "Unexpected Rust panic while accepting verification",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_cancel_verification_request(
    handle: *mut MatrixClientManager,
    user_id: *const c_char,
    flow_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_verification_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let user_id = read_input(user_id, "User ID")?;
        let flow_id = read_input(flow_id, "Flow ID")?;
        let manager = &mut *handle;
        manager.cancel_verification_request(user_id, flow_id)
    }));

    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_verification_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_verification_error(
                error_out,
                "Unexpected Rust panic while cancelling verification",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_confirm_verification(
    handle: *mut MatrixClientManager,
    user_id: *const c_char,
    flow_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_verification_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let user_id = read_input(user_id, "User ID")?;
        let flow_id = read_input(flow_id, "Flow ID")?;
        let manager = &*handle;
        manager.confirm_verification(user_id, flow_id)
    }));

    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_verification_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_verification_error(
                error_out,
                "Unexpected Rust panic while confirming verification",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_request_device_verification(
    handle: *mut MatrixClientManager,
    device_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_verification_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let device_id = read_input(device_id, "Device ID")?;
        let manager = unsafe { &*handle };
        manager.request_device_verification(device_id)
    }));

    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_verification_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_verification_error(
                error_out,
                "Unexpected Rust panic while starting device verification",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_mismatch_verification(
    handle: *mut MatrixClientManager,
    user_id: *const c_char,
    flow_id: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_verification_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let user_id = read_input(user_id, "User ID")?;
        let flow_id = read_input(flow_id, "Flow ID")?;
        let manager = &*handle;
        manager.mismatch_verification(user_id, flow_id)
    }));

    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_verification_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_verification_error(
                error_out,
                "Unexpected Rust panic while rejecting verification",
            );
            -1
        }
    }
}
