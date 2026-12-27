use super::*;

#[no_mangle]
pub unsafe extern "C" fn astro_room_cache_load(
    path: *const c_char,
    passphrase: *const c_char,
    json_out: *mut *mut c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !json_out.is_null() {
        *json_out = ptr::null_mut();
    }
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if json_out.is_null() {
        set_room_cache_error(error_out, "Room cache output pointer must not be null");
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let path = read_input(path, "Storage path")?;
        let passphrase = read_input(passphrase, "Passphrase")?;
        crate::room_cache::load_room_cache(Path::new(path), passphrase)
    }));
    match result {
        Ok(Ok(Some(json))) => match CString::new(json) {
            Ok(value) => {
                *json_out = value.into_raw();
                1
            }
            Err(_) => {
                set_room_cache_error(error_out, "Cached room data contains a null character");
                -1
            }
        },
        Ok(Ok(None)) => 0,
        Ok(Err(message)) => {
            set_room_cache_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_room_cache_error(error_out, "Unexpected Rust panic while loading room cache");
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_room_cache_save(
    path: *const c_char,
    passphrase: *const c_char,
    json: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let path = read_input(path, "Storage path")?;
        let passphrase = read_input(passphrase, "Passphrase")?;
        let json = read_input(json, "Room JSON")?;
        crate::room_cache::save_room_cache(Path::new(path), passphrase, json)
    }));
    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_room_cache_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_room_cache_error(error_out, "Unexpected Rust panic while saving room cache");
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_room_cache_delete(
    path: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let path = read_input(path, "Storage path")?;
        crate::room_cache::delete_room_cache(Path::new(path))
    }));
    match result {
        Ok(Ok(())) => 1,
        Ok(Err(message)) => {
            set_room_cache_error(error_out, &message);
            -1
        }
        Err(_) => {
            set_room_cache_error(error_out, "Unexpected Rust panic while deleting room cache");
            -1
        }
    }
}
