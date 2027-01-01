use super::*;

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_rename_device(
    handle: *mut MatrixClientManager,
    device_id: *const c_char,
    display_name: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_device_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let device_id = read_input(device_id, "Device ID")?;
        let display_name = read_input(display_name, "Device display name")?;
        let manager = unsafe { &*handle };
        manager.rename_device(device_id, display_name)
    }));

    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_device_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_device_error(
                error_out,
                "Unexpected Rust panic while renaming Matrix device",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_revoke_device(
    handle: *mut MatrixClientManager,
    device_id: *const c_char,
    password: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_device_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let device_id = read_input(device_id, "Device ID")?;
        let password = read_input(password, "Account password")?;
        let manager = unsafe { &*handle };
        manager.revoke_device(device_id, password)
    }));

    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_device_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_device_error(
                error_out,
                "Unexpected Rust panic while signing out Matrix device",
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_logout_all_devices(
    handle: *mut MatrixClientManager,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() { *error_out = ptr::null_mut(); }
    if handle.is_null() {
        set_device_error(error_out, "Matrix client handle must not be null");
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = unsafe { &mut *handle };
        manager.logout_all_devices()
    }));
    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => { set_device_error(error_out, &message); -1 }
        Err(_) => {
            set_device_error(error_out, "Unexpected Rust panic while signing out all Matrix devices");
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_get_devices_json(
    handle: *mut MatrixClientManager,
    error_out: *mut *mut c_char,
) -> *mut c_char {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_device_error(error_out, "Matrix client handle must not be null");
        return ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let manager = unsafe { &*handle };
        manager.devices_json()
    }));

    match result {
        Ok(Ok(json)) => match CString::new(json) {
            Ok(value) => value.into_raw(),
            Err(_) => {
                set_device_error(error_out, "Device data contained an invalid null character");
                ptr::null_mut()
            }
        },
        Ok(Err(message)) => {
            set_device_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_device_error(
                error_out,
                "Unexpected Rust panic while retrieving Matrix devices",
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_device_management_url(
    handle: *mut MatrixClientManager,
    device_id: *const c_char,
    url_out: *mut *mut c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !url_out.is_null() {
        *url_out = ptr::null_mut();
    }

    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    if handle.is_null() {
        set_device_error(error_out, "Matrix client handle must not be null");
        return -1;
    }

    if url_out.is_null() {
        set_device_error(error_out, "URL output pointer must not be null");
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let device_id = read_input(device_id, "Device ID")?;
        let manager = unsafe { &*handle };
        manager.device_management_url(device_id)
    }));

    match result {
        Ok(Ok(Some(url))) => match std::ffi::CString::new(url) {
            Ok(url) => {
                unsafe {
                    *url_out = url.into_raw();
                }
                1
            }
            Err(_) => {
                set_device_error(error_out, "Account-management URL contains invalid data");
                -1
            }
        },
        Ok(Ok(None)) => 0,
        Ok(Err(message)) => {
            set_device_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_device_error(
                error_out,
                "Unexpected Rust panic while discovering device management support",
            );
            -1
        }
    }
}
