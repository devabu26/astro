use super::*;
use std::path::PathBuf;

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_export_room_keys(
    handle: *mut MatrixClientManager,
    path: *const c_char,
    passphrase: *const c_char,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if handle.is_null() {
        set_key_transfer_error(error_out, "Matrix client handle must not be null", false);
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let path = read_input(path, "Export file path")?;
        let passphrase = read_input(passphrase, "Export password")?;
        if path.trim().is_empty() || passphrase.is_empty() {
            return Err("Export file path and password are required".to_string());
        }
        (&*handle).export_room_keys(PathBuf::from(path), passphrase)
    }));

    match result {
        Ok(Ok(())) => 1,
        Ok(Err(error)) => {
            set_key_transfer_error(error_out, &error, false);
            -1
        }
        Err(_) => {
            set_error_with_code(
                error_out,
                "keys.export_failed",
                Some("Unexpected error while exporting Matrix room keys"),
            );
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_matrix_import_room_keys(
    handle: *mut MatrixClientManager,
    path: *const c_char,
    passphrase: *const c_char,
    imported_out: *mut u64,
    total_out: *mut u64,
    error_out: *mut *mut c_char,
) -> i32 {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }
    if !imported_out.is_null() {
        *imported_out = 0;
    }
    if !total_out.is_null() {
        *total_out = 0;
    }
    if handle.is_null() {
        set_key_transfer_error(error_out, "Matrix client handle must not be null", true);
        return -1;
    }
    if imported_out.is_null() || total_out.is_null() {
        set_key_transfer_error(error_out, "Import result pointers must not be null", true);
        return -1;
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let path = read_input(path, "Import file path")?;
        let passphrase = read_input(passphrase, "Import password")?;
        if path.trim().is_empty() || passphrase.is_empty() {
            return Err("Import file path and password are required".to_string());
        }
        (&mut *handle).import_room_keys(PathBuf::from(path), passphrase)
    }));

    match result {
        Ok(Ok((imported, total))) => {
            *imported_out = imported;
            *total_out = total;
            1
        }
        Ok(Err(error)) => {
            set_key_transfer_error(error_out, &error, true);
            -1
        }
        Err(_) => {
            set_error_with_code(
                error_out,
                "keys.import_failed",
                Some("Unexpected error while importing Matrix room keys"),
            );
            -1
        }
    }
}
