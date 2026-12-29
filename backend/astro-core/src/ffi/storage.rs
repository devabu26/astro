use super::*;

#[no_mangle]
pub unsafe extern "C" fn astro_storage_open(
    path: *const c_char,
    passphrase: *const c_char,
    error_out: *mut *mut c_char,
) -> *mut StorageManager {
    if !error_out.is_null() {
        *error_out = ptr::null_mut();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let path = read_input(path, "Storage path")?;
        let passphrase = read_input(passphrase, "Passphrase")?;

        if path.is_empty() {
            return Err("Storage path must not be empty".to_string());
        }

        if passphrase.is_empty() {
            return Err("Passphrase must not be empty".to_string());
        }

        StorageManager::open(Path::new(path), passphrase)
    }));

    match result {
        Ok(Ok(manager)) => Box::into_raw(Box::new(manager)),
        Ok(Err(message)) => {
            set_storage_error(error_out, &message);
            ptr::null_mut()
        }
        Err(_) => {
            set_error_with_code(
                error_out,
                "storage.open_failed",
                Some("Unexpected Rust panic while opening storage"),
            );
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn astro_storage_close(handle: *mut StorageManager) {
    if !handle.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| {
            drop(Box::from_raw(handle));
        }));
    }
}
